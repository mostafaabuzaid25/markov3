#!/bin/bash
# iDEP database baked at /opt/idep-db — run_app reads IDEP_DATABASE as the
# PARENT of data113/; per-species .db files download lazily and need a
# writable sibling dir, which is why the lazy-cache bind goes to scratch.
export IDEP_DATABASE="${IDEP_DATABASE:-/opt/idep-db}"
mkdir -p "$APP_STORE/idep-lazy-db"
cd /opt/apps/idep
exec /opt/rshiny/bin/Rscript - <<'RSCRIPT'
port <- as.integer(Sys.getenv("BACKEND_PORT"))
options(shiny.port = port, shiny.host = "127.0.0.1")
idepGolem::run_app()
RSCRIPT
