#!/bin/bash
# post.sh for codeserver.sif (base: rhel9-ollama.sif)
# code-server + git baked in; ollama + webui-venv come from the base.
set -x
export PATH=/usr/local/bin:$PATH
dnf -y install -q git git-core && dnf clean all
# force-complete the git-core payload if the rpm db thinks it is installed
rpm -q git-core >/dev/null 2>&1 || dnf -y reinstall -q git git-core || true
[ -x /usr/bin/git ] || { echo "FATAL: git missing"; exit 1; }

CS_VER=4.96.2
[ -x /opt/code-server/bin/code-server ] || {
    wget -qO /tmp/cs.tgz "https://github.com/coder/code-server/releases/download/v${CS_VER}/code-server-${CS_VER}-linux-amd64.tar.gz" && \
        mkdir -p /opt/code-server && \
        tar -xzf /tmp/cs.tgz -C /opt/code-server --strip-components=1 && \
        rm -f /tmp/cs.tgz || { echo "FATAL: code-server fetch failed"; exit 1; }
}
ln -sf /opt/code-server/bin/code-server /usr/local/bin/code-server
/opt/code-server/bin/code-server --version || { echo "FATAL: code-server check"; exit 1; }
