FROM docker.io/library/debian:trixie
RUN apt-get update && apt-get install -y --no-install-recommends \
        qemu-system-arm ipxe-qemu python3 cpio gzip device-tree-compiler e2fsprogs \
    && rm -rf /var/lib/apt/lists/*
