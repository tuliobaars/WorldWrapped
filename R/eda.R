# Exploratory analysis: bring your own timestamped data, check it, and compare it with the charts.
#
# 1. ww_eda_validate(): every upload goes through an ordered list of checks. Security first (file type,
#    file signature, binary content, encoding, size, markup, code, spreadsheet formulas, encoded
#    payloads): any failure stops the upload. Then format (structure, time column, values) and
#    consistency (places, duplicates, coverage of the charts' period, future dates, missing values,
#    constant columns). Uploaded data is never evaluated: it is parsed as text and numbers only.
# 2. ww_eda_daily(): one value per country (or "ALL") and day, with the aggregation you pick.
# 3. Three analyses on the country-day panel of the Events lab:
#      ww_eda_lagcor()   over time: correlation at lags, tested against circular shifts of your series
#      ww_eda_highlow()  your top days vs the rest, for the eight chart measures (family-wise test)
#      ww_eda_markets()  across countries: one dot per country, Pearson and Spearman with t-tests
# The browser runs the same code (inst/app/www/js/eda-engine.js) from the same rules (ww_eda_rules(), shipped
# in the page), and the tests check both agree. Function definitions only.

WW_EDA_LIMITS <- list(bytes = 5e6, rows = 200000L, cols = 50L, line = 10000L, cell = 500L, payload = 200L,
                      min_rows = 2L, parse_share = 0.95, numeric_share = 0.9, missing_warn = 0.2, unknown_fail = 0.5,
                      json_bytes = 30e6, json_cols = 120L, json_depth = 32L)

WW_EDA_EXTENSIONS <- c("csv", "tsv", "txt", "json", "jsonl", "ndjson")

# JSON: the keys that may hold the records inside an object (Spotify's Web API uses "items"), keys
# that are refused (they mean something to JavaScript objects), and the shapes Spotify exports.
WW_EDA_JSON <- list(
  extensions = c("json", "jsonl", "ndjson"),
  containers = c("items", "data", "records", "results", "rows", "entries", "history", "streams", "tracks", "values"),
  reserved = c("__proto__", "constructor", "prototype")
)

# Fields that identify a person (Spotify's extended history carries IP addresses, user agents and the
# user name): left out of every check and analysis, never kept.
WW_EDA_PERSONAL <- "^(ip_?addr(ess)?(_decrypted)?|user_?name|user_?agent(_decrypted)?|e-?mail|password|phone(_number)?)$"
# Milliseconds of listening (Spotify): a minutes column is added next to them.
WW_EDA_MS_PLAYED <- "^(ms_?played)$"

# Leading bytes (hex, after an optional UTF-8 byte-order mark) of files that are programs, archives,
# documents or images, not text data.
WW_EDA_SIGNATURES <- data.frame(
  hex = c("4d5a", "7f454c46", "cafebabe", "feedface", "feedfacf", "cefaedfe", "cffaedfe", "504b0304", "504b0506",
          "25504446", "d0cf11e0", "2321", "7b5c727466", "1f8b", "425a68", "377abcaf", "52617221", "0061736d",
          "89504e47", "ffd8ff", "47494638", "fffe", "feff"),
  what = c("a Windows program", "a Linux program", "a Mac program or Java class", "a Mac program", "a Mac program",
           "a Mac program", "a Mac program", "a zip archive (also Office files and Java jars)", "a zip archive",
           "a PDF document", "an Office document (may carry macros)", "a script (#!)", "an RTF document",
           "a gzip archive", "a bzip2 archive", "a 7-zip archive", "a RAR archive", "a WebAssembly module",
           "a PNG image", "a JPEG image", "a GIF image", "UTF-16 text", "UTF-16 text"),
  stringsAsFactors = FALSE
)

# Patterns refused anywhere in the text (case-insensitive; written in the subset of regular expressions
# that R's PCRE and JavaScript read the same way).
WW_EDA_PATTERNS <- data.frame(
  id = c("markup", "markup", "markup", "code", "code", "code", "code", "code", "code", "code", "code"),
  what = c("HTML or XML markup", "a script address (javascript:, vbscript:)", "an embedded document (data:)",
           "a call to run code (system, eval, exec...)", "a call to load code (library, require, source, import)",
           "a Python import of system modules", "a shell or PowerShell command", "shell command substitution",
           "a destructive shell or download command", "an SQL injection", "a function definition"),
  pattern = c(
    "<\\s*[a-z!/?%]",
    "(javascript|vbscript|livescript)\\s*:",
    "data\\s*:\\s*(text|application|image)/",
    "\\b(system2?|shell|eval|exec|execfile|execsync|popen|spawn|shell_exec|passthru|proc_open)\\s*\\(",
    "\\b(library|require|source|import)\\(",
    "__import__|\\bimport\\s+(os|sys|subprocess|socket|shutil)\\b|\\bfrom\\s+(os|sys|subprocess)\\s+import\\b",
    "\\b(powershell|cmd\\.exe|invoke-expression)\\b|/bin/(ba|z|da)?sh\\b",
    "\\$\\([^)]*\\)|`[^`]+`",
    "\\brm\\s+-rf\\b|\\bchmod\\s+\\+x\\b|\\b(wget|curl)\\s+(-\\S+\\s+)*https?:",
    ";\\s*(drop|delete|truncate|alter)\\s+(table|database)\\b|\\bunion\\s+(all\\s+)?select\\b",
    "\\bfunction\\s*\\(|=>\\s*\\{|\\bdef\\s+\\w+\\s*\\("
  ),
  stringsAsFactors = FALSE
)

WW_EDA_MISSING <- c("", "na", "n/a", "null", "nan", "none", "-", ".")
WW_EDA_TIME_NAMES <- paste0("^(date|day|time|timestamp|datetime|date_time|data|fecha|datum|dia|ts|when|period|",
                            "endtime|end_time|starttime|start_time|played_at|added_at|created_at|published_at)$")
WW_EDA_PLACE_NAMES <- "^(market|country|code|iso|iso2|country_code|conn_country|place|region|location|pais|land)$"
WW_EDA_ALL <- c("ALL", "GLOBAL", "WORLD", "WORLDWIDE")
WW_EDA_NUMBER <- "^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)([eE][+-]?[0-9]+)?$"
WW_EDA_NUMBER_COMMA <- "^[+-]?[0-9]+,[0-9]+$"

# The date formats, in the order they are tried. Each matches a whole cell.
WW_EDA_DATES <- data.frame(
  id = c("iso", "iso_time", "ymd_slash", "dmy_or_mdy", "epoch_s", "epoch_ms"),
  pattern = c(
    "^([0-9]{4})-([0-9]{1,2})-([0-9]{1,2})$",
    "^([0-9]{4})-([0-9]{1,2})-([0-9]{1,2})[T ]([0-9]{1,2}):([0-9]{2})(:([0-9]{2})([.][0-9]+)?)?\\s*(Z|[+-][0-9]{2}:?[0-9]{2})?$",
    "^([0-9]{4})/([0-9]{1,2})/([0-9]{1,2})$",
    "^([0-9]{1,2})[/.]([0-9]{1,2})[/.]([0-9]{4})$",
    "^[0-9]{9,10}$",
    "^[0-9]{12,13}$"
  ),
  stringsAsFactors = FALSE
)

# Everything the browser needs to apply the same rules.
ww_eda_rules <- function() {
  list(limits = WW_EDA_LIMITS, extensions = WW_EDA_EXTENSIONS, signatures = WW_EDA_SIGNATURES,
       patterns = WW_EDA_PATTERNS, missing = WW_EDA_MISSING, time_names = WW_EDA_TIME_NAMES,
       place_names = WW_EDA_PLACE_NAMES, all = WW_EDA_ALL, number = WW_EDA_NUMBER, number_comma = WW_EDA_NUMBER_COMMA,
       dates = WW_EDA_DATES, json = WW_EDA_JSON, personal = WW_EDA_PERSONAL, ms_played = WW_EDA_MS_PLAYED)
}

# ---- calendar arithmetic (no locale, no time zone database: the same in R and in the browser) ------------

