#!/bin/bash
export LD_PRELOAD="/opt/py311/lib/libstdc++.so.6${LD_PRELOAD:+:$LD_PRELOAD}"
GX=/opt/galaxy
mkdir -p "$APP_STORE"/{config,data,files,tool-data,job-working,tmp,tools}
[ -f "$APP_STORE/config/tool_conf.xml" ] || \
    cp "$GX/config/tool_conf.xml.sample" "$APP_STORE/config/tool_conf.xml"
[ -f "$APP_STORE/config/shed_tool_conf.xml" ] || cat > "$APP_STORE/config/shed_tool_conf.xml" <<XML
<?xml version="1.0"?>
<toolbox tool_path="$APP_STORE/tools">
</toolbox>
XML
[ -f "$APP_STORE/config/galaxy.yml" ] || cat > "$APP_STORE/config/galaxy.yml" <<YML
galaxy:
  config_dir: "$APP_STORE/config"
  data_dir: "$APP_STORE/data"
  database_connection: "sqlite:///$APP_STORE/data/galaxy.sqlite"
  file_path: "$APP_STORE/files"
  tool_data_path: "$APP_STORE/tool-data"
  job_working_directory: "$APP_STORE/job-working"
  new_file_path: "$APP_STORE/tmp"
  builds_file_path: "$GX/tool-data/shared/ucsc/builds.txt"
  len_file_path: "$GX/tool-data/shared/ucsc/chrom"
  tool_config_file: "$APP_STORE/config/tool_conf.xml"
  shed_tool_config_file: "$APP_STORE/config/shed_tool_conf.xml"
  shed_tool_data_path: "$APP_STORE/tool-data"
  manage_dependency_relationships: false
  conda_auto_install: false
  conda_auto_init: false
  use_tool_dependencies: false
  allow_user_creation: true
  allow_user_dataset_purge: true
  enable_tool_shed_check: false
  require_login: false
  session_duration: 0
YML
export GALAXY_CONFIG_FILE="$APP_STORE/config/galaxy.yml"
export GALAXY_ROOT_DIR="$GX"
cd "$GX"
exec "$GX/.venv/bin/gunicorn" 'galaxy.webapps.galaxy.fast_factory:factory()' \
    --pythonpath "$GX/lib" -k galaxy.webapps.galaxy.workers.Worker \
    --bind "127.0.0.1:${BACKEND_PORT}" --workers 1 --timeout 300
