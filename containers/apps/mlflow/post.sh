for e in /opt/envs/*/; do [ "$e" = "/opt/envs/mlflow/" ] || rm -rf "$e"; done
/opt/envs/mlflow/bin/python --version >/dev/null || { echo 'FATAL: mlflow env missing'; exit 1; }
