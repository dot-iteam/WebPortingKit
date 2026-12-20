#!/usr/bin/env python3
"""Build the README's independent Swift package and check its documented routes."""

import argparse
import http.client
import pathlib
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]
DOCC = ROOT / "Sources/WebPortingKit/WebPortingKit.docc"


def swift_blocks(path):
    return re.findall(r"^```swift\n(.*?)^```$", path.read_text(encoding="utf-8"), re.M | re.S)


def create_consumer(directory, port):
    manifest, service = swift_blocks(ROOT / "README.md")[:2]
    if [manifest, service] != swift_blocks(DOCC / "GettingStarted.md")[:2]:
        raise ValueError("GettingStarted.md and the README quick start differ")
    if service != swift_blocks(DOCC / "WebPortingKit.md")[0]:
        raise ValueError("WebPortingKit.md and the README server differ")
    if service.count("port: 8080") != 1:
        raise ValueError("Expected one loopback listener on port 8080")

    # Test a source-only dependency, without a checkout's cached build outputs.
    package = directory / "WebPortingKit"
    package.mkdir()
    shutil.copyfile(ROOT / "Package.swift", package / "Package.swift")
    for name in ("Sources", "Tests", "Plugins", "Native", "Scripts"):
        shutil.copytree(ROOT / name, package / name, ignore=shutil.ignore_patterns(".build", "__pycache__"))
    app = directory / "MyServer"
    sources = app / "Sources/MyServer"
    sources.mkdir(parents=True)
    (app / "Package.swift").write_text(manifest, encoding="utf-8")
    (sources / "Service.swift").write_text(service.replace("port: 8080", f"port: {port}"), encoding="utf-8")
    return app


def check(port, method, path, status, body=None, expected=None):
    connection = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
    try:
        connection.request(method, path, body, {"Connection": "close"})
        response = connection.getresponse()
        data = response.read()
        if response.status != status or (expected is not None and data != expected):
            raise RuntimeError(f"{method} {path} returned {response.status} with {len(data)} bytes")
        if method == "POST" and status == 200 and response.getheader("Content-Type") != "application/octet-stream":
            raise RuntimeError("Expected a binary response for the byte-array handler")
    finally:
        connection.close()


def probe(binary, port):
    server = subprocess.Popen([binary])
    try:
        deadline = time.monotonic() + 10
        while server.poll() is None:
            try:
                check(port, "GET", "/health", 200, expected=b'{"status":"ok"}')
                break
            except ConnectionRefusedError:
                if time.monotonic() >= deadline:
                    raise TimeoutError("Server did not start") from None
                time.sleep(0.05)
        else:
            raise RuntimeError(f"Server exited with status {server.returncode}")
        payload = bytes(range(256)) * 16
        check(port, "POST", "/echo", 200, payload, payload)
        check(port, "POST", "/echo", 413, payload + b"x")
    finally:
        server.terminate()
        try:
            server.wait(timeout=5)
        except subprocess.TimeoutExpired:
            server.kill()
            server.wait()


def check_plugin_options(app):
    # Invalid options must fail before they build a different artifact.
    cases = [
        (["--product"], "requires a value"),
        (["--product", "MyServer", "--product", "Other"], "only be specified once"),
        (["--libc", "musl"], "require --prepare-native"),
        (["--zig", "/missing"], "on PATH"),
    ]
    if sys.platform == "win32":
        cases += [
            (["--prepare-embedded"], "requires --swift-source"),
            (["--prepare-embedded", "--swift-source", ".", "--embedded"], "only prepares"),
            (["--swift-source", "."], "require --embedded"),
        ]
    else:
        cases += [
            (["--embedded", "--prepare-native"], "no standalone native archive"),
            (["--prepare-embedded", "--swift-source", "."], "require Windows"),
        ]
    for options, expected in cases:
        result = subprocess.run(["swift", "package", "wpk-build", *options], cwd=app,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        if result.returncode == 0 or expected not in result.stdout:
            raise RuntimeError(f"Unexpected result for {options}: {result.stdout}")


def plugin_build(app, *options):
    result = subprocess.run(["swift", "package", "wpk-build", *options, "--product", "MyServer"],
                            cwd=app, stdout=subprocess.PIPE, text=True)
    print(result.stdout, flush=True)
    result.check_returncode()
    paths = [line.removeprefix("WPK_BUILD_ARTIFACT=") for line in result.stdout.splitlines()
             if line.startswith("WPK_BUILD_ARTIFACT=")]
    binaries = [pathlib.Path(path) for path in paths if pathlib.Path(path).name == "MyServer.exe"]
    if len(binaries) != 1:
        raise RuntimeError("Expected a single MyServer.exe from wpk-build")
    return binaries[0]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--embedded", action="store_true", help="also build for Embedded Linux or prepared Windows")
    parser.add_argument("--windows-build-system", choices=["default", "plugin", "native"], default="default",
                        help="use the developer shell plugin or the legacy Windows build system when needed")
    args = parser.parse_args()
    if args.embedded and sys.platform not in ("linux", "win32"):
        parser.error("--embedded requires Linux or Windows")
    if args.windows_build_system != "default" and sys.platform != "win32":
        parser.error("--windows-build-system requires Windows")
    with tempfile.TemporaryDirectory(prefix="wpk-quick-start-") as work:
        with socket.socket() as listener:
            listener.bind(("127.0.0.1", 0))
            port = listener.getsockname()[1]
        app = create_consumer(pathlib.Path(work), port)
        if args.windows_build_system == "plugin":
            probe(plugin_build(app), port)
        else:
            build = ["swift", "build"]
            if args.windows_build_system == "native":
                build += ["--build-system", "native"]
            subprocess.run(build, cwd=app, check=True)
            output = subprocess.check_output(build + ["--show-bin-path"], cwd=app, text=True).strip()
            probe(pathlib.Path(output) / ("MyServer.exe" if sys.platform == "win32" else "MyServer"), port)
        print("PASS: standard Swift quick start", flush=True)
        if not args.embedded:
            return
        check_plugin_options(app)
        if sys.platform == "win32":
            binary = plugin_build(app, "--embedded")
            imports = subprocess.check_output(["dumpbin.exe", "/dependents", binary], text=True)
            if re.search(r"^\s*(swift|Foundation|dispatch)[^\s]*\.dll\s*$", imports, re.I | re.M):
                raise RuntimeError(f"Unexpected Embedded runtime dependencies: {imports}")
        else:
            subprocess.run(["swift", "package", "--scratch-path", ".build/embedded", "wpk-build",
                            "--embedded", "--product", "MyServer", "--configuration", "release"],
                           cwd=app, check=True)
            binary = app / ".build/embedded/release/MyServer"
        probe(binary, port)
        print("PASS: Embedded Swift quick start")


if __name__ == "__main__":
    main()
