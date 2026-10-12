#!/bin/bash
# Smoke check: shinyheatmaply.sif executes, common layer present, python/openssl ok.
SIF=/scratch/markov3/users/mxa1026/containers/sif/shinyheatmaply.sif
APPT=/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer
$APPT exec "$SIF" bash -c '
  set -e
  test -f /opt/ood/proxy.py && test -f /etc/markov3/bashrc
  command -v bash openssl curl hostname
  [ "'web'" = web ] && { command -v httpd; test -f /etc/httpd/modules/mod_ssl.so; }
  echo "SMOKE OK"'
