# Packages WorldWrapped needs (also declared in DESCRIPTION; this script is a convenience for a
# fresh machine). From the package root: Rscript requirements.R
#   Imports (always):     shiny, htmltools, jsonlite, dplyr, tidyr, tibble
#   Suggests (optional):  arrow (read the parquet chart file), curl + xml2 (fetch news feeds and APIs),
#                         testthat + withr (tests), taiga (the design system; a vendored copy of its
#                         delivery helpers is used when it is not installed)
# Development:            devtools (or pkgload + roxygen2 + rcmdcheck)
# The UI has no bslib, plotly or DT: it is the taiga Lumen front end in inst/app/www (dependency-free CSS and JS).
required_packages <- c("shiny", "htmltools", "jsonlite", "dplyr", "tidyr", "tibble",
                       "arrow", "curl", "xml2", "testthat", "withr", "pkgload")
new_packages <- required_packages[!(required_packages %in% rownames(utils::installed.packages()))]
if (length(new_packages) > 0) install.packages(new_packages, dependencies = TRUE)

# taiga ships in ./taiga (source package). Optional:
if (!requireNamespace("taiga", quietly = TRUE) && dir.exists("taiga")) {
  install.packages("taiga", repos = NULL, type = "source")
}
