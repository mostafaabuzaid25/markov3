#!/bin/bash
# Generate the session-local self-signed TLS cert for the Apache hop.
# Output: $TLS_DIR/cert.pem + key.pem. SANs: localhost, 127.0.0.1, hostname.
set -euo pipefail
TLS_DIR="${1:?usage: gen-cert.sh <tls_dir>}"
mkdir -p "$TLS_DIR"
HOST=$(hostname 2>/dev/null || echo localhost)
openssl req -x509 -newkey rsa:2048 -nodes -days 2 \
    -keyout "$TLS_DIR/key.pem" -out "$TLS_DIR/cert.pem" \
    -subj "/CN=${HOST}-ood-session" \
    -addext "subjectAltName=DNS:localhost,DNS:${HOST},IP:127.0.0.1" \
    2>/dev/null
chmod 600 "$TLS_DIR/key.pem"
