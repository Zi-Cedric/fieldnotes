# Fieldnotes on Render — tiny static journal in front, Xray (VLESS+WS) behind nginx.
# Single public port: Render injects $PORT; nginx binds it, serves the cover page
# on /, and reverse-proxies the WebSocket path to Xray on loopback.
#
# Xray-core is pinned and checksum-verified at build time.
#   Version : v26.11.9 (XTLS/Xray-core, published 2026-11-09, "Latest" per GitHub API)
#   Asset   : Xray-linux-64.zip
#   SHA-256 : b651f7e1d9966ee2c1b1ee1bf8b52c72771824d3065dce96bbc8bcc19ed95f82
#   Source  : https://api.github.com/repos/XTLS/Xray-core/releases/latest
#             (digest field of the release asset; raw API response archived
#              alongside this package as xray-release-verified.json)

FROM alpine:3.20

ARG XRAY_VERSION=v26.11.9
ARG XRAY_SHA256=b651f7e1d9966ee2c1b1ee1bf8b52c72771824d3065dce96bbc8bcc19ed95f82

RUN apk add --no-cache nginx curl unzip ca-certificates \
 && curl -fsSL -o /tmp/xray.zip \
      "https://github.com/XTLS/Xray-core/releases/download/${XRAY_VERSION}/Xray-linux-64.zip" \
 && echo "${XRAY_SHA256}  /tmp/xray.zip" | sha256sum -c - \
 && mkdir -p /usr/local/xray \
 && unzip -o /tmp/xray.zip xray geoip.dat geosite.dat -d /usr/local/xray \
 && chmod +x /usr/local/xray/xray \
 && rm /tmp/xray.zip \
 && mkdir -p /etc/xray /var/log/nginx /run/nginx

COPY www/ /usr/share/nginx/html/
COPY nginx.conf.template /etc/nginx/nginx.conf.template
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

# Render overrides PORT at runtime (default 10000); entrypoint templates it in.
EXPOSE 10000

ENTRYPOINT ["/entrypoint.sh"]
