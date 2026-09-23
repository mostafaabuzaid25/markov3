#!/bin/bash
exec /opt/rshiny/bin/Rscript - <<'RSCRIPT'
port <- as.integer(Sys.getenv("BACKEND_PORT"))
options(shiny.port = port, shiny.host = "127.0.0.1")
sce <- scater::mockSCE(ncells = 200, ngenes = 2000)
app <- iSEE::iSEE(sce, runLocal = FALSE)
if (is.null(app)) {
  iSEE::iSEE(sce)
} else {
  shiny::runApp(app, host = "127.0.0.1", port = port, launch.browser = FALSE)
}
RSCRIPT