ww_days_from_civil <- function(y, m, d) {            # days since 1970-01-01 (H. Hinnant's algorithm)
  y <- y - (m <= 2)
  era <- ifelse(y >= 0, y, y - 399) %/% 400
  yoe <- y - era * 400
  doy <- (153 * (m + ifelse(m > 2, -3, 9)) + 2) %/% 5 + d - 1
  doe <- yoe * 365 + yoe %/% 4 - yoe %/% 100 + doy
  era * 146097 + doe - 719468
}
ww_iso_day <- function(days) format(as.Date(days, origin = "1970-01-01"))
ww_days_in_month <- function(y, m) {
  ifelse(m == 2, ifelse((y %% 4 == 0 & y %% 100 != 0) | y %% 400 == 0, 29, 28), ifelse(m %in% c(4, 6, 9, 11), 30, 31))
}

# ---- the validator ----------------------------------------------------------------------------------------

ww_eda_trim <- function(x) gsub("^[ \t\r\n]+|[ \t\r\n]+$", "", x)

# Rounding half up, as the browser's Math.round() (R's round() and sprintf() round half to even), so
# both write the same numbers in the checks' wording.
ww_half_up <- function(x, digits = 0) floor(x * 10^digits + 0.5) / 10^digits
ww_fmt_half <- function(x, digits = 0) sprintf(paste0("%.", digits, "f"), ww_half_up(x, digits))

# Split lines into fields. Fields may be quoted ("a, b"; "" is a quote); a quote anywhere else, or a
# quoted field that does not close, makes the line malformed. Returns the cells of all lines in one
# vector, the number of cells per line, and the malformed lines.
ww_eda_split <- function(lines, delim) {
  n <- length(lines)
  plain <- !grepl("\"", lines, fixed = TRUE)
  fl <- vector("list", n)
  if (any(plain)) fl[plain] <- strsplit(paste0(lines[plain], delim, "x"), delim, fixed = TRUE)   # "x": keeps a trailing empty cell
  bad <- integer()
  for (i in which(!plain)) {
    chars <- strsplit(lines[i], "", fixed = TRUE)[[1]]
    fields <- character(); cur <- ""; j <- 1L; nch <- length(chars); broken <- FALSE
    start <- TRUE
    while (j <= nch) {
      ch <- chars[j]
      if (start && ch == " " && delim != " ") { j <- j + 1L; next }          # spaces before a field
      if (start && ch == "\"") {
        j <- j + 1L; closed <- FALSE
        while (j <= nch) {
          if (chars[j] == "\"") {
            if (j < nch && chars[j + 1L] == "\"") { cur <- paste0(cur, "\""); j <- j + 2L; next }
            closed <- TRUE; j <- j + 1L; break
          }
          cur <- paste0(cur, chars[j]); j <- j + 1L
        }
        while (closed && j <= nch && chars[j] == " ") j <- j + 1L                # spaces after a quoted field
        if (!closed || (j <= nch && chars[j] != delim)) { broken <- TRUE; break }
        start <- FALSE
        next
      }
      if (ch == delim) { fields <- c(fields, cur); cur <- ""; start <- TRUE; j <- j + 1L; next }
      if (ch == "\"") { broken <- TRUE; break }
      cur <- paste0(cur, ch); start <- FALSE; j <- j + 1L
    }
    if (broken) { bad <- c(bad, i); fl[[i]] <- "x" } else fl[[i]] <- c(fields, cur, "x")
  }
  lens <- lengths(fl)
  cells <- unlist(fl, use.names = FALSE)
  list(cells = cells[-cumsum(lens)], lens = lens - 1L, bad = bad)
}

# Parse time cells. Returns list(day = days since 1970 (NA when unreadable), format = format id per
# cell, sub_daily, order ("dmy"/"mdy"/NA), conflict = both orders seen).
ww_eda_parse_times <- function(x, dayfirst = NA) {
  u <- unique(x)                                   # charts repeat days: parse each distinct value once
  p <- ww_eda_parse_times_u(u, dayfirst)
  i <- match(x, u)
  p$day <- p$day[i]; p$format <- p$format[i]
  p
}

ww_eda_parse_times_u <- function(x, dayfirst = NA) {
  n <- length(x)
  day <- rep(NA_real_, n); fmt <- rep(NA_character_, n); sub <- FALSE
  order <- NA_character_; conflict <- FALSE; ambiguous <- FALSE
  num <- function(v) suppressWarnings(as.numeric(v))
  for (k in seq_len(nrow(WW_EDA_DATES))) {
    id <- WW_EDA_DATES$id[k]
    hit <- is.na(fmt) & grepl(WW_EDA_DATES$pattern[k], x, perl = TRUE)
    if (!any(hit)) next
    fmt[hit] <- id
    v <- x[hit]
    if (id %in% c("epoch_s", "epoch_ms")) {
      secs <- num(v) / (if (id == "epoch_ms") 1000 else 1)
      day[hit] <- floor(secs / 86400)
      sub <- TRUE
      next
    }
    m <- regexpr(WW_EDA_DATES$pattern[k], v, perl = TRUE)
    cs <- attr(m, "capture.start"); cl <- attr(m, "capture.length")
    grp <- function(i) ifelse(cl[, i] > 0, substring(v, cs[, i], cs[, i] + cl[, i] - 1L), "")
    part <- function(i) num(grp(i))
    mins <- 0
    if (id == "dmy_or_mdy") {
      # the column decides the order: a first part above 12 means day first, a second part above 12 month first
      a <- part(1); b <- part(2); y <- part(3)
      dmy <- any(a > 12); mdy <- any(b > 12)
      conflict <- dmy && mdy
      ambiguous <- !dmy && !mdy
      order <- if (dmy && !mdy) "dmy" else if (mdy && !dmy) "mdy" else if (isFALSE(dayfirst)) "mdy" else "dmy"
      if (order == "dmy") { d <- a; mo <- b } else { d <- b; mo <- a }
    } else {
      y <- part(1); mo <- part(2); d <- part(3)
    }
    if (id == "iso_time") {
      sub <- TRUE
      hh <- part(4); mi <- part(5); ss <- part(7); ss[is.na(ss)] <- 0
      zone <- grp(9)
      zz <- gsub(":", "", zone, fixed = TRUE)
      off <- ifelse(zone %in% c("", "Z"), 0, ifelse(substr(zz, 1, 1) == "-", -1, 1) * (num(substr(zz, 2, 3)) * 60 + num(substr(zz, 4, 5))))
      mins <- ifelse(hh < 24 & mi < 60 & ss < 61, hh * 60 + mi - off, NA)
    }
    ok <- mo >= 1 & mo <= 12 & d >= 1 & d <= ww_days_in_month(y, mo) & !is.na(mins)
    day[hit] <- ifelse(ok, ww_days_from_civil(y, mo, d) + floor(mins / 1440), NA)
  }
  list(day = day, format = fmt, sub_daily = sub, order = order, conflict = conflict, ambiguous = ambiguous)
}

ww_eda_numbers <- function(x, comma = FALSE) {
  v <- rep(NA_real_, length(x))
  ok <- grepl(WW_EDA_NUMBER, x, perl = TRUE)
  v[ok] <- as.numeric(x[ok])
  if (comma) {
    okc <- !ok & grepl(WW_EDA_NUMBER_COMMA, x, perl = TRUE)
    v[okc] <- as.numeric(sub(",", ".", x[okc], fixed = TRUE))
  }
  v
}

ww_eda_places <- function(x, markets = WW_MARKETS) {
  u <- toupper(ww_eda_trim(x))
  out <- ifelse(u %in% toupper(markets$code), u, NA_character_)
  out[u %in% WW_EDA_ALL] <- "ALL"
  by_name <- markets$code[match(u, toupper(markets$name))]
  out[is.na(out)] <- by_name[is.na(out)]
  out
}

