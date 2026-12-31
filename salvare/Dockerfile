# Unealta Rockchip pentru modul Loader (rkdeveloptool), din pachetul Debian.
# Se construiește cu: docker build -t nspanel-rk salvare
FROM debian:trixie-slim
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends rkdeveloptool usbutils \
    && rm -rf /var/lib/apt/lists/*
