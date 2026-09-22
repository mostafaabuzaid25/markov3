#!/bin/bash
# post.sh for codeserver.sif (base: rhel9-ollama.sif)
# code-server + git baked in; ollama + webui-venv come from the base.
set -x
export PATH=/usr/local/bin:$PATH
dnf -y install -q git && dnf clean all

CS_VER=4.96.2
wget -qO /tmp/cs.tgz "https://github.com/coder/code-server/releases/download/v${CS_VER}/code-server-${CS_VER}-linux-amd64.tar.gz" && \
    mkdir -p /opt/code-server && \
    tar -xzf /tmp/cs.tgz -C /opt/code-server --strip-components=1 && \
    rm -f /tmp/cs.tgz || echo "WARN: code-server fetch failed"
ln -sf /opt/code-server/bin/code-server /usr/local/bin/code-server
/opt/code-server/bin/code-server --version || echo "WARN: code-server check failed"
