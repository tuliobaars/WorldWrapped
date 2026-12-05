# Where things live. Function definitions only.
#
#   shipped with the package   inst/app/www (the front end), inst/extdata (events, examples, news)
#   the chart data             option WorldWrapped.data, env WORLDWRAPPED_DATA, or data-raw/ in the
#                              working directory (the source tree); otherwise the synthetic sample
#   caches                     option WorldWrapped.cache, env WORLDWRAPPED_CACHE, or
#                              tools::R_user_dir("WorldWrapped", "cache")
#   extra event files          option WorldWrapped.events or env WORLDWRAPPED_EVENTS (a folder of CSVs)

ww_pkg_path <- function(...) {
  p <- system.file(..., package = "WorldWrapped")
  if (!nzchar(p)) stop("WorldWrapped: file not found in the package: ", file.path(...), call. = FALSE)
  p
}

ww_asset_dir <- function() ww_pkg_path("app", "www")

ww_extdata <- function(...) system.file("extdata", ..., package = "WorldWrapped")

ww_setting <- function(option, env, default = "") {
  v <- getOption(option, "")
  if (!nzchar(v)) v <- Sys.getenv(env, "")
  if (!nzchar(v)) default else v
}

ww_cache_dir <- function() ww_setting("WorldWrapped.cache", "WORLDWRAPPED_CACHE", tools::R_user_dir("WorldWrapped", "cache"))

#' Where the chart data is read from
#'
#' The parquet file of daily charts: the option `WorldWrapped.data`, else the environment variable
#' `WORLDWRAPPED_DATA`, else `data-raw/spotify_dataset.parquet` under the working directory (the
#' source tree), else `data/spotify_dataset.parquet` (where versions before the package kept it).
#'
#' @return A path, or `NA` when no chart file is found (the app then runs on a synthetic sample).
#' @examples
#' ww_data_path()
#' @export
ww_data_path <- function() {
  p <- ww_setting("WorldWrapped.data", "WORLDWRAPPED_DATA")
  if (nzchar(p)) return(p)
  cand <- file.path(getwd(), c("data-raw", "data"), "spotify_dataset.parquet")
  cand <- cand[file.exists(cand)]
  if (length(cand)) cand[1] else NA_character_
}

ww_event_dirs <- function() {
  extra <- ww_setting("WorldWrapped.events", "WORLDWRAPPED_EVENTS")
  d <- c(ww_extdata("events"), if (nzchar(extra)) extra)
  d[nzchar(d) & dir.exists(d)]
}
