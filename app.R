# WorldWrapped: deployment entry point (shiny::runApp(), Posit Connect, shinyapps.io).
# From the source tree it loads the package with pkgload; otherwise it uses the installed package.
# Interactive use: WorldWrapped::run_app().
if (file.exists("DESCRIPTION") && requireNamespace("pkgload", quietly = TRUE)) {
  pkgload::load_all(".", export_all = FALSE, helpers = FALSE, attach_testthat = FALSE, quiet = TRUE)
} else {
  library(WorldWrapped)
}
t0 <- Sys.time()
app <- WorldWrapped::ww_app()
message(sprintf("WorldWrapped: ready in %.1f s", as.numeric(difftime(Sys.time(), t0, units = "secs"))))
app
