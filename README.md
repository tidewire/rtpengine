# rtpengine

[![ci](https://github.com/tidewire/rtpengine/actions/workflows/ci.yml/badge.svg)](https://github.com/tidewire/rtpengine/actions/workflows/ci.yml)

[rtpengine](https://github.com/sipwise/rtpengine) (sipwise) built from source on Alpine, the media relay of the [tidewire SIP server](https://github.com/tidewire/sip-server). Userspace forwarding only, no kernel module.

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
`HEALTHCHECK` runs `/usr/local/bin/healthcheck`: ng `ping` over UDP to `RTPENGINE_NG` (default `127.0.0.1:22222`), healthy when rtpengine answers `pong`. Set `RTPENGINE_NG` when `--listen-ng` differs.

## Build
`docker build -t ghcr.io/tidewire/rtpengine .`

Other versions: `docker build --build-arg RTPENGINE_VERSION=mr26.3.1.8 .`