# ---- JSON uploads -------------------------------------------------------------------------------------
# A JSON file becomes the same table of text cells a CSV file gives, so every later check and analysis
# is shared (and the browser, inst/app/www/js/eda-engine.js, does exactly the same):
#   shapes     an array of records (objects); an object holding one under a known key (items, data,
#              records...) or under its only array of objects; or columns (an object of equal-length
#              arrays). .jsonl / .ndjson files hold one record per line.
#   flattening nested objects become "parent.child" columns; lists inside records are left out;
#              numbers become text the number reader gives back exactly; true/false become 1/0; null is
#              empty; tabs and line breaks inside text become spaces.
#   columns    in order of first appearance, level by level (a key's own column, then its children);
#              integer-like keys first within an object, as JavaScript orders them.
#   refused    invalid JSON (comments, trailing commas, NaN...), nesting deeper than the limit,
#              escaped control characters or broken surrogates, reserved keys (__proto__...), empty keys.

ww_json_num <- function(x) {
  s <- rep("", length(x))
  fin <- is.finite(x)
  int <- fin & x == trunc(x) & abs(x) < 1e15
  s[int] <- sprintf("%.0f", x[int])
  s[int & x == 0] <- "0"
  other <- which(fin & !int)
  for (d in 15:17) {                       # the shortest form that reads back as the same number
    if (!length(other)) break
    f <- formatC(x[other], digits = d, format = "g")
    ok <- as.numeric(f) == x[other] | d == 17
    s[other[ok]] <- f[ok]
    other <- other[!ok]
  }
  trimws(s)
}

ww_json_str <- function(vals) {
  out <- character(length(vals))
  ty <- vapply(vals, typeof, "")
  ch <- ty == "character"
  if (any(ch)) out[ch] <- gsub("[\t\r\n]", " ", unlist(vals[ch], use.names = FALSE))
  lg <- ty == "logical"
  if (any(lg)) out[lg] <- ifelse(unlist(vals[lg], use.names = FALSE), "1", "0")
  nu <- ty %in% c("integer", "double")
  if (any(nu)) out[nu] <- ww_json_num(as.numeric(unlist(vals[nu], use.names = FALSE)))
  out
}

ww_json_is_obj <- function(v) is.list(v) && !is.null(names(v))

# Keys in JavaScript's order: integer-like keys ascending, then the others as written.
ww_json_keys <- function(nm) {
  idx <- grepl("^(0|[1-9][0-9]{0,9})$", nm)
  if (!any(idx)) return(nm)
  num <- as.numeric(nm[idx]); ok <- num < 4294967295
  ii <- which(idx)[ok]
  c(nm[ii][order(as.numeric(nm[ii]))], nm[-ii])
}

# Duplicated keys: the last value wins, at the first key's place (as JSON.parse does).
ww_json_dedupe <- function(o) {
  nm <- names(o)
  if (!anyDuplicated(nm)) return(o)
  u <- unique(nm)
  stats::setNames(lapply(u, function(k) o[[max(which(nm == k))]]), u)
}

# vals: one value per record (NULL when absent); present: whether the key was there (null vs absent).
ww_json_flatten <- function(vals, prefix = "", env) {
  is_obj <- vapply(vals, ww_json_is_obj, TRUE)
  if (!any(is_obj)) return(invisible())
  objs <- lapply(vals[is_obj], ww_json_dedupe)
  all_keys <- unique(unlist(lapply(objs, names), use.names = FALSE))
  keys <- if (any(grepl("^[0-9]", all_keys))) unique(unlist(lapply(objs, function(o) ww_json_keys(names(o))), use.names = FALSE)) else all_keys
  n <- length(vals)
  for (k in keys) {
    if (!nzchar(k)) stop("ww-json: Every field needs a name (the JSON has an empty key).")
    if (k %in% WW_EDA_JSON$reserved) stop(sprintf("ww-json: Refused: the JSON uses the reserved key \"%s\".", k))
    sub <- vector("list", n)
    got <- lapply(objs, .subset2, k)
    sub[is_obj] <- got
    nul <- vapply(sub, is.null, TRUE)
    has_null <- FALSE
    if (any(nul[is_obj])) {
      present <- vapply(objs, function(o) k %in% names(o), TRUE)
      has_null <- any(present & vapply(got, is.null, TRUE))
    }
    ty <- vapply(sub, typeof, "")
    cls <- ifelse(ty == "NULL", 0L, ifelse(ty == "list", 4L, 2L))
    if (any(cls == 4L)) cls[cls == 4L] <- ifelse(vapply(sub[cls == 4L], function(v) is.null(names(v)), TRUE), 4L, 3L)
    name <- paste0(prefix, k)
    if (any(cls == 2L) || (has_null && !any(cls >= 3L))) {
      col <- rep("", n)
      if (any(cls == 2L)) col[cls == 2L] <- ww_json_str(sub[cls == 2L])
      env$header <- c(env$header, name)
      env$cols[[length(env$cols) + 1L]] <- col
      env$strings <- c(env$strings, k, col[cls == 2L])
    } else env$strings <- c(env$strings, k)
    if (any(cls == 3L)) { sub[cls != 3L] <- list(NULL); ww_json_flatten(sub, paste0(name, "."), env) }
    if (any(cls == 4L)) env$lists <- c(env$lists, name)
  }
  invisible()
}

# Spotify's formats, recognised from the columns (a friendlier label; the checks are the same).
ww_json_label <- function(header, container) {
  has <- function(...) all(c(...) %in% header)
  if (has("ts", "ms_played")) return("Spotify extended streaming history")
  if (has("endTime", "msPlayed")) return("Spotify streaming history (account data)")
  tr <- any(startsWith(header, "track."))
  if (identical(container, "items") && "played_at" %in% header && tr) return("Spotify Web API: recently played")
  if ("added_at" %in% header && tr) return("Spotify Web API: saved or playlist tracks")
  ""
}

