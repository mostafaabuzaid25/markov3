#!/bin/bash
# shiny.gosling's use_gosling() writes a .gosling asset dir relative to the
# app dir — the baked copy is read-only, so run a session copy under TMPDIR.
APPSRC="$(/opt/rshiny/bin/Rscript -e "cat(system.file('examples/sarsCov2', package='shiny.gosling'))")"
APPDIR="${TMPDIR:-/tmp}/gosling-app"
rm -rf "$APPDIR"; cp -r "$APPSRC" "$APPDIR"
exec /opt/rshiny/bin/Rscript -e "options(shiny.host='127.0.0.1', shiny.port=as.integer(Sys.getenv('BACKEND_PORT'))); shiny::runApp('$APPDIR', launch.browser=FALSE)"
