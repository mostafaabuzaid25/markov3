rm -rf /opt/envs
for f in /opt/galaxy/.venv/bin/*; do
    head -1 "$f" 2>/dev/null | grep -q '^#!.*galaxy-runtime' && \
        sed -i '1s|.*|#!/opt/galaxy/.venv/bin/python|' "$f"
done
/opt/galaxy/.venv/bin/gunicorn --version >/dev/null 2>&1 || { echo 'FATAL: galaxy venv broken'; exit 1; }
