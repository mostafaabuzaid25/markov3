#!/usr/bin/env python3
"""HTTP/HTTPS and WebSocket reverse proxy for the COPS OnDemand app.

Listens on $PORT, strips the OnDemand /rnode/ or /node/ prefix if present,
rewrites the Host header to the upstream COPS host, and forwards the request
over HTTPS to $REMOTE_HOST:$REMOTE_PORT. WebSocket upgrade is supported.
"""
import http.client
import http.server
import os
import re
import select
import socket
import ssl
import sys

REMOTE_HOST = os.environ.get("REMOTE_HOST", "192.168.216.44")
REMOTE_PORT = int(os.environ.get("REMOTE_PORT", "443"))
LOCAL_PORT = int(os.environ["PORT"])
BIND_HOST = os.environ.get("BIND_HOST", "0.0.0.0")

# Allow the COPS self-signed/untrusted certificate.
SSL_CONTEXT = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
SSL_CONTEXT.check_hostname = False
SSL_CONTEXT.verify_mode = ssl.CERT_NONE

# Host header to send upstream.
if REMOTE_PORT in (80, 443):
    UPSTREAM_HOST = REMOTE_HOST
else:
    UPSTREAM_HOST = f"{REMOTE_HOST}:{REMOTE_PORT}"


def strip_rnode_prefix(path):
    """If the path contains an OnDemand rnode/node prefix, strip it.

    The OOD reverse proxy may or may not strip the prefix before talking to us,
    so this handles both cases.
    """
    m = re.match(r"^/(?:rnode|node)/[^/]+/\d+/(.*)$", path)
    if m:
        return "/" + m.group(1)
    return path


class ProxyHandler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _log(self, msg):
        print(msg, file=sys.stderr, flush=True)

    def _strip_and_headers(self):
        """Return the stripped request path and a headers dict for upstream."""
        path = strip_rnode_prefix(self.path)
        headers = {}
        for k, v in self.headers.items():
            if k.lower() == "host":
                headers["Host"] = UPSTREAM_HOST
            elif k.lower() == "connection" and v.lower() == "keep-alive":
                # We will close upstream after the request.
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
        """Manually perform the WebSocket handshake, then relay frames."""
        path = strip_rnode_prefix(self.path)
        headers = {}
        for k, v in self.headers.items():
            if k.lower() == "host":
                headers["Host"] = UPSTREAM_HOST
            else:
                headers[k] = v
        # Ensure the handshake headers are exactly right.
        headers["Connection"] = "Upgrade"
        headers["Upgrade"] = "websocket"

        # Open raw TLS connection to upstream.
        upstream = socket.create_connection((REMOTE_HOST, REMOTE_PORT), timeout=60)
        upstream = SSL_CONTEXT.wrap_socket(upstream, server_hostname=REMOTE_HOST)

        # Build and send the upgrade request.
        lines = [f"GET {path} HTTP/1.1\r\n"]
        for k, v in headers.items():
            lines.append(f"{k}: {v}\r\n")
        lines.append("\r\n")
        upstream.sendall("".join(lines).encode("latin-1"))

        # Read the response up to the end of headers.
        resp_bytes = b""
        while b"\r\n\r\n" not in resp_bytes:
            chunk = upstream.recv(4096)
            if not chunk:
                self.send_error(502, "Bad Gateway: upstream closed during handshake")
                upstream.close()
                return
            resp_bytes += chunk

        # Forward the full HTTP response to the client.
        self.wfile.write(resp_bytes)
        self.wfile.flush()

        # If the handshake failed, close and return.
        status_line = resp_bytes.split(b"\r\n", 1)[0].decode("latin-1")
        if " 101 " not in status_line:
            upstream.close()
            return

        # Bidirectional relay of WebSocket frames.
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
        path, headers = self._strip_and_headers()
        body = self._read_body() if method in ("POST", "PUT", "PATCH") else None

        conn = http.client.HTTPSConnection(
            REMOTE_HOST, REMOTE_PORT, context=SSL_CONTEXT, timeout=60
        )

        # Drop only hop-by-hop headers that the http.client connection can not reuse.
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
                self.send_header(k, v)

            if content_length:
                self.send_header("Content-Length", content_length)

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

    def do_GET(self):
        self._forward()

    def do_HEAD(self):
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
        # Keep logging minimal to avoid filling output.log on every asset.
        pass


server = http.server.ThreadingHTTPServer((BIND_HOST, LOCAL_PORT), ProxyHandler)
server.allow_reuse_address = True
server.request_queue_size = 128
print(f"COPS HTTP/WS proxy on {BIND_HOST}:{LOCAL_PORT} -> https://{REMOTE_HOST}:{REMOTE_PORT}",
      flush=True)
server.serve_forever()
