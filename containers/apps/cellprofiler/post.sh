rm -rf /opt/envs/{napari,qgis} /opt/fiji
/opt/envs/cellprofiler/bin/python -c 'import cellprofiler_core' || { echo 'FATAL: cellprofiler env broken'; exit 1; }
test -x /opt/envs/cellprofiler/bin/cellprofiler || { echo 'FATAL: cellprofiler binary missing'; exit 1; }
