#!/bin/bash
# post.sh for imaging.sif (base: rhel9-xfce.sif)
set -x
dnf -y install -q wget bzip2 tar unzip which fontconfig \
    dejavu-sans-fonts mesa-libGL libX11 libXext libXrender libICE \
    libSM libXrandr libXcursor libXi libXtst libxkbcommon \
    alsa-lib cups-libs nss dbus-libs expat mariadb-devel \
    gcc gcc-c++ make \
    java-11-openjdk java-11-openjdk-headless java-11-openjdk-devel \
    && dnf clean all
wget -qO- https://micro.mamba.pm/api/micromamba/linux-64/latest | \
    tar -xj -C /usr/local/bin --strip-components=1 bin/micromamba
export MAMBA_ROOT_PREFIX=/opt/mamba
mkdir -p /opt/envs

[ -x /opt/envs/napari/bin/napari ] || {
    rm -rf /opt/envs/napari
    micromamba create -y -p /opt/envs/napari -c conda-forge \
        python=3.11 napari pyqt || { echo "FATAL: napari env failed"; exit 1; }
}

[ -x /opt/envs/qgis/bin/qgis ] || {
    rm -rf /opt/envs/qgis
    micromamba create -y -p /opt/envs/qgis -c conda-forge qgis || \
        { echo "FATAL: qgis env failed"; exit 1; }
}

# cellprofiler 4.2.x pins scipy==1.9.0, scikit-image==0.18.3,
# scikit-learn<1 — binary wheels for those only exist for python 3.8.
/opt/envs/cellprofiler/bin/python -c 'import cellprofiler' 2>/dev/null || {
    rm -rf /opt/envs/cellprofiler
    micromamba create -y -p /opt/envs/cellprofiler -c conda-forge \
        "python=3.8" "wxpython" "openjdk" pip "setuptools<70" wheel \
        "scipy==1.9.0" "scikit-image==0.18.3" "scikit-learn<1" || \
        { echo "FATAL: cp env base failed"; exit 1; }
}
if [ -x /opt/envs/cellprofiler/bin/python ]; then
    # javac/mysql_config/gcc needed by python-javabridge/mysqlclient builds
    export PATH=/opt/envs/cellprofiler/bin:$PATH
    /opt/envs/cellprofiler/bin/python -m pip install --quiet cellprofiler || \
        echo "WARN: cellprofiler pip failed"
fi

# Fiji (bundled JDK kit — ImageJ updater still uses system java)
wget -qO /tmp/fiji.zip "https://downloads.imagej.net/fiji/latest/fiji-latest-linux64-jdk.zip" && \
    unzip -q /tmp/fiji.zip -d /opt && mv /opt/Fiji /opt/fiji && \
    rm -f /tmp/fiji.zip || { echo "FATAL: Fiji fetch failed"; exit 1; }
# the app execs ImageJ-linux64 (old kit name); new kit ships fiji-linux-x64
ln -sf fiji-linux-x64 /opt/fiji/ImageJ-linux64
[ -x /opt/fiji/ImageJ-linux64 ] || { echo "FATAL: Fiji binary missing"; exit 1; }

# hard gates — these are what the four apps exec
[ -x /opt/envs/napari/bin/napari ] || { echo "FATAL: napari missing"; exit 1; }
[ -x /opt/envs/qgis/bin/qgis ] || { echo "FATAL: qgis missing"; exit 1; }
/opt/envs/cellprofiler/bin/python -c 'import cellprofiler' || \
    { echo "FATAL: cellprofiler missing"; exit 1; }

echo "imaging envs: $(ls /opt/envs /opt 2>/dev/null)"
micromamba clean -afy
