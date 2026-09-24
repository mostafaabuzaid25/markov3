#!/bin/bash
# fiftyone App server — mongod bundled in fiftyone-db; DB files under APP_STORE.
export FIFTYONE_DATABASE_DIR="${APP_STORE}/db"
export FIFTYONE_DEFAULT_DATASET_DIR="${APP_STORE}/datasets"
mkdir -p "$FIFTYONE_DATABASE_DIR" "$FIFTYONE_DEFAULT_DATASET_DIR"
# ~/.fiftyone (config/session state) -> scratch
mkdir -p "${APP_STORE}/fiftyone-home"
ln -sfn "${APP_STORE}/fiftyone-home" "${HOME}/.fiftyone"
cd "$APP_STORE"
exec /opt/envs/fiftyone/bin/fiftyone app launch --remote \
    --address 127.0.0.1 --port "${BACKEND_PORT}" --wait -1
