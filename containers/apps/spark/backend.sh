#!/bin/bash
export PYSPARK_DRIVER_PYTHON=/opt/spark/bin/python3
cd "${NOTEBOOK_ROOT:-$HOME}"
exec /opt/spark/bin/jupyter lab --config="$CONFIG_FILE"
