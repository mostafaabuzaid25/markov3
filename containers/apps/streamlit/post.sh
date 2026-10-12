for e in /opt/envs/*/; do [ "$e" = "/opt/envs/streamlit/" ] || rm -rf "$e"; done
/opt/envs/streamlit/bin/python --version >/dev/null || { echo 'FATAL: streamlit env missing'; exit 1; }
