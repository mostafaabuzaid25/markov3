#!/bin/bash
exec /opt/rshiny/bin/Rscript - <<'RSCRIPT'
port <- as.integer(Sys.getenv("BACKEND_PORT"))
options(shiny.port = port, shiny.host = "127.0.0.1")
shiny::runApp("/opt/apps/example_shiny", port = port, host = "127.0.0.1", launch.browser = FALSE)
RSCRIPT
