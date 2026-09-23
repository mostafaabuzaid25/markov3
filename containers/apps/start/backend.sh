#!/bin/bash
[ -f /opt/apps/start-src/server.R ] || { echo "ERROR: START source missing" >&2; exit 1; }
export R_LIBS_USER="/opt/rshiny/lib/R/library${R_LIBS_USER:+:$R_LIBS_USER}"
cd /opt/apps/start-src
exec /opt/rshiny/bin/Rscript - <<'RSCRIPT'
port <- as.integer(Sys.getenv("BACKEND_PORT"))
options(shiny.port = port, shiny.host = "127.0.0.1")
shiny::runApp(".", port = port, host = "127.0.0.1", launch.browser = FALSE)
RSCRIPT
