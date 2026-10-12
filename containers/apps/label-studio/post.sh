for e in /opt/envs/*/; do [ "$e" = "/opt/envs/labelstudio/" ] || rm -rf "$e"; done
/opt/envs/labelstudio/bin/python --version >/dev/null || { echo 'FATAL: labelstudio env missing'; exit 1; }
