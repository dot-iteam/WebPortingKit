ARG SWIFT_VERSION=6.4.2
FROM swift:${SWIFT_VERSION}
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl libssl-dev make python3 \
    && rm -rf /var/lib/apt/lists/*