# text: the decoded file; ext: json, jsonl or ndjson. Returns list(ok = TRUE, header, M, n, container,
# lists, label, strings) or list(ok = FALSE, error).
ww_eda_json_table <- function(text, ext, L = WW_EDA_LIMITS) {
  fail <- function(msg) list(ok = FALSE, error = msg)
  invalid <- "The file is not valid JSON."
  if (ext %in% c("jsonl", "ndjson")) {
    lines <- strsplit(gsub("\r", "\n", gsub("\r\n", "\n", text, fixed = TRUE), fixed = TRUE), "\n", fixed = TRUE)[[1]]
    lines <- lines[nzchar(ww_eda_trim(lines))]
    text <- paste0("[", paste(lines, collapse = ","), "]")
  }
  if (grepl("\\\\u00(0[0-8bBcCeEfF]|1[0-9a-fA-F])|\\\\u007[fF]", text, perl = TRUE)) {
    return(fail("Refused: the JSON escapes control characters (like \\u0000), which text data never needs."))
  }
  if (grepl("\\\\u[dD][89a-fA-F]", text, perl = TRUE)) {
    t2 <- gsub("\\\\u[dD][89abAB][0-9a-fA-F]{2}\\\\u[dD][c-fC-F][0-9a-fA-F]{2}", "", text, perl = TRUE)
    if (grepl("\\\\u[dD][89a-fA-F][0-9a-fA-F]{2}", t2, perl = TRUE)) return(fail(invalid))
  }
  bare <- gsub("\"[^\"\\\\]*(?:\\\\.[^\"\\\\]*)*\"", "\"\"", text, perl = TRUE)
  if (grepl("[^ \t\r\n\\[\\]{}:,0-9eE+.\\-truefalsn\"]", bare, perl = TRUE)) return(fail(invalid))
  first <- substr(ww_eda_trim(bare), 1, 1)
  if (!first %in% c("[", "{")) return(fail(if (nzchar(first)) "The JSON must hold records: an array of objects, an object holding one, or columns." else "The file is empty."))
  v <- utf8ToInt(bare)
  v <- v[v == 91L | v == 93L | v == 123L | v == 125L]
  if (length(v) && max(cumsum(ifelse(v == 91L | v == 123L, 1L, -1L))) > L$json_depth) {
    return(fail(sprintf("Refused: the JSON nests deeper than %d levels.", L$json_depth)))
  }
  x <- tryCatch(jsonlite::parse_json(text, simplifyVector = FALSE), error = function(e) e)
  if (inherits(x, "error")) return(fail(invalid))
  shape <- "array"; container <- NULL; recs <- NULL; columnar <- NULL
  if (ww_json_is_obj(x)) {
    x <- ww_json_dedupe(x)
    nm <- ww_json_keys(names(x))
    x <- x[nm]
    bad_key <- intersect(nm, WW_EDA_JSON$reserved)
    if (length(bad_key)) return(fail(sprintf("Refused: the JSON uses the reserved key \"%s\".", bad_key[1])))
    scalar_list <- function(v) is.list(v) && is.null(names(v)) && all(vapply(v, function(e) is.null(e) || !is.list(e), TRUE))
    lens <- vapply(x, function(v) if (is.list(v) && is.null(names(v))) length(v) else -1L, 0L)
    if (length(x) && all(lens >= 2L) && length(unique(lens)) == 1L && all(vapply(x, scalar_list, TRUE))) {
      shape <- "columns"; columnar <- x
    } else {
      rec_list <- function(v) is.list(v) && is.null(names(v)) && length(v) > 0 && all(vapply(v, ww_json_is_obj, TRUE))
      cand <- intersect(WW_EDA_JSON$containers, nm)
      cand <- cand[vapply(x[cand], rec_list, TRUE)]
      if (!length(cand)) {
        arr <- nm[vapply(x, rec_list, TRUE)]
        if (length(arr) == 1L) cand <- arr
      }
      if (!length(cand)) return(fail("The JSON must hold records: an array of objects, an object holding one (like \"items\"), or columns of equal length."))
      container <- cand[1]; recs <- x[[container]]; shape <- "object"
    }
  } else {
    recs <- x
    if (length(recs) && !all(vapply(recs, ww_json_is_obj, TRUE))) {
      return(fail("The JSON array must hold records (objects with named fields), not bare values or lists."))
    }
  }
  env <- new.env()
  env$header <- character(); env$cols <- list(); env$strings <- character(); env$lists <- character()
  if (shape == "columns") {
    n <- length(columnar[[1]])
    for (k in names(columnar)) {
      if (!nzchar(k)) return(fail("Every field needs a name (the JSON has an empty key)."))
      vals <- columnar[[k]]
      isn <- vapply(vals, is.null, TRUE)
      col <- rep("", n)
      if (any(!isn)) col[!isn] <- ww_json_str(vals[!isn])
      env$header <- c(env$header, k); env$cols[[length(env$cols) + 1L]] <- col
      env$strings <- c(env$strings, k, col[!isn])
    }
  } else {
    n <- length(recs)
    if (n > L$rows) return(fail(sprintf("Too large: %d records (limit %d).", n, L$rows)))
    r <- tryCatch({ ww_json_flatten(recs, "", env); NULL }, error = function(e) conditionMessage(e))
    if (!is.null(r)) return(fail(if (startsWith(r, "ww-json: ")) substring(r, 10) else invalid))
  }
  M <- if (length(env$cols)) matrix(unlist(env$cols, use.names = FALSE), nrow = n) else matrix(character(), nrow = n, ncol = 0)
  list(ok = TRUE, header = env$header, M = M, n = n, shape = shape, container = container, lists = unique(env$lists),
       label = ww_json_label(env$header, container), strings = env$strings)
}

