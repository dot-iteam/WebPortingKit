#!/usr/bin/env python3
"""Exercise the local ApplicationSmoke consumer with partial requests and a full listener."""
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack
from http.client import HTTPConnection
from socket import create_connection
from statistics import median
from time import monotonic, sleep

ADDRESS = ("127.0.0.1", 18803)
CAPACITY = 64  # Tools/ApplicationSmoke sets this admission limit.


def health(_):
    start = monotonic()
    connection = HTTPConnection(*ADDRESS, timeout=3)
    try:
        connection.request("GET", "/health", headers={"Connection": "close"})
        response = connection.getresponse()
        if response.status != 200 or response.read() != b'{"status":"ok"}':
            raise RuntimeError("Unexpected health response")
    finally:
        connection.close()
    return (monotonic() - start) * 1000


def partial_request(stack):
    client = stack.enter_context(create_connection(ADDRESS, timeout=3))
    client.sendall(b"GET /health HTTP/1.1\r\nHo")
    return client


def expect_close(client):
    try:
        if client.recv(1):
            raise RuntimeError("Unexpected bytes on an incomplete request")
    except ConnectionResetError:
        pass


def main():
    with ExitStack() as stack:
        clients = [partial_request(stack) for _ in range(48)]
        with ThreadPoolExecutor(max_workers=8) as pool:
            times = sorted(pool.map(health, range(128)))
        print(f"128 requests with 48 partial requests, median {median(times):.2f} ms, p95 {times[121]:.2f} ms")
        for client in clients:
            expect_close(client)

    # Give the previous connections time to finish their close callbacks.
    sleep(0.2)
    with ExitStack() as stack:
        clients = [partial_request(stack) for _ in range(CAPACITY)]
        sleep(0.1)
        # The excess connection should close before the one-second idle deadline.
        with create_connection(ADDRESS, timeout=0.7) as extra:
            expect_close(extra)
        for client in clients:
            expect_close(client)
    sleep(0.2)
    health(0)
    print("Admission, timeout and recovery checks passed")


if __name__ == "__main__":
    main()
