#!/usr/bin/env python3
"""Front proxy for xray on xhostd (stdlib only).

Listens on 0.0.0.0:$XHOSTD_HTTP_PORT (fallback $PORT):
- GET /  -> 200 "ok"  (xhostd readiness probe; carries the channel hostname
  as Host, never follows a redirect, needs 2xx/3xx within 120s)
- anything else -> raw byte relay to xray on 127.0.0.1:18080, headers
  included. After the headers the stream is opaque, so this passes both
  XHTTP (plain HTTP POST streams) and WS Upgrade verbatim.

One request per connection is assumed (xray XHTTP/WS clients behave so);
keep-alive is not attempted — the relay closes when either side closes.
"""
import os
import socket
import sys
import threading

LISTEN_PORT = int(os.environ.get("XHOSTD_HTTP_PORT") or os.environ.get("PORT") or 8080)
XRAY_HOST = "127.0.0.1"
XRAY_PORT = int(os.environ.get("XRAY_INTERNAL_PORT") or 18080)
MAX_HEADER = 65536


def relay(src, dst):
    try:
        while True:
            data = src.recv(65536)
            if not data:
                break
            dst.sendall(data)
    except OSError:
        pass
    finally:
        try:
            dst.shutdown(socket.SHUT_WR)
        except OSError:
            pass


def handle(conn):
    try:
        conn.settimeout(30)
        buf = b""
        while b"\r\n\r\n" not in buf:
            chunk = conn.recv(4096)
            if not chunk:
                return
            buf += chunk
            if len(buf) > MAX_HEADER:
                return
        head, _, _ = buf.partition(b"\r\n\r\n")
        first = head.split(b"\r\n", 1)[0].decode("latin-1", "replace")
        parts = first.split(" ")
        method = parts[0] if parts else ""
        path = parts[1].split("?", 1)[0] if len(parts) > 1 else ""
        if method == "GET" and path == "/":
            conn.sendall(
                b"HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n"
                b"Content-Length: 2\r\nConnection: close\r\n\r\nok"
            )
            return
        upstream = socket.create_connection((XRAY_HOST, XRAY_PORT), timeout=30)
        upstream.sendall(buf)
        t = threading.Thread(target=relay, args=(conn, upstream), daemon=True)
        t.start()
        relay(upstream, conn)
        t.join(timeout=5)
    except OSError:
        pass
    finally:
        try:
            conn.close()
        except OSError:
            pass


def main():
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("0.0.0.0", LISTEN_PORT))
    srv.listen(128)
    print(f"proxy listening on 0.0.0.0:{LISTEN_PORT} -> {XRAY_HOST}:{XRAY_PORT}", flush=True)
    while True:
        conn, _ = srv.accept()
        threading.Thread(target=handle, args=(conn,), daemon=True).start()


if __name__ == "__main__":
    sys.exit(main())
