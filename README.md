# rtpengine

[![ci](https://github.com/tidewire/rtpengine/actions/workflows/ci.yml/badge.svg)](https://github.com/tidewire/rtpengine/actions/workflows/ci.yml)

[rtpengine](https://github.com/sipwise/rtpengine) (sipwise) built from source, the media relay of the [tidewire SIP server](https://github.com/tidewire/sip-server). Userspace forwarding only, no kernel module.

Built on Arch Linux (glibc, OpenSSL 4.1 from the Arch repositories, pinned with the build arg `ARCH_SNAPSHOT`, an [Arch Linux Archive](https://archive.archlinux.org) date). libjwt (`LIBJWT_VERSION`) and a minimal FFmpeg (`FFMPEG_VERSION`: libraries only, built-in codecs plus libopus, no hardware acceleration or network) are built from source; Arch's ffmpeg package would add about 170 libraries. The final image is distroless (`FROM scratch`): rtpengine, its shared libraries and [`tw`](https://github.com/tidewire/tools), no shell. It runs as uid/gid 10061.

Image: `ghcr.io/tidewire/rtpengine` with tags `latest`, `sha-<commit>` and the rtpengine version (e.g. `mr26.3.1.8`).

## Usage
Internal calls use direct media between the phones. Trunk calls are relayed by rtpengine (RTP ports 49000-49999), controlled by [kamailio](https://github.com/tidewire/kamailio) over the ng protocol on `127.0.0.1:22222`. In the stack it runs with host networking and two logical interfaces on `PUBLIC_IP`:
* `lan`: advertises `PUBLIC_IP`, used towards phones and LAN trunks
* `wan`: advertises `EXTERNAL_IP`, used towards trunks on the internet (forward UDP 49000-49999 when behind NAT)

```
rtpengine --foreground --log-stderr --table=-1 --listen-ng=127.0.0.1:22222 \
  --interface=lan/$PUBLIC_IP --interface=wan/$PUBLIC_IP!$EXTERNAL_IP \
  --port-min=49000 --port-max=49999
```

Active calls: `docker compose exec kamailio kamcmd rtpengine.show all`

`--log-level-control=5` hides the INFO lines of every ng command (kamailio pings rtpengine every minute); call statistics are still logged.

## Health
`HEALTHCHECK` runs `tw ng-ping`: ng `ping` over UDP to `RTPENGINE_NG` (default `127.0.0.1:22222`), healthy when rtpengine answers `pong`. Set `RTPENGINE_NG` when `--listen-ng` differs.

## Build
`docker build -t ghcr.io/tidewire/rtpengine .`

Other versions: `docker build --build-arg RTPENGINE_VERSION=mr26.3.1.8 .`

`patches/` holds fixes applied on top of the rtpengine source; the build fails if one no longer applies:
* `01-dtls-export-exact-srtp-key-length.patch`: request exactly the DTLS-SRTP keying material the negotiated profile needs (RFC 5764 section 4.2). With DTLS 1.3 the requested length changes the derived keys.
* `02-dtls-pqc.patch`: ng flag `DTLS-PQC=off|prefer|require` for the post-quantum (hybrid ML-KEM) key exchange of DTLS-SRTP, set by kamailio from the setting `dtls_pqc`. `require` also needs DTLS 1.3. The log line of a finished handshake shows DTLS version and key exchange group.
