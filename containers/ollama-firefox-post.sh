#!/bin/bash
# add firefox (kiosk browser for openwebui/desktop apps) — baked, no runtime dl
set -x
export TMPDIR=/tmp
dnf -y install -q firefox 2>&1 | tail -3 || \
  { dnf -y install -q epel-release 2>&1 | tail -2; dnf -y install -q firefox 2>&1 | tail -3; }
command -v firefox || { echo "FATAL: firefox missing"; exit 1; }
firefox --version 2>/dev/null | head -1 || /usr/lib64/firefox/firefox --version | head -1
