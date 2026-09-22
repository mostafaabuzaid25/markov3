#!/bin/bash
# post.sh for paraview.sif (base: rhel9-xfce.sif)
set -x
dnf -y install -q wget bzip2 tar xz which fontconfig \
    mesa-libGL mesa-libEGL libX11 libXext libXrender libICE libSM \
    libXrandr libXcursor libXi libXtst libxkbcommon dbus-libs \
    alsa-lib nss expat && dnf clean all

PV_VER=6.0.1
PV_TGZ=ParaView-${PV_VER}-MPI-Linux-Py3.12-x86_64.tar.gz
wget -qO /tmp/pv.tgz "https://www.paraview.org/paraview-downloads/download.php?submit=Download&version=v${PV_VER}&type=binary&os=Linux&downloadFile=${PV_TGZ}" \
 || wget -qO /tmp/pv.tgz "https://data.kitware.com/api/v1/file/hashsum/sha256/${PV_TGZ}" \
 || echo "WARN: primary ParaView URL failed"
mkdir -p /opt/paraview
tar -xzf /tmp/pv.tgz -C /opt/paraview --strip-components=1 2>/dev/null || \
    echo "WARN: ParaView extract failed — check URL"
rm -f /tmp/pv.tgz
[ -x /opt/paraview/bin/paraview ] && /opt/paraview/bin/paraview --version || \
    echo "WARN: paraview binary missing"
