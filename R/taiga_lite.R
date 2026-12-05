# taiga-lite: the few taiga functions WorldWrapped uses, copied from the taiga package
# (./taiga/R, MIT licence, Copyright 2026 Taiga maintainers), so the app also works where taiga is
# not installed. When taiga is installed, ww_taiga() uses the package instead. Internal.

`%|||%` <- function(x, y) if (is.null(x)) y else x

tl_json_script <- function(x, id, auto_unbox = TRUE, ...) {
  json <- if (inherits(x, "json")) as.character(x) else as.character(jsonlite::toJSON(x, auto_unbox = auto_unbox, null = "null", na = "null", digits = NA, ...))
  json <- gsub("<", "\\u003c", json, fixed = TRUE)
  htmltools::HTML(sprintf('<script type="application/json" id="%s">%s</script>', htmltools::htmlEscape(id, attribute = TRUE), json))
}

tl_check_assets <- function(files) {
  if (!length(files)) return(invisible(data.frame(file = character(), ascii = logical(), markup_free = logical(), ok = logical(), stringsAsFactors = FALSE)))
  res <- lapply(files, function(f) {
    raw <- readBin(f, "raw", file.info(f)$size)
    txt <- rawToChar(raw[raw != as.raw(0)])
    data.frame(file = f, ascii = !any(as.integer(raw) > 127L),
               markup_free = !grepl("</?(script|style|body|html|head)\\b|<!DOCTYPE|<!--", txt, ignore.case = TRUE, perl = TRUE),
               stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, res)
  out$ok <- out$ascii & out$markup_free
  if (all(out$ok)) invisible(out) else out
}

tl_html_page <- function(fragment, title = "Taiga", lang = "en", head = NULL, body_class = NULL, reset = TRUE) {
  htmltools::HTML(paste0(
    "<!DOCTYPE html>\n<html lang=\"", lang, "\">\n<head>\n<meta charset=\"utf-8\">\n",
    "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n",
    "<meta name=\"color-scheme\" content=\"light dark\">\n<title>", htmltools::htmlEscape(title), "</title>\n",
    if (isTRUE(reset)) "<style>html, body { margin: 0; padding: 0; }</style>\n", paste(head, collapse = "\n"), "\n</head>\n<body", if (!is.null(body_class)) sprintf(' class="%s"', htmltools::htmlEscape(body_class, attribute = TRUE)),
    ">\n", fragment, "\n</body>\n</html>\n"))
}

tl_export_html <- function(fragment, file, title = "Taiga", ...) {
  dir.create(dirname(file), showWarnings = FALSE, recursive = TRUE)
  con <- file(file, open = "w", encoding = "UTF-8"); on.exit(close(con))
  writeLines(tl_html_page(fragment, title = title, ...), con, useBytes = TRUE)
  invisible(normalizePath(file, winslash = "/"))
}

tl_luminance <- function(col) {
  col <- trimws(as.character(col))
  short <- grepl("^#[0-9A-Fa-f]{3,4}$", col)
  col[short] <- vapply(col[short], function(h) paste0("#", paste(rep(strsplit(substring(h, 2), "")[[1]][1:3], each = 2), collapse = "")), "")
  fn <- grepl("^rgba?\\(", col)
  col[fn] <- vapply(col[fn], function(s) {
    n <- as.numeric(strsplit(gsub("^rgba?\\(|\\)$|\\s", "", s), ",", fixed = TRUE)[[1]])[1:3]
    grDevices::rgb(n[1], n[2], n[3], maxColorValue = 255)
  }, "")
  m <- grDevices::col2rgb(col) / 255
  lin <- ifelse(m <= 0.04045, m / 12.92, ((m + 0.055) / 1.055)^2.4)
  as.numeric(0.2126 * lin[1, ] + 0.7152 * lin[2, ] + 0.0722 * lin[3, ])
}

tl_contrast <- function(fg, bg) {
  a <- tl_luminance(fg); b <- tl_luminance(bg)
  (pmax(a, b) + 0.05) / (pmin(a, b) + 0.05)
}

tl_css_vars <- function(css, all = FALSE) {
  txt <- if (length(css) == 1 && !grepl("{", css, fixed = TRUE) && file.exists(css)) tl_read_text(css) else paste(css, collapse = "\n")
  txt <- gsub("(?s)/\\*.*?\\*/", "", txt, perl = TRUE)
  rows <- list()
  walk <- function(text, at_rule) {
    chars <- strsplit(text, "", fixed = TRUE)[[1]]
    depth <- 0L; start <- 1L; open_at <- 0L
    for (i in seq_along(chars)) {
      ch <- chars[i]
      if (ch == "{") {
        if (depth == 0L) open_at <- i
        depth <- depth + 1L
      } else if (ch == "}") {
        depth <- depth - 1L
        if (depth == 0L) {
          selector <- trimws(paste(chars[start:(open_at - 1L)], collapse = ""))
          body <- if (i - 1L > open_at) paste(chars[(open_at + 1L):(i - 1L)], collapse = "") else ""
          if (startsWith(selector, "@media") || startsWith(selector, "@supports") || startsWith(selector, "@layer")) {
            walk(body, selector)
          } else if (!startsWith(selector, "@")) {
            decl <- trimws(strsplit(body, ";", fixed = TRUE)[[1]])
            decl <- decl[grepl(":", decl, fixed = TRUE)]
            if (length(decl)) {
              nm <- trimws(sub(":.*$", "", decl)); val <- trimws(sub("^[^:]*:", "", decl))
              keep <- all | startsWith(nm, "--")
              if (any(keep)) rows[[length(rows) + 1L]] <<- data.frame(selector = gsub("\\s+", " ", selector), at_rule = at_rule %|||% NA_character_,
                                                                     name = nm[keep], value = gsub("\\s+", " ", val[keep]), stringsAsFactors = FALSE)
            }
          }
          start <- i + 1L
        }
      }
    }
  }
  walk(txt, NULL)
  if (!length(rows)) return(data.frame(selector = character(), at_rule = character(), name = character(), value = character(), stringsAsFactors = FALSE))
  out <- do.call(rbind, rows)
  rownames(out) <- NULL
  out
}

tl_read_text <- function(path) {
  paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
}
