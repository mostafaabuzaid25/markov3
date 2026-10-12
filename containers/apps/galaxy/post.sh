rm -rf /opt/envs
# Same /opt/py311 dangling-link fix as vllm — recreated in-image where the
# target exists (the links were removed from the source tree pre-%files).
ln -sf /opt/py311/bin/python /opt/galaxy/.venv/bin/python
ln -sf python /opt/galaxy/.venv/bin/python3
ln -sf python /opt/galaxy/.venv/bin/python3.11
for f in /opt/galaxy/.venv/bin/*; do
    head -1 "$f" 2>/dev/null | grep -q '^#!.*galaxy-runtime' && \
        sed -i '1s|.*|#!/opt/galaxy/.venv/bin/python|' "$f"
done
/opt/galaxy/.venv/bin/gunicorn --version >/dev/null 2>&1 || { echo 'FATAL: galaxy venv broken'; exit 1; }
