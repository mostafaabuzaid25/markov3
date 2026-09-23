#!/bin/bash
exec /opt/jvenv/bin/jupyter ${SERVER_TYPE:-lab} --config="$CONFIG_FILE"
