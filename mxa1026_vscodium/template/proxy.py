#!/usr/bin/env python3
"""Prefix-prepending reverse proxy for the VSCodium OnDemand app.

OOD's /rnode/<host>/<port>/ endpoint STRIPS the prefix before forwarding,
but codium-server is started with --server-base-path /rnode/<host>/<port>
so that every absolute URL it emits already carries the prefix. This proxy
bridges the two: it listens on $PORT (the connection.yml port), takes the
stripped request path, re-adds $BASE_PATH, and forwards to codium-server
on 127.0.0.1:$UPSTREAM_PORT over plain HTTP. WebSocket upgrade is relayed.
"""
import http.client
import http.server
import mimetypes
import os
import re
import select
import socket
import sys
from urllib.parse import parse_qs, urlparse

UPSTREAM_HOST = "127.0.0.1"
UPSTREAM_PORT = int(os.environ["UPSTREAM_PORT"])
LOCAL_PORT = int(os.environ["PORT"])
BASE_PATH = os.environ["BASE_PATH"].rstrip("/")

# Colon-separated dirs the /__wvres fast path may serve files from
# (extension dirs, the codium runtime, HOME for previews).
WVRES_ROOTS = [os.path.realpath(r)
               for r in os.environ.get("WVRES_ROOTS", "").split(":") if r]


def upstream_path(path):
    """Strip any incoming rnode/node prefix, then prepend the server base path."""
    m = re.match(r"^/(?:rnode|node)/[^/]+/\d+(.*)$", path)
    if m:
        path = m.group(1) or "/"
    return BASE_PATH + path


