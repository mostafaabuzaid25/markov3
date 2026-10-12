#!/bin/bash
cd "${RADIANT_WORKDIR:-$HOME}"
exec /opt/rshiny/bin/Rscript - <<'RSCRIPT'
options(radiant.launch_dir = getwd())
shiny::runApp(
  system.file("app", package = "radiant"),
  port = as.integer(Sys.getenv("BACKEND_PORT")),
  host = "127.0.0.1",
  launch.browser = FALSE
)
RSCRIPT
