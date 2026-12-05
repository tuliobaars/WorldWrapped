# One build for every target (taiga DLV-01 / LUM-E-01). From the package root:
#   Rscript tools/build.R             refresh the analysis cache if the data changed, write dist/worldwrapped.html
#   Rscript tools/build.R --rebuild   recompute the analysis cache from the parquet file first
#   Rscript tools/build.R --media     retrieve album covers and previews first (network; once: later runs
#                                     only fetch songs that are new), stored in data-raw/media
# The Shiny app needs no build step: WorldWrapped::run_app() (or shiny::runApp() on this folder) uses
# the same cache and the same front end.
args <- commandArgs(trailingOnly = TRUE)
local({
  file_arg <- grep("^--file=", commandArgs(FALSE), value = TRUE)
  if (length(file_arg)) setwd(dirname(dirname(normalizePath(sub("^--file=", "", file_arg)))))
})
if (file.exists("DESCRIPTION") && requireNamespace("pkgload", quietly = TRUE)) {
  pkgload::load_all(".", export_all = FALSE, helpers = FALSE, quiet = TRUE)
} else {
  library(WorldWrapped)
}
bundle <- WorldWrapped::ww_load_bundle(rebuild = "--rebuild" %in% args)
if ("--media" %in% args) {
  tr <- bundle$data$all$tracks
  ids <- WorldWrapped:::ww_media_wanted(bundle)
  WorldWrapped::ww_media_fetch(ids, tr$name[match(ids, tr$sid)], tr$artists[match(ids, tr$sid)])
}
t0 <- Sys.time()
out <- WorldWrapped::ww_export_html(bundle, file.path("dist", "worldwrapped.html"))
message(sprintf("WorldWrapped: wrote %s (%.1f MB) in %.0f s", out, file.size(out) / 1e6,
                as.numeric(difftime(Sys.time(), t0, units = "secs"))))
