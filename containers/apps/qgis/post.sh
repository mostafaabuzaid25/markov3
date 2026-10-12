export MAMBA_ROOT_PREFIX=/opt/mamba
rm -rf /opt/envs/{cellprofiler,napari} /opt/fiji
rm -rf /opt/envs/qgis
/usr/local/bin/micromamba create -y -p /opt/envs/qgis -c conda-forge qgis || {
    echo 'FATAL: qgis env build failed'; exit 1; }
/opt/envs/qgis/bin/qgis --version >/dev/null 2>&1 || { echo 'FATAL: qgis env broken'; exit 1; }
micromamba clean -afy 2>/dev/null || /usr/local/bin/micromamba clean -afy 2>/dev/null || true
