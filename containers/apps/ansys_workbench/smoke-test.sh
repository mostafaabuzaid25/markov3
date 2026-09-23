#!/bin/bash
# Smoke check: ansys_workbench.sif executes, common layer present, python/openssl ok.
SIF=/scratch/markov3/users/mxa1026/containers/sif/ansys_workbench.sif
APPT=/mnt/vstor/CSE_MSE_RXF131/sdle-ondemand/apptainer/x86_64/bin/apptainer
$APPT exec "$SIF" bash -c '
  set -e
  test -f /opt/ood/proxy.py && test -f /etc/markov3/bashrc
  command -v bash openssl curl hostname
  [ "'vnc'" = web ] && { command -v httpd; test -f /etc/httpd/modules/mod_ssl.so; }
  echo "SMOKE OK"'