#' Check a data file before it is analysed
#'
#' The checks of the Explore chapter, in order. Security first (file type, size, file signature,
#' binary content, encoding, JSON syntax, markup, code, encoded payloads, spreadsheet formulas): any
#' failure stops the check. Then format (structure, personal data, the time column, the numbers) and
#' consistency (places, repeated days, overlap with the charts, future dates, missing values,
#' variation). The file is parsed as text and numbers only; nothing in it is ever evaluated. CSV, TSV
#' and TXT files are read as delimited text; JSON files (an array of records, an object holding one,
#' or columns; also JSON Lines) are flattened into the same table, so Spotify's streaming histories
#' (account data and extended) and Web API responses can be compared with the charts. The browser runs
#' the same checks (`inst/app/www/js/eda-engine.js`) and gives the same answers.
#'
#' @param raw The file's bytes (a raw vector) or its text.
#' @param name The file name (its extension decides how it is read).
#' @param first,last The charts' first and last day (for the overlap check).
#' @param today Today's date (for the future-dates check).
#' @param dayfirst How to read dates like 03/04/2024 when the file does not tell: `NA` or `TRUE` for
#'   day first, `FALSE` for month first.
#' @param markets The chart markets (a data frame with `code` and `name`).
#' @return A list: `ok`, `checks` (one list per check: `id`, `level` ("pass", "warn" or "fail"),
#'   `group`, `label`, `detail`) and, when `ok`, `columns`, `data` (day, place and numeric values per
#'   row) and `summary`.
#' @examples
#' csv <- "date,temperature\n2024-07-01,24.5\n2024-07-02,26.1\n"
#' res <- ww_eda_validate(csv, "weather.csv")
#' res$ok
#' vapply(res$checks, `[[`, "", "level")
#'
#' json <- '[{"endTime":"2024-07-01 21:04","artistName":"A","trackName":"B","msPlayed":180000},
#'           {"endTime":"2024-07-02 08:30","artistName":"C","trackName":"D","msPlayed":95000}]'
#' ww_eda_validate(json, "StreamingHistory_music_0.json")$summary$format
#' @export
ww_eda_validate <- function(raw, name = "data.csv", first = as.Date("2023-10-18"), last = as.Date("2025-06-11"),
                            today = Sys.Date(), dayfirst = NA, markets = WW_MARKETS) {
  L <- WW_EDA_LIMITS
  checks <- list()
  add <- function(id, level, group, label, detail = "") {
    checks[[length(checks) + 1L]] <<- list(id = id, level = level, group = group, label = label, detail = detail)
  }
  done <- function(ok = FALSE, ...) c(list(ok = ok, checks = checks), list(...))
  if (is.character(raw)) raw <- charToRaw(enc2utf8(paste(raw, collapse = "\n")))

  # ---- security
  ext <- if (grepl(".", basename(name), fixed = TRUE)) tolower(sub("^.*\\.", "", basename(name))) else ""
  if (!grepl(".", basename(name), fixed = TRUE) || !ext %in% WW_EDA_EXTENSIONS) {
    add("file-type", "fail", "security", "File type", sprintf("Only .csv, .tsv, .txt and .json files are accepted (this one is .%s).", ext))
    return(done())
  }
  is_json <- ext %in% WW_EDA_JSON$extensions
  add("file-type", "pass", "security", "File type", sprintf(if (is_json) ".%s data file" else ".%s text file", ext))
  max_bytes <- if (is_json) L$json_bytes else L$bytes
  if (length(raw) > max_bytes) {
    add("size", "fail", "security", "Size", sprintf("The file is %s MB; the limit is %s MB.", ww_fmt_half(length(raw) / 1e6, 1), ww_fmt_half(max_bytes / 1e6)))
    return(done())
  }
  body <- raw
  if (length(body) >= 3 && identical(as.integer(body[1:3]), c(239L, 187L, 191L))) body <- body[-(1:3)]   # UTF-8 BOM
  head_hex <- paste(as.character(body[seq_len(min(8, length(body)))]), collapse = "")
  sig <- WW_EDA_SIGNATURES[startsWith(head_hex, WW_EDA_SIGNATURES$hex), ]
  if (nrow(sig)) {
    add("signature", "fail", "security", "File signature", paste0("This is ", sig$what[1], ", not a text data file."))
    return(done())
  }
  add("signature", "pass", "security", "File signature", "Plain text")
  counts <- tabulate(as.integer(body) + 1L, nbins = 256L)          # one pass over the bytes
  if (any(counts[c(0:8, 11L, 12L, 14:31, 127L) + 1L] > 0L)) {
    add("binary", "fail", "security", "Binary content", "The file contains control characters: it is not plain text.")
    return(done())
  }
  add("binary", "pass", "security", "Binary content", "None")
  text <- rawToChar(body)
  if (!validUTF8(text)) {
    add("encoding", "fail", "security", "Encoding", "The file is not valid UTF-8. Save it as UTF-8 (CSV UTF-8) and try again.")
    return(done())
  }
  Encoding(text) <- "UTF-8"
  add("encoding", "pass", "security", "Encoding", "UTF-8")
  code_checks <- function(txt) {
    for (k in seq_len(nrow(WW_EDA_PATTERNS))) {
      if (grepl(paste0("(?i)", WW_EDA_PATTERNS$pattern[k]), txt, perl = TRUE)) {
        add(WW_EDA_PATTERNS$id[k], "fail", "security", if (WW_EDA_PATTERNS$id[k] == "markup") "Markup" else "Code",
            paste0("Refused: the file contains ", WW_EDA_PATTERNS$what[k], ". Data files cannot carry code."))
        return(FALSE)
      }
    }
    add("markup", "pass", "security", "Markup", "None")
    add("code", "pass", "security", "Code", "None")
    TRUE
  }
  payload_check <- function(cells) {
    if (any(grepl(sprintf("^[A-Za-z0-9+/=_-]{%d,}$", L$payload), cells, perl = TRUE))) {
      add("payload", "fail", "security", "Encoded content", "Refused: a cell holds a long encoded blob, which is how files hide code.")
      return(FALSE)
    }
    add("payload", "pass", "security", "Encoded content", "None")
    TRUE
  }

  if (is_json) {
    # ---- JSON: parsed into the same table of text cells (ww_eda_json_table())
    jt <- ww_eda_json_table(text, ext, L)
    if (!jt$ok) {
      add("json", "fail", "security", "JSON", jt$error)
      return(done())
    }
    add("json", "pass", "security", "JSON",
        paste0("Valid JSON: ", jt$n, " record", if (jt$n == 1) "" else "s",
               switch(jt$shape, columns = " (as columns)", object = sprintf(" in \"%s\"", jt$container), ""),
               if (nzchar(jt$label)) paste0(" \u00b7 ", jt$label) else ""))
    # the patterns run on the decoded keys and text, so escapes (\u003c...) cannot hide markup
    if (!code_checks(paste(jt$strings, collapse = "\n"))) return(done())
    header <- jt$header; nc <- length(header)
    M <- jt$M
    cells <- c(header, as.vector(M))
    if (any(nchar(cells) > L$cell)) { add("size", "fail", "security", "Size", sprintf("A cell is longer than %d characters.", L$cell)); return(done()) }
    add("size", "pass", "security", "Size", sprintf("%d records, %s kB", jt$n, ww_fmt_half(length(raw) / 1000)))
    if (!payload_check(cells)) return(done())
    add("formula", "pass", "security", "Spreadsheet formulas", "Not applicable: JSON is not opened by spreadsheets, and only numbers are kept")
    if (nc > L$json_cols) { add("structure", "fail", "format", "Structure", sprintf("%d fields; the limit is %d.", nc, L$json_cols)); return(done()) }
    if (!nc || anyDuplicated(tolower(header))) {
      add("structure", "fail", "format", "Structure", if (!nc) "The records have no fields." else "Field names must be unique (ignoring case).")
      return(done())
    }
    if (jt$n < L$min_rows) { add("structure", "fail", "format", "Structure", "The file needs at least two records."); return(done()) }
    add("structure", "pass", "format", "Structure",
        paste0(sprintf("%d records, %d field%s", jt$n, nc, if (nc == 1) "" else "s"),
               if (length(jt$lists)) sprintf("; lists left out: %s", paste(utils::head(jt$lists, 4), collapse = ", ")) else ""))
    delim <- ","
  } else {
    # line breaks: \r\n, \n or \r (normalised with fixed patterns: a regex split is very slow on large text)
    lines <- strsplit(gsub("\r", "\n", gsub("\r\n", "\n", text, fixed = TRUE), fixed = TRUE), "\n", fixed = TRUE)[[1]]
    while (length(lines) && !nzchar(ww_eda_trim(lines[length(lines)]))) lines <- lines[-length(lines)]
    too <- c(if (length(lines) - 1L > L$rows) sprintf("%d rows (limit %d)", length(lines) - 1L, L$rows),
             if (any(nchar(lines) > L$line)) sprintf("a line longer than %d characters", L$line))
    if (length(too)) { add("size", "fail", "security", "Size", paste0("Too large: ", paste(too, collapse = ", "), ".")); return(done()) }
    if (!code_checks(text)) return(done())

    # ---- structure (and the cell-level security checks)
    if (!length(lines)) { add("structure", "fail", "format", "Structure", "The file is empty."); return(done()) }
    hdr <- lines[1]
    strip_q <- gsub("\"([^\"]|\"\")*\"", "", hdr)
    counts <- c(`,` = lengths(regmatches(strip_q, gregexpr(",", strip_q, fixed = TRUE))),
                `;` = lengths(regmatches(strip_q, gregexpr(";", strip_q, fixed = TRUE))),
                `\t` = lengths(regmatches(strip_q, gregexpr("\t", strip_q, fixed = TRUE))))
    delim <- names(counts)[which.max(counts)]
    sp <- ww_eda_split(lines, delim)
    bad_q <- sp$bad
    if (length(bad_q)) {
      add("structure", "fail", "format", "Structure", sprintf("Unbalanced quotes on line%s %s.", if (length(bad_q) > 1) "s" else "",
                                                               paste(utils::head(bad_q, 3), collapse = ", ")))
      return(done())
    }
    lens <- sp$lens
    cells <- ww_eda_trim(sp$cells)                                        # one vectorised pass
    if (any(nchar(cells) > L$cell)) { add("size", "fail", "security", "Size", sprintf("A cell is longer than %d characters.", L$cell)); return(done()) }
    add("size", "pass", "security", "Size", sprintf("%d lines, %s kB", length(lines), ww_fmt_half(length(raw) / 1000)))
    if (!payload_check(cells)) return(done())
    pm <- which(startsWith(cells, "+") | startsWith(cells, "-"))                 # only these need the number test
    formula <- sum(startsWith(cells, "=") | startsWith(cells, "@")) +
      sum(!grepl(WW_EDA_NUMBER, cells[pm], perl = TRUE) & !grepl(WW_EDA_NUMBER_COMMA, cells[pm], perl = TRUE) & !tolower(cells[pm]) %in% WW_EDA_MISSING)
    if (formula) {
      add("formula", "fail", "security", "Spreadsheet formulas", sprintf("Refused: %d cell%s start%s like a spreadsheet formula (=, +, -, @), which spreadsheets would run.",
                                                                        formula, if (formula > 1) "s" else "", if (formula > 1) "" else "s"))
      return(done())
    }
    add("formula", "pass", "security", "Spreadsheet formulas", "None")

    header <- cells[seq_len(lens[1])]
    nc <- length(header)
    if (nc > L$cols) { add("structure", "fail", "format", "Structure", sprintf("%d columns; the limit is %d.", nc, L$cols)); return(done()) }
    if (any(!nzchar(header)) || anyDuplicated(tolower(header))) {
      add("structure", "fail", "format", "Structure", "Every column needs a name, and names must be unique.")
      return(done())
    }
    if (length(lens) - 1L < L$min_rows) { add("structure", "fail", "format", "Structure", "The file needs a header and at least two rows of data."); return(done()) }
    ragged <- which(lens[-1] != nc)
    if (length(ragged)) {
      add("structure", "fail", "format", "Structure", sprintf("%d row%s do%s not have %d cells (line%s %s).", length(ragged), if (length(ragged) > 1) "s" else "",
                                                               if (length(ragged) > 1) "" else "es", nc, if (length(ragged) > 1) "s" else "",
                                                               paste(utils::head(ragged + 1L, 3), collapse = ", ")))
      return(done())
    }
    M <- matrix(cells[-seq_len(nc)], ncol = nc, byrow = TRUE)
    add("structure", "pass", "format", "Structure", sprintf("%d rows, %d columns, separated by %s", nrow(M), nc,
                                                             c(`,` = "commas", `;` = "semicolons", `\t` = "tabs")[[delim]]))
  }

  # ---- personal data: left out before anything reads it
  personal <- grepl(paste0("(?i)", WW_EDA_PERSONAL), sub("^.*[.]", "", header), perl = TRUE)
  if (any(personal)) {
    add("personal", "warn", "format", "Personal data", sprintf("Left out, never analysed or kept: %s", paste(header[personal], collapse = ", ")))
    header <- header[!personal]; M <- M[, !personal, drop = FALSE]; nc <- length(header)
    if (!nc) { add("time", "fail", "format", "Time column", "No column of dates or times was found."); return(done()) }
  } else add("personal", "pass", "format", "Personal data", "None found")
  is_missing <- tolower(M) %in% WW_EDA_MISSING
  dim(is_missing) <- dim(M)

  # ---- the time column
  by_name <- which(grepl(paste0("(?i)", WW_EDA_TIME_NAMES), header, perl = TRUE))
  parse_col <- function(j) { v <- M[, j]; keep <- !is_missing[, j]; list(p = ww_eda_parse_times(v[keep], dayfirst), keep = keep) }
  tcol <- NA_integer_; tp <- NULL
  cand <- if (length(by_name)) by_name[1] else seq_len(nc)
  for (j in cand) {
    r <- parse_col(j)
    share <- if (sum(r$keep)) mean(!is.na(r$p$day)) else 0
    if (share >= L$parse_share && sum(r$keep) >= 2) { tcol <- j; tp <- r; break }
    if (length(by_name)) {
      add("time", "fail", "format", "Time column", sprintf("Column \"%s\" has %d%% unreadable dates. Use dates like 2024-05-17 or 2024-05-17T14:30Z.",
                                                           header[j], ww_half_up(100 * (1 - share))))
      return(done())
    }
  }
  if (is.na(tcol)) { add("time", "fail", "format", "Time column", "No column of dates or times was found."); return(done()) }
  fm <- unique(tp$p$format[!is.na(tp$p$format)])
  if (length(setdiff(fm, c("iso", "iso_time"))) && length(fm) > 1) {
    add("time", "fail", "format", "Time column", sprintf("Column \"%s\" mixes date formats; use one.", header[tcol]))
    return(done())
  }
  if (tp$p$conflict) { add("time", "fail", "format", "Time column", "Some dates read day first and others month first."); return(done()) }
  day <- rep(NA_real_, nrow(M)); day[tp$keep] <- tp$p$day
  n_bad_t <- sum(is.na(day))
  tdetail <- sprintf("\"%s\"%s%s%s", header[tcol],
                     if (tp$p$sub_daily) ", with times (combined per UTC day)" else ", daily dates",
                     if (identical(fm, "dmy_or_mdy")) if (identical(tp$p$order, "dmy")) ", day first" else ", month first" else "",
                     if (n_bad_t) sprintf("; %d row%s without a readable date dropped", n_bad_t, if (n_bad_t > 1) "s" else "") else "")
  add("time", if (tp$p$ambiguous || n_bad_t) "warn" else "pass", "format", "Time column",
      paste0(tdetail, if (tp$p$ambiguous) ". Dates like 03/04/2024 could be day or month first: read as the option says." else ""))

  # ---- the place column (optional)
  pcol <- which(grepl(paste0("(?i)", WW_EDA_PLACE_NAMES), header, perl = TRUE))
  pcol <- setdiff(pcol, tcol)
  place <- rep("ALL", nrow(M))
  unknown <- character()
  if (length(pcol)) {
    pcol <- pcol[1]
    place <- ww_eda_places(M[, pcol], markets)
    unknown <- unique(M[is.na(place), pcol])
    share_unknown <- mean(is.na(place))
    if (share_unknown > L$unknown_fail) {
      add("places", "fail", "consistency", "Places", sprintf("%d%% of the places in \"%s\" are not countries with a chart. Use ISO codes (BR, US...) or country names.",
                                                            ww_half_up(100 * share_unknown), header[pcol]))
      return(done())
    }
    n_m <- length(unique(place[!is.na(place) & place != "ALL"]))
    add("places", if (length(unknown)) "warn" else "pass", "consistency", "Places",
        paste0(sprintf("\"%s\": %d %s%s", header[pcol], n_m, if (n_m == 1) "country" else "countries", if (any(place == "ALL", na.rm = TRUE)) " and worldwide rows" else ""),
               if (length(unknown)) sprintf("; %d row%s with unknown places dropped (%s)", sum(is.na(place)), if (sum(is.na(place)) > 1) "s" else "",
                                            paste(utils::head(unknown, 5), collapse = ", ")) else ""))
  } else {
    pcol <- NA_integer_
    add("places", "pass", "consistency", "Places", "No place column: the data is read as worldwide")
  }

  # ---- the values
  comma <- delim %in% c(";", "\t")
  vcols <- setdiff(seq_len(nc), c(tcol, pcol))
  values <- list(); ignored <- character(); bad_cells <- 0L
  for (j in vcols) {
    keep <- !is_missing[, j]
    if (!any(keep)) { ignored <- c(ignored, header[j]); next }
    v <- ww_eda_numbers(M[, j], comma)
    share <- mean(!is.na(v[keep]))
    if (share >= L$numeric_share) {
      bad_cells <- bad_cells + sum(keep & is.na(v))
      values[[header[j]]] <- v
    } else ignored <- c(ignored, header[j])
  }
  if (!length(values)) { add("values", "fail", "format", "Values", "No column of numbers was found."); return(done()) }
  # Spotify's milliseconds of listening, also as minutes
  ms <- names(values)[grepl(paste0("(?i)", WW_EDA_MS_PLAYED), names(values), perl = TRUE)]
  added <- length(ms) > 0 && !"minutes_played" %in% tolower(header)
  if (added) values[["minutes_played"]] <- values[[ms[1]]] / 60000
  list_some <- function(x) paste0(paste(utils::head(x, 8), collapse = ", "), if (length(x) > 8) sprintf(" and %d more", length(x) - 8) else "")
  add("values", if (bad_cells || length(ignored)) "warn" else "pass", "format", "Values",
      paste0(sprintf("%d numeric column%s (%s)", length(values), if (length(values) > 1) "s" else "", list_some(names(values))),
             if (added) sprintf("; minutes_played added (%s / 60,000)", ms[1]) else "",
             if (bad_cells) sprintf("; %d cell%s that are not numbers read as missing", bad_cells, if (bad_cells > 1) "s" else "") else "",
             if (length(ignored)) sprintf("; text column%s ignored: %s", if (length(ignored) > 1) "s" else "", list_some(ignored)) else ""))

  # ---- consistency
  keep <- !is.na(day) & !is.na(place)
  day <- day[keep]; place <- place[keep]
  values <- lapply(values, function(v) v[keep])
  key <- paste(day, place)
  dup <- sum(duplicated(key))
  add("duplicates", if (dup && !tp$p$sub_daily) "warn" else "pass", "consistency", "Repeated days",
      if (!dup) "Each day and place appears once" else if (tp$p$sub_daily) sprintf("%d extra timestamps on days already seen: combined per day", dup)
      else sprintf("%d day-and-place pair%s: combined with the aggregation you pick", dup, if (dup > 1) "s repeat" else " repeats"))
  f <- as.numeric(first); l <- as.numeric(last)
  ud <- unique(day)
  inside <- sum(ud >= f & ud <= l)
  if (!inside) {
    add("coverage", "fail", "consistency", "Overlap with the charts", sprintf("No date falls inside the charts\u2019 period (%s to %s).", format(first), format(last)))
    return(done())
  }
  add("coverage", if (inside / length(ud) < 0.5) "warn" else "pass", "consistency", "Overlap with the charts",
      sprintf("%d of %d days fall inside the charts\u2019 period (%s to %s)", inside, length(ud), format(first), format(last)))
  fut <- sum(ud > as.numeric(today))
  add("future", if (fut) "warn" else "pass", "consistency", "Future dates",
      if (fut) sprintf("%d day%s after today", fut, if (fut > 1) "s are" else " is") else "None")
  miss <- mean(vapply(values, function(v) mean(is.na(v)), 0))
  add("missing", if (miss > L$missing_warn) "warn" else "pass", "consistency", "Missing values",
      sprintf("%s%% of the numeric cells are empty", ww_fmt_half(100 * miss)))
  const <- names(values)[vapply(values, function(v) length(unique(v[!is.na(v)])) < 2, TRUE)]
  add("constant", if (length(const)) "warn" else "pass", "consistency", "Variation",
      if (length(const)) paste0("No variation in: ", paste(const, collapse = ", ")) else "Every numeric column varies")

  done(TRUE,
       columns = list(time = header[tcol], place = if (is.na(pcol)) NULL else header[pcol], numeric = names(values), ignored = ignored),
       data = list(day = ww_iso_day(day), place = place, values = values),
       summary = list(rows = length(day), first = ww_iso_day(min(day)), last = ww_iso_day(max(day)), days = length(ud),
                      inside = inside, markets = sort(unique(place[place != "ALL"])), sub_daily = tp$p$sub_daily,
                      format = if (is_json) jt$label else ""))
}

