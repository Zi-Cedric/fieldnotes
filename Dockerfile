# Fieldnotes — tiny static journal in front, Xray (VLESS+WS) behind nginx.
# Single public port: the platform injects $PORT; nginx binds it, serves the
# cover page on /, and reverse-proxies the WebSocket path to Xray on loopback.
#
# Xray-core is BUILT FROM SOURCE (tag v26.11.9) with one dependency upgraded:
#   github.com/pion/dtls/v3 v3.1.5 -> v3.1.14
# v3.1.5 carries CVE-2026-135388 / CVE-2026-135389 (critical); no official
# Xray release ships the fix yet (v26.11.9 and main both still pin v3.1.5),
# and Komuta's mandatory build scan rejects the stock binary. The replace
# below is exactly the upgrade the scanner prescribes. geoip/geosite data
# files still come from the pinned, checksum-verified release zip.

FROM golang:1.27-alpine AS xray-build
RUN apk add --no-cache git
WORKDIR /src
RUN git clone --depth 1 --branch v26.11.9 https://github.com/XTLS/Xray-core.git . \
 && go mod edit -replace=github.com/pion/dtls/v3@v3.1.5=github.com/pion/dtls/v3@v3.1.14 \
 && go mod tidy \
 && CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o /out/xray ./main

FROM alpine:3.20

ARG XRAY_VERSION=v26.11.9
ARG XRAY_SHA256=b651f7e1d9966ee2c1b1ee1bf8b52c72771824d3065dce96bbc8bcc19ed95f82

RUN apk add --no-cache nginx curl unzip ca-certificates \
 && curl -fsSL -o /tmp/xray.zip \
      "https://github.com/XTLS/Xray-core/releases/download/${XRAY_VERSION}/Xray-linux-64.zip" \
 && echo "${XRAY_SHA256}  /tmp/xray.zip" | sha256sum -c - \
 && mkdir -p /usr/local/xray \
 && unzip -o /tmp/xray.zip geoip.dat geosite.dat -d /usr/local/xray \
 && rm /tmp/xray.zip \
 && mkdir -p /etc/xray /var/log/nginx /run/nginx

COPY --from=xray-build /out/xray /usr/local/xray/xray
RUN chmod +x /usr/local/xray/xray

COPY www/ /usr/share/nginx/html/
COPY nginx.conf.template /etc/nginx/nginx.conf.template
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

# The platform overrides PORT at runtime (default 10000); entrypoint templates it in.
EXPOSE 10000

ENTRYPOINT ["/entrypoint.sh"]
