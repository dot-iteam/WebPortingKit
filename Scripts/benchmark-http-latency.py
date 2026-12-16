#!/usr/bin/env python3
"""Measure complete HTTP/1.1 responses on loopback, including client overhead.

Pass a LinuxSmoke executable to launch, or a port of an already running server.
Example: python3 Scripts/benchmark-http-latency.py 8080 --path /
No third-party dependencies. This is a diagnostic, not a latency pass/fail gate.
"""
import argparse
import concurrent.futures
import http.client
import json
import os
import socket
import subprocess
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", help="Executable path or an existing localhost port")
    parser.add_argument("--path", default="/ping")
    parser.add_argument("--expected-body", default=None)
    args = parser.parse_args()
    expected = args.expected_body
    if expected is None and args.path == "/ping":
        expected = "wpk-linux-ok"
    process = None
    if args.target.isdigit():
        port = int(args.target)
    else:
        with socket.socket() as probe:
            probe.bind(("127.0.0.1", 0))
            port = probe.getsockname()[1]
        process = subprocess.Popen(
            [args.target, str(port)], env={**os.environ, "PORT": str(port)},
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )

    def batch(count, fresh=False):
        connection = None
        durations = []
        try:
            for _ in range(count):
                if connection is None:
                    connection = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
                start = time.perf_counter_ns()
                connection.request("GET", args.path)
                response = connection.getresponse()
                body = response.read()
                elapsed = (time.perf_counter_ns() - start) / 1e6
                if response.status != 200 or (expected is not None and body != expected.encode()):
                    raise RuntimeError(f"Unexpected response: status={response.status}, bytes={len(body)}")
                durations.append(elapsed)
                if fresh:
                    connection.close()
                    connection = None
        finally:
            if connection is not None:
                connection.close()
        return durations

    try:
        for attempt in range(100):
            try:
                batch(1)
                break
            except (OSError, http.client.HTTPException):
                if attempt == 99 or (process is not None and process.poll() is not None):
                    raise
                time.sleep(0.05)
        batch(30)
        for fresh, workers, count in [(False, 1, 500), (True, 1, 200), (False, 16, 100)]:
            with concurrent.futures.ThreadPoolExecutor(workers) as pool:
                samples = sorted(value for result in pool.map(
                    lambda _: batch(count, fresh), range(workers)
                ) for value in result)
            print(json.dumps({
                "fresh": fresh, "concurrency": workers, "n": len(samples),
                "p50": samples[int(len(samples) * .50)],
                "p95": samples[int(len(samples) * .95)],
                "p99": samples[int(len(samples) * .99)], "max": max(samples),
                "over5": sum(value > 5 for value in samples),
            }), flush=True)
    finally:
        if process is not None:
            process.terminate()
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()


if __name__ == "__main__":
    main()