# ---- daily series -----------------------------------------------------------------------------------------

# Sums left to right in doubles, like the browser (R's sum() and rowSums() use extended precision;
# the last-bit differences would reorder near-ties in rank correlations).
ww_sum_seq <- function(v) { s <- 0; for (x in v) s <- s + x; s }
ww_rowmean_seq <- function(M) {
  s <- rep(0, nrow(M)); n <- rep(0L, nrow(M))
  for (j in seq_len(ncol(M))) { v <- M[, j]; ok <- !is.na(v); s[ok] <- s[ok] + v[ok]; n <- n + ok }
  ifelse(n > 0, s / n, NA_real_)
}

# One numeric vector per place ("ALL" or a country code) over the panel's days (NA elsewhere).
ww_eda_daily <- function(data, column, fn = c("mean", "sum", "max", "min", "count"), panel) {
  fn <- match.arg(fn)
  d <- as.integer(as.Date(data$day) - panel$dates[1]) + 1L
  v <- data$values[[column]]
  keep <- d >= 1 & d <= length(panel$dates) & !is.na(v)
  out <- list()
  for (pl in sort(unique(data$place[keep]))) {
    i <- keep & data$place == pl
    s <- rep(NA_real_, length(panel$dates))
    grp <- split(v[i], d[i])
    agg <- vapply(grp, switch(fn, mean = function(z) ww_sum_seq(z) / length(z), sum = ww_sum_seq, max = max, min = min,
                              count = function(z) as.numeric(length(z))), 0)
    s[as.integer(names(grp))] <- agg
    out[[pl]] <- s
  }
  out
}

