#!/bin/bash
exec /opt/rshiny/bin/Rscript - <<'RSCRIPT'
port <- as.integer(Sys.getenv("BACKEND_PORT"))
options(shiny.port = port, shiny.host = "127.0.0.1",
        browser = function(url) invisible(NULL))
shinyHeatmaply::launch_heatmaply(as.matrix(mtcars), viewerType = "browserViewer")
RSCRIPT
