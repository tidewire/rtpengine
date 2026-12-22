ARG RTPENGINE_VERSION=mr26.3.1.8
ARG TOOLS_IMAGE=ghcr.io/tidewire/tools:0.1.0
FROM ${TOOLS_IMAGE} AS tools

# build: Arch Linux (glibc, OpenSSL 4.1), pinned to an Arch Linux Archive snapshot
FROM archlinux:base-devel AS build
ARG RTPENGINE_VERSION
ARG ARCH_SNAPSHOT=2026/12/20
# libjwt is not in the Arch repositories, FFmpeg is built minimal (Arch's
# ffmpeg package pulls in hundreds of codec, GPU and network libraries)
ARG LIBJWT_VERSION=v3.8.0
ARG FFMPEG_VERSION=n9.1
RUN echo "Server=https://archive.archlinux.org/repos/${ARCH_SNAPSHOT}/\$repo/os/\$arch" > /etc/pacman.d/mirrorlist && \
    pacman -Syu --noconfirm --needed git pax-utils cmake nasm gperf pandoc-cli \
        openssl jansson glib2 json-glib libevent pcre2 zlib curl libpcap hiredis libwebsockets \
        ncurses liburing spandsp opus mariadb-libs && \
    pacman -Scc --noconfirm

RUN git -C /tmp clone --depth 1 --branch $LIBJWT_VERSION https://github.com/benmcollins/libjwt && \
    cmake -S /tmp/libjwt -B /tmp/libjwt/build -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_BUILD_TYPE=Release \
        -DWITH_GNUTLS=OFF -DWITH_TESTS=OFF -DBUILD_SHARED_LIBS=ON && \
    cmake --build /tmp/libjwt/build -j$(nproc) && \
    cmake --install /tmp/libjwt/build

# FFmpeg: libraries only, all built-in codecs/filters, opus via libopus, no
# autodetected external libraries, no hardware acceleration, no network
RUN git -C /tmp clone --depth 1 --branch $FFMPEG_VERSION https://github.com/FFmpeg/FFmpeg ffmpeg && \
    cd /tmp/ffmpeg && \
    ./configure --prefix=/usr --enable-shared --disable-static --disable-programs --disable-doc \
        --disable-autodetect --disable-hwaccels --disable-network --disable-devices \
        --disable-avdevice --enable-libopus && \
    make -j$(nproc) && make install

# patches/: fixes on top of RTPENGINE_VERSION, drop them once upstream includes them
COPY patches/ /tmp/patches/
RUN git -C /tmp clone --depth 1 --branch $RTPENGINE_VERSION https://github.com/sipwise/rtpengine && \
    for p in /tmp/patches/*.patch; do patch -d /tmp/rtpengine -p1 --forward < "$p" || exit 1; done && \
    # userspace forwarding only (--table=-1): no nftables/iptables
    RTPENGINE_VERSION=$RTPENGINE_VERSION without_nftables=yes make -C /tmp/rtpengine/daemon -j$(nproc) rtpengine && \
    install -Dm755 /tmp/rtpengine/daemon/rtpengine /usr/bin/rtpengine && \
    rtpengine --version

FROM build AS rootfs
COPY --from=tools /usr/local/bin/ /usr/local/bin/
RUN mkrootfs.sh --user rtpengine:10061 --root /rootfs /usr/bin/rtpengine /usr/local/bin/tw

FROM scratch
LABEL org.opencontainers.image.source="https://github.com/tidewire/rtpengine" \
      org.opencontainers.image.description="rtpengine media relay (sipwise), built from source on Arch Linux (glibc, OpenSSL 4.1), distroless" \
      org.opencontainers.image.licenses="MIT"
COPY --from=rootfs /rootfs/ /
ENV PATH=/usr/local/bin:/usr/bin
USER 10061:10061
# userspace forwarding only (no kernel module), interfaces are set in docker-compose.yml
# healthy = the ng control socket answers "ping" (RTPENGINE_NG, default 127.0.0.1:22222)
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --start-interval=2s --retries=3 \
    CMD ["/usr/local/bin/tw", "ng-ping"]
# --log-level-control=5: no INFO lines for every ng command (kamailio pings each minute)
CMD ["rtpengine", "--foreground", "--log-stderr", "--log-level-control=5", "--table=-1", "--listen-ng=127.0.0.1:22222"]
