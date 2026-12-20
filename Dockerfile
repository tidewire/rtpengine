FROM alpine:latest AS build

ARG RTPENGINE_VERSION=mr26.3.1.8
RUN apk add --no-cache bash git make gcc musl-dev linux-headers pkgconf gperf perl pandoc-cli \
        glib-dev json-glib-dev libevent-dev openssl-dev pcre2-dev zlib-dev curl-dev \
        libpcap-dev hiredis-dev libwebsockets-dev xmlrpc-c-dev libjwt-dev ncurses-dev liburing-dev \
        iptables-dev libmnl-dev libnftnl-dev \
        ffmpeg-dev spandsp-dev opus-dev mariadb-connector-c-dev && \
    git -C /tmp clone --depth 1 --branch $RTPENGINE_VERSION https://github.com/sipwise/rtpengine
RUN RTPENGINE_VERSION=$RTPENGINE_VERSION make -C /tmp/rtpengine/daemon -j$(nproc) rtpengine && \
    install -Dm755 /tmp/rtpengine/daemon/rtpengine /out/usr/bin/rtpengine && \
    # shared libraries needed at runtime, installed as so: packages in the final stage
    scanelf --needed --nobanner --format '%n#p' /out/usr/bin/rtpengine | tr ',' '\n' | sed 's/^/so:/' | sort -u > /out/runtime-deps

FROM alpine:latest
LABEL org.opencontainers.image.source="https://github.com/tidewire/rtpengine" \
      org.opencontainers.image.description="rtpengine media relay (sipwise), built from source" \
      org.opencontainers.image.licenses="MIT"

COPY --from=build /out/ /
COPY healthcheck /usr/local/bin/healthcheck
RUN apk add --no-cache $(cat /runtime-deps) && \
    rm /runtime-deps && \
    addgroup -S rtpengine && adduser -S -D -H -G rtpengine rtpengine && \
    rtpengine --version

USER rtpengine
# userspace forwarding only (no kernel module), interfaces are set in docker-compose.yml
# healthy = the ng control socket answers "ping" (RTPENGINE_NG, default 127.0.0.1:22222)
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --start-interval=2s --retries=3 \
    CMD ["/usr/local/bin/healthcheck"]
# --log-level-control=5: no INFO lines for every ng command (kamailio pings each minute)
CMD ["rtpengine", "--foreground", "--log-stderr", "--log-level-control=5", "--table=-1", "--listen-ng=127.0.0.1:22222"]