# The user's series and the charts' series for a set of countries: per-market data is matched country by
# country (both averaged over the countries that have data); worldwide data meets the countries' average.
ww_eda_pair <- function(daily, panel, metric, markets) {
  X <- panel$values[[metric]]
  gm <- function(cols) {
    if (!length(cols)) return(rep(NA_real_, nrow(X)))
    ww_rowmean_seq(X[, match(cols, panel$codes), drop = FALSE])
  }
  own <- intersect(markets, setdiff(names(daily), "ALL"))
  if (length(own)) {
    return(list(x = ww_rowmean_seq(do.call(cbind, daily[own])), y = gm(own), markets = own, matched = TRUE))
  }
  if (is.null(daily$ALL)) stop("the data has no values for these countries")
  list(x = daily$ALL, y = gm(markets), markets = markets, matched = FALSE)
}

# Smoothing (trailing 7-day mean, at least 4 values) and transforms, inside the window [a, b].
ww_eda_prep <- function(s, a, b, smooth = 0L, transform = c("level", "change", "weekly")) {
  transform <- match.arg(transform)
  nd <- length(s); out <- rep(NA_real_, nd)
  w <- s; w[-(a:b)] <- NA
  if (smooth > 1) {
    sm <- rep(NA_real_, nd)
    for (t in a:b) {
      v <- w[max(a, t - smooth + 1L):t]; v <- v[!is.na(v)]
      if (length(v) >= ceiling(smooth / 2)) sm[t] <- ww_sum_seq(v) / length(v)
    }
    w <- sm
  }
  if (transform == "change") {
    out[(a + 1L):b] <- w[(a + 1L):b] - w[a:(b - 1L)]
  } else if (transform == "weekly") {
    idx <- a:b; wd <- (idx - 1L) %% 7L
    for (k in 0:6) {
      ii <- idx[wd == k]; v <- w[ii]
      mu <- if (any(!is.na(v))) ww_sum_seq(v[!is.na(v)]) / sum(!is.na(v)) else NA
      out[ii] <- w[ii] - mu
    }
  } else out[a:b] <- w[a:b]
  out
}

ww_eda_cor <- function(x, y) {
  ok <- !is.na(x) & !is.na(y)
  n <- sum(ok)
  if (n < 10) return(c(r = NA_real_, n = n))
  x <- x[ok]; y <- y[ok]
  mx <- sum(x) / n; my <- sum(y) / n
  sxy <- sum((x - mx) * (y - my)); sxx <- sum((x - mx)^2); syy <- sum((y - my)^2)
  c(r = if (sxx > 0 && syy > 0) sxy / sqrt(sxx * syy) else NA_real_, n = n)
}

ww_eda_rank <- function(v) {                 # average ranks for ties (like rank(ties.method = "average"))
  o <- order(v); r <- numeric(length(v)); sv <- v[o]
  i <- 1L
  while (i <= length(v)) {
    j <- i
    while (j < length(v) && sv[j + 1L] == sv[i]) j <- j + 1L
    r[o[i:j]] <- (i + j) / 2
    i <- j + 1L
  }
  r
}

# Over time: correlation of x[t] with y[t + lag] inside the window, for lags -maxlag..maxlag. The test
# shifts x circularly by whole weeks (so weekdays stay aligned) and takes the best lag each time too.
ww_eda_lagcor <- function(x, y, a, b, maxlag = 0L, step = 7L) {
  len <- b - a + 1L
  lags <- seq(-maxlag, maxlag)
  at_lag <- function(xx, k) {
    yy <- rep(NA_real_, length(xx))
    src <- (a:b) + k; ok <- src >= a & src <= b
    yy[(a:b)[ok]] <- y[src[ok]]
    ww_eda_cor(xx, yy)
  }
  scan <- function(xx) vapply(lags, function(k) at_lag(xx, k)[["r"]], 0)
  rs <- scan(x)
  if (all(is.na(rs))) stop("fewer than 10 days with both series: widen the window or pick other countries")
  best <- which.max(abs(ifelse(is.na(rs), -Inf, rs)))
  obs <- abs(rs[best])
  shifts <- seq(step, len - step, by = step)
  mx <- vapply(shifts, function(sft) {
    xs <- x; xs[a:b] <- x[a + ((seq_len(len) - 1L + sft) %% len)]
    r <- scan(xs); if (all(is.na(r))) NA_real_ else max(abs(r), na.rm = TRUE)
  }, 0)
  mx <- mx[!is.na(mx)]
  k <- lags[best]
  yb <- rep(NA_real_, length(x)); src <- (a:b) + k; okk <- src >= a & src <= b; yb[(a:b)[okk]] <- y[src[okk]]
  ok <- !is.na(x) & !is.na(yb)
  rho <- if (sum(ok) >= 10) ww_eda_cor(ww_eda_rank(x[ok]), ww_eda_rank(yb[ok]))[["r"]] else NA_real_
  sxx <- sum((x[ok] - mean(x[ok]))^2)
  list(lags = lags, r = rs, lag = k, r_best = rs[best], n = sum(ok), spearman = rho,
       slope = if (sxx > 0) sum((x[ok] - mean(x[ok])) * (yb[ok] - mean(yb[ok]))) / sxx else NA_real_,
       p = (1 + sum(mx >= obs)) / (1 + length(mx)), n_shifts = length(mx))
}

