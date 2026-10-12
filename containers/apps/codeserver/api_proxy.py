#!/usr/bin/env python3
"""OpenAI-compatible API proxy for the session's private Ollama.

Listens on OLLAMA_API_PORT and forwards every request to Ollama on
OLLAMA_LOCAL_PORT (loopback). Requires:

    Authorization: Bearer <SESSION_API_TOKEN>

where SESSION_API_TOKEN is a per-session random token generated in
before.sh (not the session UUID, which appears in dashboard URLs).
Without a matching bearer token the request gets a 401 and never
reaches Ollama.

Stdlib only; streams response bodies so Ollama SSE/streaming works.
"""

import http.server
import os
import shutil
import urllib.error
import urllib.request

SESSION_TOKEN = os.environ["SESSION_API_TOKEN"]
UPSTREAM = f"http://127.0.0.1:{os.environ['OLLAMA_LOCAL_PORT']}"
PORT = int(os.environ["OLLAMA_API_PORT"])

HOP_BY_HOP = {
    "host", "authorization", "content-length", "connection",
    "transfer-encoding", "keep-alive", "proxy-authorization",
}


class Handler(http.server.BaseHTTPRequestHandler):

    def _authed(self):
        return self.headers.get("Authorization") == f"Bearer {SESSION_TOKEN}"

    def _reject(self):
        body = (b'{"error":{"message":"invalid or missing API key",'
                b'"type":"invalid_request_error"}}')
        self.send_response(401)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _proxy(self):
        if not self._authed():
            self._reject()
            return

        body = None
        if "Content-Length" in self.headers:
            body = self.rfile.read(int(self.headers["Content-Length"]))

        req = urllib.request.Request(
            UPSTREAM + self.path, data=body, method=self.command)
        for k, v in self.headers.items():
            if k.lower() not in HOP_BY_HOP:
                req.add_header(k, v)

        try:
            resp = urllib.request.urlopen(req)
        except urllib.error.HTTPError as e:
            resp = e

        self.send_response(resp.status)
        for k, v in resp.headers.items():
            if k.lower() not in HOP_BY_HOP:
                self.send_header(k, v)
        self.end_headers()
        shutil.copyfileobj(resp, self.wfile)

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = _proxy

    def log_message(self, fmt, *args):
        pass


http.server.ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
