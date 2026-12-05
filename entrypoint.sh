#!/bin/sh
# xhostd entrypoint: xray VLESS+XHTTP on an internal port, fronted by
# proxy.py on $XHOSTD_HTTP_PORT (answers GET / 200 for the readiness probe
# and relays everything else to xray byte-for-byte).
# Runtime env required: UUID (set in the xhostd console / API, never baked
# into the image). Optional: WS_PATH (default /ray — used as the XHTTP path),
# XRAY_INTERNAL_PORT (default 18080).
set -eu
HTTP_PORT="${XHOSTD_HTTP_PORT:-${PORT:-8080}}"
XRAY_PORT="${XRAY_INTERNAL_PORT:-18080}"
UUID="${UUID:?UUID env required}"
XHTTP_PATH="${WS_PATH:-/ray}"
export XHOSTD_HTTP_PORT="$HTTP_PORT"
export XRAY_INTERNAL_PORT="$XRAY_PORT"
cat > /tmp/config.json <<EOF
{
  "log": {"loglevel": "warning"},
  "inbounds": [{
    "port": ${XRAY_PORT},
    "listen": "127.0.0.1",
    "protocol": "vless",
    "settings": {"clients": [{"id": "${UUID}", "flow": ""}], "decryption": "none"},
    "streamSettings": {"network": "xhttp", "xhttpSettings": {"path": "${XHTTP_PATH}", "mode": "auto"}}
  }],
  "outbounds": [{"protocol": "freedom", "settings": {}}]
}
EOF
/usr/local/bin/xray -config /tmp/config.json &
XRAY_PID=$!
# Wait for xray to listen before the proxy starts taking traffic.
for i in $(seq 1 30); do
  if python3 -c "import socket,sys; s=socket.socket(); s.settimeout(1); s.connect(('127.0.0.1', $XRAY_PORT)); s.close()" 2>/dev/null; then break; fi
  sleep 0.5
done
echo "xray pid=$XRAY_PID on 127.0.0.1:$XRAY_PORT (VLESS+XHTTP path=$XHTTP_PATH)"
trap 'kill $XRAY_PID 2>/dev/null || true' TERM INT
exec python3 /proxy.py
