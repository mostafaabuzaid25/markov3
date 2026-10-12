for e in /opt/envs/*/; do [ "$e" = "/opt/envs/tensorboard/" ] || rm -rf "$e"; done
/opt/envs/tensorboard/bin/python --version >/dev/null || { echo 'FATAL: tensorboard env missing'; exit 1; }