# Your top days vs the rest: for each chart measure, the mean on days when x is in its top `q`, minus
# the mean on the other days. Tested against circular weekly shifts of x, family-wise across measures.
ww_eda_highlow <- function(x, ys, a, b, q = 0.1, step = 7L) {
  len <- b - a + 1L
  xv <- x[a:b]
  vals <- sort(xv[!is.na(xv)])
  if (length(vals) < 10) stop("fewer than 10 days of your data in the window")
  thr <- vals[floor(length(vals) * (1 - q)) + 1L]
  diff_for <- function(xw) {
    hi <- !is.na(xw) & xw >= thr; lo <- !is.na(xw) & xw < thr
    vapply(ys, function(y) {
      yw <- y[a:b]
      h <- yw[hi & !is.na(yw)]; l <- yw[lo & !is.na(yw)]
      if (length(h) < 2 || length(l) < 2) NA_real_ else sum(h) / length(h) - sum(l) / length(l)
    }, 0)
  }
  obs <- diff_for(xv)
  shifts <- seq(step, len - step, by = step)
  P <- vapply(shifts, function(sft) diff_for(xv[((seq_len(len) - 1L + sft) %% len) + 1L]), numeric(length(ys)))
  P <- matrix(P, nrow = length(ys))
  sds <- apply(P, 1, function(r) { r <- r[!is.na(r)]; if (length(r) > 2) stats::sd(r) else NA_real_ })
  z <- obs / sds
  p_each <- vapply(seq_along(ys), function(k) { r <- P[k, ]; r <- r[!is.na(r)]; if (is.na(obs[k]) || !length(r)) NA_real_ else (1 + sum(abs(r) >= abs(obs[k]))) / (1 + length(r)) }, 0)
  zmax <- apply(abs(P / sds), 2, function(col) if (all(is.na(col))) NA_real_ else max(col, na.rm = TRUE))
  zmax <- zmax[!is.na(zmax)]
  mz <- if (all(is.na(z))) NA_real_ else max(abs(z), na.rm = TRUE)
  list(threshold = thr, high_days = sum(!is.na(xv) & xv >= thr), other_days = sum(!is.na(xv) & xv < thr),
       diff = stats::setNames(obs, names(ys)), z = stats::setNames(z, names(ys)), p = stats::setNames(p_each, names(ys)),
       p_family = if (is.na(mz)) NA_real_ else (1 + sum(zmax >= mz)) / (1 + length(zmax)), n_shifts = length(zmax))
}

# Across countries: each country's average of your variable against its charts' average, in the window.
ww_eda_markets <- function(daily, panel, metric, a, b, markets) {
  X <- panel$values[[metric]]
  own <- intersect(markets, setdiff(names(daily), "ALL"))
  mean_w <- function(v) { v <- v[a:b]; v <- v[!is.na(v)]; if (length(v)) ww_sum_seq(v) / length(v) else NA_real_ }
  pts <- data.frame(code = own, x = vapply(own, function(m) mean_w(daily[[m]]), 0),
                    y = vapply(own, function(m) mean_w(X[, match(m, panel$codes)]), 0), stringsAsFactors = FALSE)
  pts <- pts[!is.na(pts$x) & !is.na(pts$y), ]
  n <- nrow(pts)
  if (n < 5) stop("this needs data for at least 5 countries")
  # a perfect correlation (|r| = 1, which rounding can also produce) has p = 0, as in cor.test()
  tp <- function(r) if (is.na(r)) NA_real_ else if (abs(r) >= 1) 0 else 2 * stats::pt(-abs(r * sqrt((n - 2) / (1 - r^2))), n - 2)
  mx <- sum(pts$x) / n; my <- sum(pts$y) / n
  sxx <- sum((pts$x - mx)^2)
  r <- if (sxx > 0 && sum((pts$y - my)^2) > 0) sum((pts$x - mx) * (pts$y - my)) / sqrt(sxx * sum((pts$y - my)^2)) else NA_real_
  rx <- ww_eda_rank(pts$x); ry <- ww_eda_rank(pts$y)
  rho <- sum((rx - mean(rx)) * (ry - mean(ry))) / sqrt(sum((rx - mean(rx))^2) * sum((ry - mean(ry))^2))
  slope <- if (sxx > 0) sum((pts$x - mx) * (pts$y - my)) / sxx else NA_real_
  list(points = pts, n = n, r = r, p = tp(r), spearman = rho, p_spearman = tp(rho), slope = slope, intercept = my - slope * mx)
}

# ---- examples ------------------------------------------------------------------------------------------

# Approximate latitude of each country's largest city (for the day-length example).
WW_LATITUDES <- c(
  AE = 24.45, AR = -34.6, AT = 48.2, AU = -33.87, BE = 50.85, BG = 42.7, BO = -16.5, BR = -23.55, BY = 53.9, CA = 43.65,
  CH = 47.37, CL = -33.45, CO = 4.71, CR = 9.93, CZ = 50.08, DE = 52.52, DK = 55.68, DO = 18.49, EC = -0.18, EE = 59.44,
  EG = 30.04, ES = 40.42, FI = 60.17, FR = 48.86, GB = 51.51, GR = 37.98, GT = 14.63, HK = 22.32, HN = 14.07, HU = 47.5,
  ID = -6.2, IE = 53.35, IL = 32.08, IN = 28.61, IS = 64.15, IT = 41.9, JP = 35.68, KR = 37.57, KZ = 43.24, LT = 54.69,
  LU = 49.61, LV = 56.95, MA = 33.57, MX = 19.43, MY = 3.14, NG = 6.52, NI = 12.11, NL = 52.37, NO = 59.91, NZ = -36.85,
  PA = 8.98, PE = -12.05, PH = 14.6, PK = 24.86, PL = 52.23, PT = 38.72, PY = -25.26, RO = 44.43, SA = 24.71, SE = 59.33,
  SG = 1.35, SK = 48.15, SV = 13.69, TH = 13.76, TR = 41.01, TW = 25.03, UA = 50.45, US = 40.71, UY = -34.9, VE = 10.48,
  VN = 10.82, ZA = -26.2
)

# Hours of daylight (Forsythe et al. 1995, the CBM model, with the sun's upper limb and refraction).
ww_daylight <- function(lat, doy) {
  theta <- 0.2163108 + 2 * atan(0.9671396 * tan(0.0086 * (doy - 186)))
  phi <- asin(0.39795 * cos(theta))
  arg <- (sin(0.8333 * pi / 180) + sin(lat * pi / 180) * sin(phi)) / (cos(lat * pi / 180) * cos(phi))
  24 - (24 / pi) * acos(pmin(pmax(arg, -1), 1))
}

# Daily counts of on-topic Guardian articles over the charts' period (for the news-coverage example).
ww_eda_news_counts <- function(panel, articles = ww_news_load()) {
  rel <- ww_news_by_topic(articles)
  if (is.null(rel) || !nrow(rel)) return(NULL)
  d <- as.integer(rel$date - panel$dates[1]) + 1L
  nd <- length(panel$dates)
  topics <- WW_NEWS_TOPICS[WW_NEWS_TOPICS$keyword %in% rel$topic, ]
  counts <- lapply(topics$keyword, function(k) tabulate(d[rel$topic == k & d >= 1 & d <= nd], nbins = nd))
  names(counts) <- topics$label
  list(start = format(panel$dates[1]), days = nd, topics = counts)
}

# The day-length example as a CSV file (one row per country and day): it goes through the validator
# like any upload.
ww_eda_daylight_csv <- function(dates, step = 1L) {
  dates <- dates[seq(1, length(dates), by = step)]
  doy <- as.integer(format(dates, "%j"))
  g <- expand.grid(i = seq_along(dates), code = names(WW_LATITUDES), stringsAsFactors = FALSE)
  h <- ww_daylight(WW_LATITUDES[g$code], doy[g$i])
  paste0("date,country,daylight_hours\n", paste(sprintf("%s,%s,%.2f", format(dates[g$i]), g$code, h), collapse = "\n"), "\n")
}
