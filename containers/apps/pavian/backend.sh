#!/bin/bash
exec /opt/rshiny/bin/Rscript - <<'RSCRIPT'
port <- as.integer(Sys.getenv("BACKEND_PORT"))
options(shiny.port = port, shiny.host = "127.0.0.1")
fn <- pavian::runApp
args <- list()
if ("port" %in% names(formals(fn)) || "..." %in% names(formals(fn))) args$port <- port
if ("host" %in% names(formals(fn)) || "..." %in% names(formals(fn))) args$host <- "127.0.0.1"
do.call(fn, args)
RSCRIPT
