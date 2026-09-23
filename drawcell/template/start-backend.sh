#!/bin/bash
exec /opt/rshiny/bin/Rscript -e "options(shiny.host='127.0.0.1', shiny.port=as.integer(Sys.getenv('BACKEND_PORT'))); shiny::runApp(system.file('shinyApp/drawCellShiny', package='drawCell'), launch.browser=FALSE)"
