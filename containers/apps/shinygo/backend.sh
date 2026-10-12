#!/bin/bash
# data104b (23G reference DB) is bound read-only from shared scratch —
# reference data, not a runtime env. See containers/apps/shinygo/README.
export IDEP_DATABASE="${IDEP_DATABASE:-/scratch/markov3/users/shinygo-runtime/data104b/}"
[ -f "$IDEP_DATABASE/convertIDs.db" ] || {
    echo "ERROR: ShinyGO database missing at $IDEP_DATABASE" >&2; exit 1; }
cd /opt/apps/shinygo
exec /opt/rshiny/bin/Rscript - <<'RSCRIPT'
port <- as.integer(Sys.getenv("BACKEND_PORT"))
options(shiny.port = port, shiny.host = "127.0.0.1")
shiny::runApp(".", port = port, host = "127.0.0.1", launch.browser = FALSE)
RSCRIPT
