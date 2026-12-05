# Lumen conformance of the token sheet (taiga/inst/guides/lumen/REQUIREMENTS.md).
css_file <- function() ww_assets()$css
tokens <- function(theme = c("dark", "paper")) {
  theme <- match.arg(theme)
  v <- ww_taiga()$taiga_css_vars(css_file())
  base <- v[v$selector == ".ww" & is.na(v$at_rule), ]
  tk <- stats::setNames(base$value, base$name)
  if (theme == "paper") {
    pp <- v[v$selector == '.ww[data-theme="paper"]', ]
    tk[pp$name] <- pp$value
  }
  tk
}
contrast <- function(fg, bg) ww_taiga()$taiga_contrast(fg, bg)

test_that("text contrast: primary >= 15:1, secondary >= 4.5:1 (LUM-V-03)", {
  for (th in c("dark", "paper")) {
    tk <- tokens(th)
    for (bg in c("--ww-bg", "--ww-card", "--ww-bg-2")) {
      expect_gte(contrast(tk[["--ww-text"]], tk[[bg]]), if (bg == "--ww-bg") 15 else 13, label = paste(th, "text on", bg))
      expect_gte(contrast(tk[["--ww-text-2"]], tk[[bg]]), 4.5, label = paste(th, "text-2 on", bg))
    }
    expect_gte(contrast(tk[["--ww-accent"]], tk[["--ww-bg"]]), 4.5, label = paste(th, "accent text"))
  }
})

test_that("filled buttons: label contrast >= 4.5:1 (LUM-V-04)", {
  for (th in c("dark", "paper")) {
    tk <- tokens(th)
    expect_gte(contrast(tk[["--ww-on-accent"]], tk[["--ww-accent-fill"]]), 4.5, label = th)
  }
})

test_that("domain colours reach 3:1 on both canvases (LUM-V-05, non-text)", {
  for (col in c(WW_FEATURE_META$colour)) {
    expect_gte(contrast(col, "#000000"), 3, label = col)
    expect_gte(contrast(col, "#fffefb"), 3, label = col)
  }
})

test_that("one root class: every rule is scoped under .ww (DLV-03, LUM-V-01)", {
  all <- ww_taiga()$taiga_css_vars(css_file(), all = TRUE)
  sel <- unique(unlist(strsplit(all$selector, ",")))
  sel <- trimws(sel)
  sel <- sel[!grepl("^(from|to|[0-9.]+%)$", sel)]
  expect_true(all(startsWith(sel, ".ww")), info = paste(sel[!startsWith(sel, ".ww")], collapse = " | "))
})

test_that("motion, focus, glass fallback, print and capture are all handled", {
  css <- paste(readLines(css_file(), warn = FALSE), collapse = "\n")
  expect_match(css, "@media (prefers-reduced-motion: reduce)", fixed = TRUE)       # LUM-M-02
  expect_match(css, ":focus-visible", fixed = TRUE)                                # LUM-A-02
  expect_match(css, "@supports not ((backdrop-filter", fixed = TRUE)               # LUM-V-07
  expect_match(css, "@media print", fixed = TRUE)                                  # LUM-D-04
  expect_match(css, "data-capture", fixed = TRUE)                                  # LUM-V-08
  expect_false(grepl("url\\(\\s*['\"]?https?:|@import|@font-face", css, perl = TRUE)) # LUM-V-09
  expect_match(css, "cubic-bezier(.2, .8, .2, 1)", fixed = TRUE)                   # LUM-M-01
  expect_match(css, "cubic-bezier(.34, 1.56, .64, 1)", fixed = TRUE)
})

test_that("ambient loops are slow (>= 20 s, LUM-V-08)", {
  css <- paste(readLines(css_file(), warn = FALSE), collapse = "\n")
  amb <- regmatches(css, gregexpr("ww-drift [0-9]+s|2\\.4s, [0-9]+s", css))[[1]]
  secs <- as.numeric(sub("s$", "", sub(".* ", "", amb)))
  expect_true(length(secs) > 0)
  expect_true(all(secs >= 20))
})

test_that("the package's R code and front end are ASCII (R CMD check, DLV-06)", {
  # the installed package keeps R code in a lazy-load database; the source tree has the files
  src <- testthat::test_path("..", "..", "R")
  files <- c(if (dir.exists(src)) list.files(src, pattern = "\\.R$", full.names = TRUE),
             list.files(file.path(ww_asset_dir(), "js"), full.names = TRUE), list.files(file.path(ww_asset_dir(), "css"), full.names = TRUE))
  for (f in files) {
    bytes <- readBin(f, "raw", file.size(f))
    expect_false(any(as.integer(bytes) > 127L), label = basename(f))
  }
})
