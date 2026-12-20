#!/usr/bin/env python3
"""Compare checked-in Zig ABI declarations with independently translated SDK headers."""
import argparse
import pathlib
import shutil
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
HEADERS = {
    "linux": """
#include <openssl/ssl.h>
#include <openssl/pem.h>
#include <openssl/err.h>
enum { WPK_TLS_OPTIONS = SSL_OP_NO_COMPRESSION | SSL_OP_NO_RENEGOTIATION };
""",
    "windows": """
#define _WIN32_WINNT 0x0A00
#define WIN32_LEAN_AND_MEAN
#define SECURITY_WIN32
#define SCHANNEL_USE_BLACKLISTS
#include <winsock2.h>
#include <ws2tcpip.h>
#include <mswsock.h>
#include <windows.h>
#include <winternl.h>
#include <security.h>
#include <schannel.h>
#include <wincrypt.h>
#include <ncrypt.h>
enum { WPK_FIONBIO = (long)FIONBIO };
enum { WPK_SIO = SIO_GET_EXTENSION_FUNCTION_POINTER };
""",
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=HEADERS)
    parser.add_argument("arch", choices=["aarch64", "x86_64"])
    parser.add_argument("--zig", default="zig")
    parser.add_argument("-I", action="append", default=[], dest="includes")
    args = parser.parse_args()
    target = f"{args.arch}-{args.platform}-gnu"
    abi = ROOT / "Native" / args.platform.capitalize() / (
        "openssl_abi.zig" if args.platform == "linux" else "win32.zig"
    )
    with tempfile.TemporaryDirectory(prefix="wpk-abi-") as tmp:
        work = pathlib.Path(tmp)
        (work / "sdk.h").write_text(HEADERS[args.platform])
        shutil.copyfile(abi, work / "actual.zig")
        shutil.copyfile(ROOT / "Scripts/NativeABICheck.zig", work / "check.zig")
        with (work / "reference.zig").open("wb") as output:
            subprocess.run([args.zig, "translate-c", "-target", target, "-lc",
                            *[f"-I{path}" for path in args.includes], str(work / "sdk.h")],
                           stdout=output, check=True)
        subprocess.run([args.zig, "test", "-target", target, "-fno-emit-bin",
                        str(work / "check.zig")], check=True)
    print(f"ABI verified: {target}")


if __name__ == "__main__":
    main()
