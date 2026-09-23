#!/bin/bash
exec /opt/rshiny/bin/Rscript - <<'RSCRIPT'
library(shiny)
library(esquisse)
ui <- fluidPage(
  tags$style("body{padding:8px}"),
  esquisse_ui(id = "esquisse", header = FALSE)
)
server <- function(input, output, session) {
  data_rv <- reactiveValues(data = iris, name = "iris")
  esquisse_server(id = "esquisse", data_rv = data_rv)
}
shiny::runApp(
  shinyApp(ui, server),
  port = as.integer(Sys.getenv("BACKEND_PORT")),
  host = "127.0.0.1",
  launch.browser = FALSE
)
RSCRIPT
