#!/bin/bash
# post.sh for imaging.sif (base: rhel9-xfce.sif)
set -x
dnf -y install -q wget bzip2 tar unzip which fontconfig \
    dejavu-sans-fonts mesa-libGL libX11 libXext libXrender libICE \
    libSM libXrandr libXcursor libXi libXtst libxkbcommon \
    alsa-lib cups-libs nss dbus-libs expat \
    java-11-openjdk java-11-openjdk-headless && dnf clean all
wget -qO- https://micro.mamba.pm/api/micromamba/linux-64/latest | \
    tar -xj -C /usr/local/bin --strip-components=1 bin/micromamba
export MAMBA_ROOT_PREFIX=/opt/mamba
mkdir -p /opt/envs

micromamba create -y -p /opt/envs/napari -c conda-forge \
    python=3.11 napari pyqt || echo "WARN: napari env failed"

micromamba create -y -p /opt/envs/qgis -c conda-forge qgis || \
    echo "WARN: qgis env failed"

micromamba create -y -p /opt/envs/cellprofiler -c conda-forge \
    python=3.11 wxpython openjdk pip || echo "WARN: cp env base failed"
if [ -x /opt/envs/cellprofiler/bin/python ]; then
    /opt/envs/cellprofiler/bin/python -m pip install --quiet cellprofiler || \
        echo "WARN: cellprofiler pip failed"
fi

# Fiji (nojre kit — Java 11 comes from the dnf install above)
wget -qO /tmp/fiji.zip "https://downloads.imagej.net/fiji/latest/fiji-nojre.zip" && \
    unzip -q /tmp/fiji.zip -d /opt && mv /opt/Fiji.app /opt/fiji && \
    rm -f /tmp/fiji.zip || echo "WARN: Fiji fetch failed"

echo "imaging envs: $(ls /opt/envs /opt 2>/dev/null)"
micromamba clean -afy
