#!/bin/bash
# post.sh for paraview.sif (base: rhel9-xfce.sif)
set -x
dnf -y install -q wget bzip2 tar xz which fontconfig \
    mesa-libGL mesa-libEGL libX11 libXext libXrender libICE libSM \
    libXrandr libXcursor libXi libXtst libxkbcommon dbus-libs \
    alsa-lib nss expat && dnf clean all

PV_VER=6.0.1
PV_TGZ=ParaView-${PV_VER}-MPI-Linux-Python3.12-x86_64.tar.gz
wget -qO /tmp/pv.tgz "https://www.paraview.org/files/v6.0/${PV_TGZ}" \
 || { echo "FATAL: ParaView download failed"; exit 1; }
mkdir -p /opt/paraview
tar -xzf /tmp/pv.tgz -C /opt/paraview --strip-components=1 \
    || { echo "FATAL: ParaView extract failed"; exit 1; }
rm -f /tmp/pv.tgz
[ -x /opt/paraview/bin/paraview ] || { echo "FATAL: paraview binary missing"; exit 1; }
/opt/paraview/bin/pvpython --version 2>&1 | head -1 || true
