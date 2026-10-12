#!/usr/bin/env python3
"""Generic OOD-facing reverse proxy for Markov3 Batch Connect apps.

Listens on 0.0.0.0:$PORT (the OOD_PORT written to connection.yml), strips the
OnDemand /rnode/ or /node/ prefix if present, and forwards to the session-local
Apache TLS endpoint at https://127.0.0.1:$REMOTE_PORT. The self-signed
session certificate is intentionally not verified (COPS model).

Supports GET/POST/PUT/PATCH/DELETE/OPTIONS/HEAD and WebSocket upgrade.
Location headers on redirects are rewritten to the public origin so
ProxyPassReverse-style behaviour holds through the OOD portal.
"""
import http.client
import http.server
import os
import re
import select
import socket
import ssl
import sys

REMOTE_HOST = os.environ.get("REMOTE_HOST", "127.0.0.1")
REMOTE_PORT = int(os.environ.get("REMOTE_PORT", "443"))
LOCAL_PORT = int(os.environ["PORT"])

SSL_CONTEXT = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
SSL_CONTEXT.check_hostname = False
SSL_CONTEXT.verify_mode = ssl.CERT_NONE

UPSTREAM_HOST = f"{REMOTE_HOST}:{REMOTE_PORT}"


STRIP_PREFIX = os.environ.get("PROXY_STRIP_PREFIX", "1") not in ("0", "false", "no")


def strip_rnode_prefix(path):
    if not STRIP_PREFIX:
        return path
    m = re.match(r"^/(?:rnode|node)/[^/]+/\d+/(.*)$", path)
    if m:
        return "/" + m.group(1)
    return path


class ProxyHandler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _log(self, msg):
        print(msg, file=sys.stderr, flush=True)

    def _strip_and_headers(self):
        path = strip_rnode_prefix(self.path)
        headers = {}
        for k, v in self.headers.items():
            kl = k.lower()
            if kl == "host":
                headers["Host"] = UPSTREAM_HOST
            elif kl == "connection" and v.lower() == "keep-alive":
                headers["Connection"] = "close"
            else:
                headers[k] = v
        return path, headers

    def _read_body(self):
        length = self.headers.get("Content-Length")
        if length:
            return self.rfile.read(int(length))
        return None

    def _handle_websocket(self):
        path = strip_rnode_prefix(self.path)
        headers = {}
        for k, v in self.headers.items():
            if k.lower() == "host":
                headers["Host"] = UPSTREAM_HOST
            else:
                headers[k] = v
        headers["Connection"] = "Upgrade"
        headers["Upgrade"] = "websocket"

        upstream = socket.create_connection((REMOTE_HOST, REMOTE_PORT), timeout=60)
        upstream = SSL_CONTEXT.wrap_socket(upstream, server_hostname=REMOTE_HOST)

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

    def _rewrite_location(self, value):
        """Map upstream loopback redirects back to a relative path."""
        for prefix in (
            f"https://{UPSTREAM_HOST}",
            f"http://{UPSTREAM_HOST}",
            f"https://127.0.0.1:{REMOTE_PORT}",
            f"http://127.0.0.1:{REMOTE_PORT}",
        ):
            if value.startswith(prefix):
                return value[len(prefix):] or "/"
        return value

    def _forward(self):
        if self.headers.get("Upgrade", "").lower() == "websocket":
            self._handle_websocket()
            return

        method = self.command
        path, headers = self._strip_and_headers()
        body = self._read_body() if method in ("POST", "PUT", "PATCH") else None

        conn = http.client.HTTPSConnection(
            REMOTE_HOST, REMOTE_PORT, context=SSL_CONTEXT, timeout=120
        )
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
                    v = self._rewrite_location(v)
                self.send_header(k, v)
            if content_length:
                self.send_header("Content-Length", content_length)
            else:
                # no length known (chunked upstream is de-chunked by
                # http.client) — close-delimit or HTTP/1.1 clients hang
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

    do_GET = do_HEAD = do_POST = do_PUT = do_PATCH = do_DELETE = do_OPTIONS = _forward

    def log_message(self, fmt, *args):
        pass


server = http.server.ThreadingHTTPServer(("0.0.0.0", LOCAL_PORT), ProxyHandler)
server.allow_reuse_address = True
server.request_queue_size = 128
print(f"OOD proxy on 0.0.0.0:{LOCAL_PORT} -> https://{REMOTE_HOST}:{REMOTE_PORT}",
      flush=True)
server.serve_forever()