class ProxyHandler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _log(self, msg):
        print(msg, file=sys.stderr, flush=True)

    def _headers(self):
        headers = {}
        for k, v in self.headers.items():
            if k.lower() == "host":
                headers["Host"] = f"{UPSTREAM_HOST}:{UPSTREAM_PORT}"
            elif k.lower() == "connection":
                continue
            else:
                headers[k] = v
        # Always close upstream after each request: codium-server may answer
        # with chunked bodies and keep-alive, which would otherwise hang the
        # body-drain loop below.
        headers["Connection"] = "close"
        return headers

    def _read_body(self):
        length = self.headers.get("Content-Length")
        if length:
            return self.rfile.read(int(length))
        return None

    def _handle_websocket(self):
        path = upstream_path(self.path)
        headers = self._headers()
        headers["Connection"] = "Upgrade"
        headers["Upgrade"] = "websocket"

        upstream = socket.create_connection((UPSTREAM_HOST, UPSTREAM_PORT), timeout=60)

        lines = [f"GET {path} HTTP/1.1\r\n"]
        for k, v in headers.items():
            lines.append(f"{k}: {v}\r\n")
        lines.append("\r\n")
        upstream.sendall("".join(lines).encode("latin-1"))

        resp_bytes = b""
        while b"\r\n\r\n" not in resp_bytes:
            chunk = upstream.recv(4096)
            if not chunk:
                self.send_error(502, "Bad Gateway: upstream closed during handshake")
                upstream.close()
                return
            resp_bytes += chunk

        self.wfile.write(resp_bytes)
        self.wfile.flush()

        status_line = resp_bytes.split(b"\r\n", 1)[0].decode("latin-1")
        if " 101 " not in status_line:
            upstream.close()
            return

        try:
            while True:
                readable, _, _ = select.select([self.connection, upstream], [], [], 60)
                if not readable:
                    break
                if self.connection in readable:
                    data = self.connection.recv(65536)
                    if not data:
                        break
                    upstream.sendall(data)
                if upstream in readable:
                    data = upstream.recv(65536)
                    if not data:
                        break
                    self.wfile.write(data)
                    self.wfile.flush()
        except Exception as exc:
            self._log(f"websocket relay error: {exc}")
        finally:
            upstream.close()

    def _forward(self):
        if self.headers.get("Upgrade", "").lower() == "websocket":
            self._handle_websocket()
            return

        method = self.command
        path = upstream_path(self.path)
        headers = self._headers()
        body = self._read_body() if method in ("POST", "PUT", "PATCH") else None

        conn = http.client.HTTPConnection(UPSTREAM_HOST, UPSTREAM_PORT, timeout=60)

        for drop in ("proxy-authenticate", "proxy-authorization",
                     "te", "trailers", "transfer-encoding"):
            headers.pop(drop, None)
            headers.pop(drop.title(), None)

        try:
            conn.request(method, path, body=body, headers=headers)
            resp = conn.getresponse()
        except Exception as exc:
            self._log(f"upstream request error: {exc}")
            self.send_error(502, f"Bad Gateway: {exc}")
            return

        try:
            self.send_response(resp.status, resp.reason)

            hop_by_hop = {
                "connection", "keep-alive", "proxy-authenticate",
                "proxy-authorization", "te", "trailers", "transfer-encoding", "upgrade",
            }
            content_length = None
            for k, v in resp.getheaders():
                kl = k.lower()
                if kl in hop_by_hop:
                    continue
                if kl == "content-length":
                    content_length = v
                    continue
                if kl == "location":
                    # Strip the upstream authority so redirects stay on the
                    # OOD portal (Location: /rnode/<host>/<port>/...).
                    v = re.sub(r"^https?://[^/]+", "", v)
                self.send_header(k, v)

            if content_length:
                self.send_header("Content-Length", content_length)
            # Responses without Content-Length (chunked upstream, errors)
            # have no end-of-body marker once flattened, so signal close.
            self.send_header("Connection", "close")
            self.close_connection = True

            self.end_headers()

            if content_length:
                remaining = int(content_length)
                while remaining > 0:
                    chunk = resp.read(min(65536, remaining))
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    remaining -= len(chunk)
            else:
                while True:
                    chunk = resp.read(65536)
                    if not chunk:
                        break
                    self.wfile.write(chunk)
            self.wfile.flush()
        finally:
            conn.close()

    def _is_wvres(self):
        p = urlparse(self.path).path
        m = re.match(r"^/(?:rnode|node)/[^/]+/\d+(.*)$", p)
        if m:
            p = m.group(1) or "/"
        return p == "/__wvres"

    def _serve_wvres(self):
        """Serve a webview resource straight off disk. The service worker
        prefers this over its postMessage->extension-host round-trip, which
        made multi-MB webview bundles (Continue's gui) load very slowly."""
        target = parse_qs(urlparse(self.path).query).get("path", [""])[0]
        real = os.path.realpath(target) if target.startswith("/") else ""
        if not real or not any(real == r or real.startswith(r + "/")
                               for r in WVRES_ROOTS):
            self.send_error(403)
            return
        try:
            st = os.stat(real)
        except OSError:
            self.send_error(404)
            return
        ctype = mimetypes.guess_type(real)[0] or "application/octet-stream"
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(st.st_size))
        self.send_header("ETag", f'"{st.st_mtime_ns:x}-{st.st_size:x}"')
        self.send_header("Cache-Control", "no-cache")
        self.send_header("Connection", "close")
        self.end_headers()
        if self.command == "HEAD":
            return
        try:
            with open(real, "rb") as f:
                while chunk := f.read(65536):
                    self.wfile.write(chunk)
        except OSError:
            pass

    def do_GET(self):
        if self._is_wvres():
            self._serve_wvres()
        else:
            self._forward()

    def do_HEAD(self):
        if self._is_wvres():
            self._serve_wvres()
        else:
            self._forward()

    def do_POST(self):
        self._forward()

    def do_PUT(self):
        self._forward()

    def do_PATCH(self):
        self._forward()

    def do_DELETE(self):
        self._forward()

    def do_OPTIONS(self):
        self._forward()

    def log_message(self, fmt, *args):
        pass


server = http.server.ThreadingHTTPServer(("0.0.0.0", LOCAL_PORT), ProxyHandler)
server.allow_reuse_address = True
server.request_queue_size = 128
print(f"VSCodium prefix proxy on 0.0.0.0:{LOCAL_PORT} -> "
      f"http://{UPSTREAM_HOST}:{UPSTREAM_PORT}{BASE_PATH}", flush=True)
server.serve_forever()
