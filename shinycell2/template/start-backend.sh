#!/bin/bash
# shinycell2 backend — serve a user-selected ShinyCell2-generated app
# directory (must contain server.R + ui.R). Empty/invalid selection gets
# the built-in instructions app so the session never 502s.
exec /opt/rshiny/bin/Rscript - <<'RSCRIPT'
port <- as.integer(Sys.getenv("BACKEND_PORT"))
app_dir <- Sys.getenv("SC2_APP_DIR")
options(shiny.port = port, shiny.host = "127.0.0.1")

valid <- nzchar(app_dir) && dir.exists(app_dir) &&
         file.exists(file.path(app_dir, "server.R")) &&
         file.exists(file.path(app_dir, "ui.R"))

if (valid) {
  shiny::runApp(app_dir, host = "127.0.0.1", port = port,
                launch.browser = FALSE)
} else {
  # Instructions landing app — always serves so the health gate passes.
  ui <- shiny::fluidPage(
    shiny::titlePanel("ShinyCell2"),
    shiny::p("No ShinyCell2 app directory was selected, or the directory",
             "does not contain server.R and ui.R."),
    shiny::tags$ol(
      shiny::tags$li("In R, generate your app: ",
        shiny::code("ShinyCell2::makeShinyApp(obj, scConf, ",
                    "shiny.dir = \"/scratch/.../myapp\")")),
      shiny::tags$li("Relaunch this app and select that directory.")),
    shiny::p("ShinyCell2 ", as.character(packageVersion("ShinyCell2")),
             " is installed in this image for in-session generation too."))
  server <- function(input, output, session) {}
  shiny::runApp(list(ui = ui, server = server), host = "127.0.0.1",
                port = port, launch.browser = FALSE)
}
RSCRIPT
