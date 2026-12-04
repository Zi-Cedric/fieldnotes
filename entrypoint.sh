#!/bin/sh
# Render entrypoint: render configs from env, start Xray (loopback) + nginx ($PORT).
#
# Required env:
#   UUID     VLESS client UUID. No default — the service refuses to boot without it.
# Optional env:
#   WS_PATH  WebSocket path. Default: /assets/journal-sync
#   PORT     Injected by Render (default 10000). nginx binds 0.0.0.0:$PORT.
# Internal:
#   XRAY_PORT  Loopback port Xray listens on. Fixed 10001, never exposed publicly.

set -eu

: "${UUID:?UUID env var is required (set it in the Render dashboard or render.yaml)}"
WS_PATH="${WS_PATH:-/assets/journal-sync}"
PORT="${PORT:-10000}"
XRAY_PORT=10001

# Normalise WS_PATH: must start with exactly one slash.
case "$WS_PATH" in
  /*) : ;;
  *) WS_PATH="/$WS_PATH" ;;
esac

# --- Xray config -------------------------------------------------------------
# Heredoc with env expansion; UUID/WS_PATH are the only substitutions.
cat > /etc/xray/config.json <<EOF
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    {
      "tag": "vless-ws",
      "listen": "127.0.0.1",
      "port": ${XRAY_PORT},
      "protocol": "vless",
      "settings": {
        "clients": [ { "id": "${UUID}" } ],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "ws",
        "security": "none",
        "wsSettings": { "path": "${WS_PATH}" }
      },
      "sniffing": { "enabled": true, "destOverride": ["http", "tls"] }
    }
  ],
  "outbounds": [
    { "tag": "direct", "protocol": "freedom" },
    { "tag": "blocked", "protocol": "blackhole" }
  ],
  "routing": {
    "rules": [
      { "type": "field", "ip": ["geoip:private"], "outboundTag": "blocked" }
    ]
  }
}
EOF

# Fail fast on a malformed config (bad UUID, etc.) before starting anything.
/usr/local/xray/xray run -test -config /etc/xray/config.json

# --- nginx config ------------------------------------------------------------
# Template only needs $PORT and $WS_PATH / $XRAY_PORT substituted; nginx's own
# $variables are written as \${...} in the template and restored below.
sed -e "s|__PORT__|${PORT}|g" \
    -e "s|__WS_PATH__|${WS_PATH}|g" \
    -e "s|__XRAY_PORT__|${XRAY_PORT}|g" \
    /etc/nginx/nginx.conf.template > /etc/nginx/nginx.conf
nginx -t -c /etc/nginx/nginx.conf

# --- Run ---------------------------------------------------------------------
/usr/local/xray/xray run -config /etc/xray/config.json &
XRAY_PID=$!

# If Xray dies, take the container down with it so Render restarts the service.
( while kill -0 "$XRAY_PID" 2>/dev/null; do sleep 5; done; kill 1 ) &

echo "fieldnotes: nginx on :${PORT}, xray ws on 127.0.0.1:${XRAY_PORT}${WS_PATH}"
exec nginx -c /etc/nginx/nginx.conf -g 'daemon off;'
