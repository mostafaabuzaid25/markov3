rm -rf /opt/envs/{cellprofiler,napari,qgis} /opt/fiji
rm -rf /opt/relion/himena-env   # copied separately to /opt/envs/himena
/opt/relion/bin/relion_refine --version >/dev/null 2>&1 || { echo 'FATAL: relion env broken'; exit 1; }
/opt/envs/himena/bin/python -c 'import himena' || { echo 'FATAL: himena env broken'; exit 1; }
