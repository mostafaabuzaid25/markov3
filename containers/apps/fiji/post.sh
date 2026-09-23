rm -rf /opt/envs
test -x /opt/fiji/Fiji.app/ImageJ-linux64 || { echo 'FATAL: Fiji missing'; exit 1; }
