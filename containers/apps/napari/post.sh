rm -rf /opt/envs/{cellprofiler,qgis} /opt/fiji
/opt/envs/napari/bin/python -c 'import napari' || { echo 'FATAL: napari env broken'; exit 1; }
test -x /opt/envs/napari/bin/napari || { echo 'FATAL: napari binary missing'; exit 1; }
