for e in /opt/envs/*/; do [ "$e" = "/opt/envs/ray/" ] || rm -rf "$e"; done
/opt/envs/ray/bin/python --version >/dev/null || { echo 'FATAL: ray env missing'; exit 1; }
