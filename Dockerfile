# xhostd deploy (docker template) — VLESS + XHTTP behind a tiny front proxy.
#
# Why this shape (verified against docs.xhostd.com/llms-full.txt, 2026-11-19):
# - xhostd readiness: GET / must answer 2xx/3xx on $XHOSTD_HTTP_PORT within
#   120s, OR the app creates $XHOSTD_READY_FILE. Plain xray answers neither
#   on GET / (404), so a bare xray image would fail the deploy health check.
# - Docs contain NO mention of WebSocket support on the HTTPS edge, and the
#   free Basic tier has no raw TCP. XHTTP is plain HTTP POST streams, the
#   transport most likely to pass an HTTP-aware edge (same lesson as
#   DevSpace, where REALITY/WS/XHTTP all died at the edge — XHTTP is the
#   first thing to try here, WS second).
# - docker template: every FROM must be a warm base (debian:trixie-slim is
#   one; alpine / teddysun/xray are not). So build on debian:trixie-slim
#   and fetch the official xray binary at build time (no secrets at build:
#   UUID comes from a runtime env var only).
# - Deploy is two-step on xhostd: git push stores code, POST /deploy ships
#   it. Pushing alone does nothing.
# - Free Basic: 0.1 CPU / 128 MB / 512 MB image cap / 3 channels, no raw TCP.
#   python3-minimal + xray fits comfortably in 128 MB.
# - This is a DIAL-TEST config, not delivery: VLESS alone is not encrypted
#   and there is no custom domain yet. Do NOT deliver as-is.
FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl unzip python3-minimal \
    && rm -rf /var/lib/apt/lists/*
ARG XRAY_VERSION=25.10.15
RUN curl -L -o /tmp/xray.zip \
      "https://github.com/XTLS/Xray-core/releases/download/v${XRAY_VERSION}/Xray-linux-64.zip" \
    && unzip -o /tmp/xray.zip -d /tmp/xray \
    && cp /tmp/xray/xray /usr/local/bin/xray \
    && chmod +x /usr/local/bin/xray \
    && rm -rf /tmp/xray.zip /tmp/xray
COPY entrypoint.sh /entrypoint.sh
COPY proxy.py /proxy.py
RUN chmod +x /entrypoint.sh
ENTRYPOINT ["/entrypoint.sh"]
