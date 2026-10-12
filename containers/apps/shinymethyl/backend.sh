#!/bin/bash
exec /opt/rshiny/bin/Rscript - <<'RSCRIPT'
port <- as.integer(Sys.getenv("BACKEND_PORT"))
options(shiny.port = port, shiny.host = "127.0.0.1")
library(shinyMethyl)
library(shinyMethylData)
raw  <- shinyMethyl::orderByName(summary.tcga.raw)
norm <- shinyMethyl::orderByName(summary.tcga.norm)
runShinyMethyl(raw, norm)
RSCRIPT
