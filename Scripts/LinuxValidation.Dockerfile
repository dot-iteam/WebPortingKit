ARG SWIFT_VERSION=6.4.2
FROM swift:${SWIFT_VERSION}
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl libssl-dev make python3 xz-utils ca-certificates \
    && rm -rf /var/lib/apt/lists/*
RUN set -eu; \
    arch="$(uname -m)"; \
    case "$arch" in \
        aarch64) checksum=9e8d11661d4ae3bd57702a3832781e23ad151dde5798e16a5ccd503f65234ff8 ;; \
        x86_64) checksum=1cbe9df9f27e6b78d14ccbca43b6703a404ef79ef1c463de901d7f088d4e2026 ;; \
        *) exit 1 ;; \
    esac; \
    curl -fsSL "https://ziglang.org/download/0.17.0/zig-$arch-linux-0.17.0.tar.xz" -o /tmp/zig.tar.xz; \
    echo "$checksum  /tmp/zig.tar.xz" | sha256sum -c -; \
    mkdir /opt/zig; tar -xJf /tmp/zig.tar.xz --strip-components=1 -C /opt/zig; \
    rm /tmp/zig.tar.xz; ln -s /opt/zig/zig /usr/local/bin/zig; zig version
