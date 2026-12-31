FROM docker.io/library/debian:trixie
RUN apt-get update && apt-get install -y --no-install-recommends \
        g++-aarch64-linux-gnu make file qemu-user \
    && rm -rf /var/lib/apt/lists/*
