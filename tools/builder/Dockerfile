FROM ubuntu@sha256:541f4bc68ba6724c7bbf055e3f8e9fd1be134f690a5521a22e7904249ed82f09

ARG UBUNTU_SNAPSHOT=20261222T000000Z
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8

RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates \
 && printf 'APT::Snapshot "%s";\n' "$UBUNTU_SNAPSHOT" > /etc/apt/apt.conf.d/50snapshot \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      bc bison build-essential cpio curl diffutils file flex fontconfig fonts-dejavu-core \
      gcc-aarch64-linux-gnu gcc-arm-linux-gnueabihf git gnupg hostname kmod libc6-dev-arm64-cross libc6-dev-armhf-cross libelf-dev libfreetype6 libncurses-dev \
      libssl-dev lz4 ninja-build openssh-client openssl pahole pkg-config procps python3 python3-mako python3-packaging python3-yaml qemu-system-arm qemu-utils repo rsync \
      e2fsprogs unzip xz-utils zip \
      libgl1 libnss3 libpulse0 libx11-xcb1 libxcb-cursor0 libxcomposite1 libxcursor1 libxdamage1 \
      libxi6 libxkbfile1 libxtst6 \
 && rm -rf /var/lib/apt/lists/*

USER ubuntu
WORKDIR /work
