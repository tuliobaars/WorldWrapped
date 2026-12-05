# WorldWrapped doctor: finds the usual reasons devtools::test() or devtools::check() fail on a copy of
# the project, and says how to fix each. Run it from the package root (the folder with DESCRIPTION):
#   Rscript tools/doctor.R          (a clean R, no packages attached)
#   source("tools/doctor.R")        (inside RStudio: also checks your session for stray copies)
# It reads files only; it changes nothing.
local({
  ok <- TRUE
  say <- function(...) cat(..., "\n", sep = "")
  bad <- function(...) { ok <<- FALSE; say("  \u2717 ", ...) }
  good <- function(...) say("  \u2713 ", ...)

  # This version's exported functions, and the file that defines each.
  exports <- c(run_app = "delivery.R", ww_app = "delivery.R", ww_data_path = "paths.R", ww_eda_validate = "eda.R",
               ww_export_html = "delivery.R", ww_indexes = "stocks.R", ww_indexes_fetch = "stocks.R",
               ww_load_bundle = "cache.R", ww_news_fetch = "news_desk.R", ww_news_sources = "news_desk.R",
               ww_read_charts = "data.R", ww_you_read = "you.R", ww_you_summary = "you.R", ww_media = "media.R",
               ww_media_fetch = "media.R")
  files <- c("_disable_autoload.R", "analysis.R", "cache.R", "data.R", "delivery.R", "eda.R", "events.R", "globals.R",
             "lumen.R", "media.R", "mod_audio_dna.R", "mod_country.R", "mod_events.R", "mod_explore.R", "mod_hero.R", "mod_insights.R",
             "mod_journey.R", "mod_news.R", "mod_overview.R", "mod_stocks.R", "mod_wrapped_story.R", "mod_you.R",
             "news_desk.R", "news.R", "page.R", "paths.R", "stocks.R", "story_slides.R", "taiga_lite.R",
             "WorldWrapped-package.R", "you.R")

  say("WorldWrapped doctor, in ", normalizePath("."))
  if (!file.exists("DESCRIPTION")) { say("  \u2717 No DESCRIPTION here: run this from the package root."); return(invisible(FALSE)) }
  d <- read.dcf("DESCRIPTION")
  if (!identical(unname(d[1, "Package"]), "WorldWrapped")) bad("DESCRIPTION is not WorldWrapped's (Package: ", d[1, "Package"], ").")

  say("\n1. The files in R/")
  have <- list.files("R", pattern = "\\.[Rr]$")
  miss <- setdiff(files, have)
  if (length(miss)) bad("Missing from R/: ", paste(miss, collapse = ", "), ". Copy the whole R/ folder of this version (the NAMESPACE expects them).")
  else good("Every file of this version is there.")
  extra <- setdiff(have, files)
  if (length(extra)) say("  ! Extra files in R/ (from another version, or yours): ", paste(extra, collapse = ", "),
                         ". If they define the same functions, the last one loaded wins.")
  defs <- list()
  for (f in have) {
    ex <- tryCatch(parse(file.path("R", f), keep.source = FALSE), error = function(e) e)
    if (inherits(ex, "error")) { bad(f, " does not parse: ", conditionMessage(ex)); next }
    for (e in as.list(ex)) {
      if (is.call(e) && is.name(e[[1]]) && as.character(e[[1]]) %in% c("<-", "=") && is.name(e[[2]]) && is.call(e[[3]]) &&
          identical(as.character(e[[3]][[1]]), "function")) defs[[as.character(e[[2]])]] <- c(defs[[as.character(e[[2]])]], f)
    }
  }

  say("\n2. NAMESPACE against R/")
  ns <- if (file.exists("NAMESPACE")) sub("^export\\((.*)\\)$", "\\1", grep("^export\\(", readLines("NAMESPACE"), value = TRUE)) else character()
  undefined <- ns[!ns %in% names(defs)]
  if (length(undefined)) {
    bad("NAMESPACE exports functions that no file in R/ defines: ", paste(undefined, collapse = ", "), ".")
    where <- exports[undefined]
    say("    They live in: ", paste(paste0(undefined, " (R/", ifelse(is.na(where), "?", where), ")"), collapse = ", "), ".")
    say("    Your R/ folder is older than your NAMESPACE. Copy this version's R/ folder, or run devtools::document()")
    say("    to rebuild NAMESPACE from the R/ you have.")
  } else good("Every export is defined (", length(ns), " exports).")
  dup <- names(defs)[lengths(defs) > 1 & names(defs) %in% ns]
  if (length(dup)) bad("Defined in more than one file: ", paste(sprintf("%s (%s)", dup, vapply(defs[dup], paste, "", collapse = ", ")), collapse = "; "), ".")

  say("\n3. DESCRIPTION")
  if ("Collate" %in% colnames(d)) {
    col <- strsplit(gsub("[\n'\"]", " ", d[1, "Collate"]), "\\s+")[[1]]; col <- col[nzchar(col)]
    left <- setdiff(setdiff(have, "_disable_autoload.R"), col)
    if (length(left)) bad("Collate lists only some files, so R never loads: ", paste(left, collapse = ", "),
                          ". Delete the Collate field (this package does not need one).")
    else good("Collate lists every file.")
  } else good("No Collate field: every file in R/ is loaded.")
  rn <- if ("RoxygenNote" %in% colnames(d)) d[1, "RoxygenNote"] else NA
  if (requireNamespace("roxygen2", quietly = TRUE) && !is.na(rn) && as.character(utils::packageVersion("roxygen2")) != rn) {
    say("  ! RoxygenNote is ", rn, ", your roxygen2 is ", as.character(utils::packageVersion("roxygen2")),
        ": devtools::check() then skips devtools::document(). Run devtools::document() yourself after updating R/.")
  }
  imp <- c("dplyr", "htmltools", "jsonlite", "shiny", "tibble", "tidyr")
  gone <- imp[!vapply(imp, requireNamespace, TRUE, quietly = TRUE)]
  if (length(gone)) bad("Not installed: ", paste(gone, collapse = ", "), ". Run source(\"requirements.R\").") else good("The imported packages are installed.")

  say("\n4. Your R session")
  ge <- ls(globalenv())
  stray <- intersect(ge, c(names(exports), names(defs)))
  if (length(stray)) {
    bad("Your global environment has copies of package functions (from source()-ing files, an old global.R, or a saved .RData): ",
        paste(utils::head(stray, 8), collapse = ", "), if (length(stray) > 8) " ..." else "", ".")
    say("    They mask the package. Restart R (Session > Restart R in RStudio; untick \"Restore .RData\" in Tools > Global Options),")
    say("    or run: rm(list = c(", paste0('"', stray, '"', collapse = ", "), "))")
  } else good("No stray copies of package functions in the global environment.")
  if (file.exists(".RData")) say("  ! There is a .RData file here: if RStudio restores it, old copies of functions come back. Delete it.")
  if (file.exists("global.R") && any(grepl("source\\(", readLines("global.R", warn = FALSE)))) {
    bad("global.R is from the app-folder days: it sources R/ by hand, so Shiny defines copies of the package's functions ",
        "(the \"ww_app masks WorldWrapped::ww_app()\" warning). Delete it, or copy this version's (empty) global.R over it.")
  }
  if (dir.exists("www")) say("  ! www/ is from the app-folder days (the front end now lives in inst/app/www): it can be deleted.")
  if (file.exists(file.path("data", "spotify_dataset.parquet")) && !file.exists(file.path("data-raw", "spotify_dataset.parquet"))) {
    say("  ! The chart file is in data/ (the old place). It is found there, but move it to data-raw/ and delete data/ (R CMD check",
        " expects data/ to hold R data sets only; the build now ignores it).")
  } else if (dir.exists("data")) say("  ! data/ is from the app-folder days (caches now live in tools::R_user_dir()): it can be deleted.")
  inst <- tryCatch(as.character(utils::packageVersion("WorldWrapped")), error = function(e) NA)
  if (!is.na(inst)) say("  i An installed WorldWrapped ", inst, " exists; devtools::test() and load_all() use this folder instead.")

  say("\n", if (ok) "All good. devtools::test() and devtools::check() should run." else "Fix the \u2717 items above, restart R, then run devtools::test().")
  invisible(ok)
})
