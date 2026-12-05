# The news desk: stories told by several outlets, with indicators of how they were covered (in the
# spirit of Ground News: who covered a story, who owns them, where they are, how they framed it, and
# what nobody covered), plus what the charts did meanwhile (the Events lab's experiment).
#
#   sources     inst/extdata/news/sources.csv: one row per outlet or aggregator, with its country,
#               ownership, focus and connector. Political lean is left empty: WorldWrapped does not rate
#               outlets. Fill `lean` and `lean_source` (a published rating) to get lean bars.
#   connectors  The Guardian's Open Platform API, RSS 2.0 / Atom / RDF feeds, the GDELT DOC 2.0 API and
#               NewsAPI. ww_news_fetch() reads them, keeps the articles that match a topic, and appends
#               them to the cache (fetched.csv.gz), which the next build (or the Shiny app's "Fetch
#               latest") reads along with the shipped Guardian snapshot.
#   stories     spikes in a topic's daily coverage (ww_news_episodes()), across every outlet.
# Function definitions only.

WW_NEWS_FRAMES <- c("Report", "Analysis", "Opinion", "Live")
WW_NEWS_OWNERSHIP <- c("Public broadcaster", "State-funded", "Trust-owned", "Non-profit", "Listed company",
                       "Private company", "Aggregator", "Unknown")

# GDELT names countries; the ones that are not country names.
WW_NEWS_COUNTRY_NAMES <- c("United States" = "US", "United Kingdom" = "GB", "South Korea" = "KR", "Russia" = "RU",
                           "China" = "CN", "Qatar" = "QA", "Iran" = "IR", "Israel" = "IL", "Turkey" = "TR",
                           "Czech Republic" = "CZ", "Hong Kong" = "HK", "Taiwan" = "TW", "Vietnam" = "VN",
                           "United Arab Emirates" = "AE", "Kenya" = "KE", "Ghana" = "GH", "Ukraine" = "UA")

#' The news sources WorldWrapped knows
#'
#' The registry of outlets and aggregators the news desk can read: their country, language,
#' ownership, focus and connector (`guardian_api`, `rss`, `gdelt` or `newsapi`). Political lean is
#' empty on purpose: fill `lean` and `lean_source` with a published rating to see lean bars.
#'
#' @param file The registry (a CSV file); by default the one shipped with the package.
#' @return A data frame, one row per source.
#' @examples
#' src <- ww_news_sources()
#' src[, c("name", "country", "ownership", "connector")]
#' @export
ww_news_sources <- function(file = ww_extdata("news", "sources.csv")) {
  if (!nzchar(file) || !file.exists(file)) stop("WorldWrapped: news source registry not found", call. = FALSE)
  s <- utils::read.csv(file, stringsAsFactors = FALSE, colClasses = "character", encoding = "UTF-8", na.strings = character())
  need <- c("id", "name", "domain", "country", "language", "ownership", "owner", "focus", "connector", "feed",
            "key_env", "lean", "lean_source", "notes")
  for (k in setdiff(need, names(s))) s[[k]] <- ""
  s <- s[nzchar(s$id), need]
  s$ownership[!s$ownership %in% WW_NEWS_OWNERSHIP] <- "Unknown"
  s
}

# ---- reading the web -------------------------------------------------------------------------------

ww_news_url <- function(url, query = list()) {
  if (!length(query)) return(url)
  enc <- vapply(query, function(v) utils::URLencode(as.character(v), reserved = TRUE), "")
  paste0(url, if (grepl("?", url, fixed = TRUE)) "&" else "?", paste(names(query), enc, sep = "=", collapse = "&"))
}

# GET a URL as text. file:// URLs (tests, offline mirrors) are read from disk, without their query.
ww_news_get <- function(url, query = list(), timeout = 20) {
  if (startsWith(url, "file://")) {
    f <- sub("[?].*$", "", sub("^file://", "", url))
    return(paste(readLines(f, warn = FALSE, encoding = "UTF-8"), collapse = "\n"))
  }
  if (!requireNamespace("curl", quietly = TRUE)) stop("fetching news needs the 'curl' package", call. = FALSE)
  h <- curl::new_handle(timeout = timeout, connecttimeout = 10, followlocation = TRUE,
                        useragent = paste0("WorldWrapped/", WW_VERSION, " (news desk; R)"))
  r <- curl::curl_fetch_memory(ww_news_url(url, query), handle = h)
  if (r$status_code >= 400) stop(sprintf("HTTP %d", r$status_code), call. = FALSE)
  txt <- rawToChar(r$content)
  if (!validUTF8(txt)) txt <- iconv(txt, "latin1", "UTF-8")
  Encoding(txt) <- "UTF-8"
  txt
}

# ---- dates ------------------------------------------------------------------------------------------

# Dates as news sources write them, to calendar days (UTC): ISO 8601 (2025-06-10T14:03:00+02:00),
# RFC 822 (Tue, 10 Jun 2025 14:03:00 GMT / +0200), GDELT (20250610T140300Z) and plain days.
ww_news_day <- function(x) {
  x <- trimws(as.character(x))
  out <- rep(NA_real_, length(x))
  zone_min <- function(z) {
    z <- toupper(z)
    named <- c(GMT = 0, UT = 0, UTC = 0, Z = 0, EST = -300, EDT = -240, CST = -360, CDT = -300, MST = -420, MDT = -360,
               PST = -480, PDT = -420, BST = 60, CET = 60, CEST = 120)
    v <- ifelse(z %in% names(named), named[z], NA_real_)
    num <- grepl("^[+-][0-9]{2}:?[0-9]{2}$", z)
    zz <- gsub(":", "", z[num])
    v[num] <- ifelse(substr(zz, 1, 1) == "-", -1, 1) * (as.numeric(substr(zz, 2, 3)) * 60 + as.numeric(substr(zz, 4, 5)))
    v[z == ""] <- 0
    v
  }
  civil <- function(y, m, d, hh, mi, off) {
    ok <- !is.na(y) & !is.na(m) & !is.na(d) & m >= 1 & m <= 12 & d >= 1 & d <= 31
    days <- ifelse(ok, ww_days_from_civil(y, m, d), NA_real_)
    mins <- ifelse(is.na(hh), 0, hh * 60 + ifelse(is.na(mi), 0, mi)) - ifelse(is.na(off), 0, off)
    days + floor(mins / 1440)
  }
  iso <- "^([0-9]{4})-([0-9]{2})-([0-9]{2})(?:[T ]([0-9]{2}):([0-9]{2})(?::[0-9]{2}(?:[.][0-9]+)?)?\\s*(Z|[+-][0-9]{2}:?[0-9]{2})?)?$"
  gd <- "^([0-9]{4})([0-9]{2})([0-9]{2})T([0-9]{2})([0-9]{2})[0-9]{2}Z$"
  rfc <- "^(?:[A-Za-z]{3},\\s*)?([0-9]{1,2})\\s+([A-Za-z]{3})[a-z]*\\s+([0-9]{4})(?:\\s+([0-9]{1,2}):([0-9]{2})(?::[0-9]{2})?)?\\s*([A-Za-z]{1,4}|[+-][0-9]{4})?$"
  grab <- function(pat, v) {
    m <- regexec(pat, v, perl = TRUE)
    do.call(rbind, lapply(regmatches(v, m), function(g) if (length(g)) g[-1] else rep(NA_character_, 6 + 0)))
  }
  num <- function(v) suppressWarnings(as.numeric(v))
  i <- grepl(iso, x, perl = TRUE)
  if (any(i)) {
    g <- grab(iso, x[i])
    out[i] <- civil(num(g[, 1]), num(g[, 2]), num(g[, 3]), num(g[, 4]), num(g[, 5]), zone_min(ifelse(is.na(g[, 6]), "", g[, 6])))
  }
  i <- is.na(out) & grepl(gd, x, perl = TRUE)
  if (any(i)) {
    g <- grab(gd, x[i])
    out[i] <- civil(num(g[, 1]), num(g[, 2]), num(g[, 3]), num(g[, 4]), num(g[, 5]), 0)
  }
  i <- is.na(out) & grepl(rfc, x, perl = TRUE)
  if (any(i)) {
    g <- grab(rfc, x[i])
    mon <- match(tolower(g[, 2]), c("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"))
    out[i] <- civil(num(g[, 3]), mon, num(g[, 1]), num(g[, 4]), num(g[, 5]), zone_min(ifelse(is.na(g[, 6]), "", g[, 6])))
  }
  as.Date(out, origin = "1970-01-01")
}

# ---- parsers: each returns the article table of ww_news_rows() ------------------------------------------

ww_news_rows <- function(date, source, outlet, outlet_country, language, title, lead, url, section = "", tags = "") {
  n <- length(url)
  fix <- function(v) { v <- as.character(v); if (length(v) == 1L && n != 1L) v <- rep(v, n); v[is.na(v)] <- ""; v }
  clean <- function(v) trimws(gsub("\\s+", " ", gsub("<[^>]*>", " ", fix(v))))
  d <- data.frame(date = format(ww_news_day(fix(date))), source = fix(source), outlet = tolower(fix(outlet)),
                  outlet_country = toupper(fix(outlet_country)), language = tolower(fix(language)), topics = "",
                  title = clean(title), lead = substr(clean(lead), 1, 300), url = fix(url), section = clean(section),
                  tags = clean(tags), stringsAsFactors = FALSE)
  d[!is.na(d$date) & d$date != "NA" & nzchar(d$url) & nzchar(d$title), ]
}

ww_news_host <- function(url) sub("^www[.]", "", tolower(sub("^[a-z]+://([^/:?#]+).*$", "\\1", url)))

# RSS 2.0, RSS 1.0 (RDF) and Atom. Elements are found by their local name, whatever their namespace
# (dc:date, content:encoded...).
ww_news_parse_feed <- function(text, source) {
  if (!requireNamespace("xml2", quietly = TRUE)) stop("reading feeds needs the 'xml2' package", call. = FALSE)
  doc <- xml2::read_xml(text, options = c("NOBLANKS", "NONET", "NOCDATA"))   # no network, no external entities
  el <- function(name, pred = "") sprintf("./*[local-name()='%s']%s", name, pred)
  items <- xml2::xml_find_all(doc, "//*[local-name()='item']")
  atom <- !length(items)
  if (atom) items <- xml2::xml_find_all(doc, "//*[local-name()='entry']")
  if (!length(items)) return(ww_news_rows(character(), "", "", "", "", character(), character(), character()))
  first_text <- function(paths) {
    vapply(items, function(it) {
      for (p in paths) {
        n <- xml2::xml_find_first(it, p)
        if (!inherits(n, "xml_missing")) {
          v <- xml2::xml_text(n)
          if (nzchar(trimws(v))) return(v)
        }
      }
      ""
    }, "")
  }
  cats <- vapply(items, function(it) {
    cn <- xml2::xml_find_all(it, el("category"))
    v <- c(xml2::xml_text(cn), xml2::xml_attr(cn, "term"), xml2::xml_text(xml2::xml_find_all(it, el("subject"))))
    v <- unique(trimws(v[!is.na(v) & nzchar(trimws(v))]))
    paste(v, collapse = "; ")
  }, "")
  link <- if (atom) first_text(c(paste0(el("link", "[@rel='alternate']"), "/@href"), paste0(el("link"), "/@href"), el("id"))) else
    first_text(c(el("link"), el("guid")))
  list(title = first_text(el("title")), lead = first_text(c(el("description"), el("summary"), el("content"), el("encoded"))),
       date = first_text(c(el("pubDate"), el("date"), el("published"), el("updated"), el("issued"))), url = trimws(link), tags = cats)
}

ww_news_from_feed <- function(text, src) {
  p <- ww_news_parse_feed(text, src$id)
  if (is.data.frame(p)) return(p)
  ww_news_rows(p$date, src$id, src$domain, src$country, src$language, p$title, p$lead, p$url, "", p$tags)
}

ww_news_from_guardian <- function(text, src = list(id = "guardian", domain = "theguardian.com", country = "GB", language = "en")) {
  j <- jsonlite::fromJSON(text, simplifyVector = TRUE)
  r <- j$response$results
  if (is.null(r) || !NROW(r)) return(ww_news_rows(character(), "", "", "", "", character(), character(), character()))
  lead <- if (!is.null(r$fields$trailText)) r$fields$trailText else ""
  tags <- if (!is.null(r$tags)) vapply(r$tags, function(t) if (NROW(t)) paste(t$webTitle, collapse = "; ") else "", "") else ""
  ww_news_rows(r$webPublicationDate, src$id, src$domain, src$country, src$language, r$webTitle, lead, r$webUrl,
               r$sectionName %||% "", tags)
}

ww_news_from_gdelt <- function(text, src = list(id = "gdelt")) {
  j <- jsonlite::fromJSON(text, simplifyVector = TRUE)
  a <- j$articles
  if (is.null(a) || !NROW(a)) return(ww_news_rows(character(), "", "", "", "", character(), character(), character()))
  names_map <- c(stats::setNames(WW_MARKETS$code, WW_MARKETS$name), WW_NEWS_COUNTRY_NAMES)
  cc <- unname(names_map[a$sourcecountry %||% rep("", nrow(a))])
  lang <- c(English = "en", Spanish = "es", Portuguese = "pt", French = "fr", German = "de", Italian = "it", Japanese = "ja")
  ww_news_rows(a$seendate, src$id, a$domain %||% ww_news_host(a$url), cc, unname(lang[a$language %||% ""]), a$title, "", a$url)
}

ww_news_from_newsapi <- function(text, src = list(id = "newsapi")) {
  j <- jsonlite::fromJSON(text, simplifyVector = TRUE)
  if (!identical(j$status, "ok")) stop(j$message %||% "NewsAPI refused the request", call. = FALSE)
  a <- j$articles
  if (is.null(a) || !NROW(a)) return(ww_news_rows(character(), "", "", "", "", character(), character(), character()))
  ww_news_rows(a$publishedAt, src$id, ww_news_host(a$url), "", "en", a$title, a$description %||% "", a$url)
}

# ---- topics ------------------------------------------------------------------------------------------

# The topics an article is about (";"-separated), with the rules of WW_NEWS_TOPICS. `keyword`, when
# given, restricts each row to the topic it was searched for (as for the Guardian snapshot).
ww_news_classify <- function(d, keyword = NULL, topics = WW_NEWS_TOPICS) {
  txt <- paste(d$title, d$lead, d$tags)
  head <- paste(d$title, d$lead)
  hits <- vapply(seq_len(nrow(topics)), function(i) {
    tp <- topics[i, ]
    keep <- grepl(tp$pattern, txt, perl = TRUE)
    if (nzchar(tp$exclude)) keep <- keep & !grepl(tp$exclude, txt, perl = TRUE)
    if (nzchar(tp$require)) keep <- keep & grepl(tp$require, head, perl = TRUE)
    if (nzchar(tp$sections_out)) keep <- keep & !grepl(paste0("^(", tp$sections_out, ")$"), d$section)
    if (!is.null(keyword)) keep <- keep & keyword == tp$keyword
    keep
  }, logical(nrow(d)))
  hits <- matrix(hits, nrow = nrow(d))
  apply(hits, 1, function(h) paste(topics$keyword[h], collapse = ";"))
}

# ---- fetching ------------------------------------------------------------------------------------------

ww_news_fetch_file <- function() file.path(ww_cache_dir(), "news", "fetched.csv.gz")

#' Fetch news from the sources' feeds and APIs
#'
#' Reads the sources of the registry ([ww_news_sources()]) with their connectors: RSS, Atom and RDF
#' feeds (the latest items), The Guardian's Open Platform API and the GDELT DOC 2.0 API (searched
#' topic by topic, for the window `from` to `to`), and NewsAPI (with a key). Articles that match a
#' topic of the news desk are appended to the cache file, which the next analysis build and the Shiny
#' app read along with the shipped Guardian snapshot. Needs the 'curl' and 'xml2' packages and a
#' network connection; a source that fails is reported and skipped.
#'
#' @param ids Ids of the sources to read (default: every source with a connector that needs no key,
#'   plus the keyed ones whose key is set, except GDELT, which is slow: name it to include it).
#' @param from,to The window for the searchable APIs (Guardian, GDELT, NewsAPI). GDELT only covers the
#'   last three months; feeds always give their latest items.
#' @param sources The registry.
#' @param file The cache file the articles are appended to.
#' @param pause Seconds between two requests to the same API (GDELT asks for five).
#' @param chunk For long windows: search the Guardian and NewsAPI in slices of this length ("month",
#'   "quarter" or "year"), most relevant articles first, so every part of the window gets articles
#'   (one request per topic and slice). `NULL` searches the window at once, newest first.
#' @param max_requests The most requests one fetch may send to one API (the Guardian's free key allows
#'   500 a day).
#' @param quiet Suppress progress messages?
#' @return A data frame with one row per source read: `id`, `ok`, `articles` (kept, on topic),
#'   `message`; the new articles are in its attribute `"articles"`.
#' @examples
#' \dontrun{
#' ww_news_fetch(c("bbc", "guardian"), from = Sys.Date() - 7)
#' }
#' @export
ww_news_fetch <- function(ids = NULL, from = Sys.Date() - 7, to = Sys.Date(), sources = ww_news_sources(),
                          file = ww_news_fetch_file(), pause = 1, chunk = NULL, max_requests = 300L, quiet = FALSE) {
  from <- as.Date(from); to <- as.Date(to)
  slices <- if (is.null(chunk)) data.frame(from = from, to = to) else {
    st <- seq(from, to, by = chunk)
    data.frame(from = st, to = pmin(c(st[-1] - 1, to), to))
  }
  has_key <- function(s) !nzchar(s$key_env) || nzchar(Sys.getenv(s$key_env)) || s$connector == "guardian_api"
  if (is.null(ids)) {
    ids <- sources$id[nzchar(sources$connector) & sources$connector != "gdelt" &
                        vapply(seq_len(nrow(sources)), function(i) has_key(sources[i, ]), TRUE)]
  }
  sel <- sources[sources$id %in% ids, ]
  say <- function(...) if (!quiet) message("WorldWrapped news: ", ...)
  kw <- WW_NEWS_TOPICS$keyword
  q_of <- function(k) if (grepl(" ", k)) paste0("\"", k, "\"") else k
  got <- list(); status <- list()
  for (i in seq_len(nrow(sel))) {
    s <- as.list(sel[i, ])
    res <- tryCatch({
      rows <- switch(s$connector,
        rss = {
          d <- ww_news_from_feed(ww_news_get(s$feed), s)
          d$topics <- ww_news_classify(d)
          d
        },
        guardian_api = {
          key <- Sys.getenv(s$key_env %||% "", "test"); if (!nzchar(key)) key <- "test"
          jobs <- expand.grid(k = kw, j = seq_len(nrow(slices)), stringsAsFactors = FALSE)
          if (nrow(jobs) > max_requests) {
            say(s$name, ": ", nrow(jobs), " requests needed, ", max_requests, " allowed: the first ", max_requests, " are sent")
            jobs <- jobs[seq_len(max_requests), ]
          }
          do.call(rbind, lapply(seq_len(nrow(jobs)), function(r) {
            k <- jobs$k[r]; sl <- slices[jobs$j[r], ]
            Sys.sleep(pause)
            d <- ww_news_from_guardian(ww_news_get(s$feed, list(q = q_of(k), `from-date` = format(sl$from), `to-date` = format(sl$to),
                                                                `page-size` = 50, `order-by` = if (is.null(chunk)) "newest" else "relevance",
                                                                `show-fields` = "trailText", `show-tags` = "keyword", `api-key` = key)), s)
            d$topics <- if (nrow(d)) ww_news_classify(d, keyword = k) else character()
            d
          }))
        },
        gdelt = {
          do.call(rbind, lapply(kw, function(k) {
            if (!startsWith(s$feed, "file://")) Sys.sleep(max(pause, 5))   # GDELT asks for five seconds (not for local files)
            d <- ww_news_from_gdelt(ww_news_get(s$feed, list(query = q_of(k), mode = "ArtList", format = "json", maxrecords = 75,
                                                             sort = "DateDesc", startdatetime = paste0(format(from, "%Y%m%d"), "000000"),
                                                             enddatetime = paste0(format(to, "%Y%m%d"), "235959"))), s)
            d$topics <- if (nrow(d)) ww_news_classify(d) else character()
            d
          }))
        },
        newsapi = {
          key <- Sys.getenv(s$key_env)
          if (!nzchar(key)) stop("set ", s$key_env, " to use NewsAPI")
          do.call(rbind, lapply(kw, function(k) {
            Sys.sleep(pause)
            d <- ww_news_from_newsapi(ww_news_get(s$feed, list(q = q_of(k), from = format(from), to = format(to), language = "en",
                                                               pageSize = 50, apiKey = key)), s)
            d$topics <- if (nrow(d)) ww_news_classify(d) else character()
            d
          }))
        },
        stop("unknown connector: ", s$connector))
      rows <- if (is.null(rows)) ww_news_empty() else rows[nzchar(rows$topics), names(ww_news_empty())]
      list(ok = TRUE, rows = rows, message = sprintf("%d on-topic article%s", nrow(rows), if (nrow(rows) == 1) "" else "s"))
    }, error = function(e) list(ok = FALSE, rows = NULL, message = conditionMessage(e)))
    say(s$name, ": ", res$message)
    status[[length(status) + 1L]] <- data.frame(id = s$id, ok = res$ok, articles = NROW(res$rows), message = res$message,
                                                stringsAsFactors = FALSE)
    if (!is.null(res$rows) && nrow(res$rows)) got[[length(got) + 1L]] <- res$rows
  }
  new <- if (length(got)) do.call(rbind, got) else ww_news_empty()
  new <- new[!duplicated(new$url), ]
  if (nrow(new) && !is.null(file)) {
    old <- ww_news_load(file)
    all <- rbind(old, new[!new$url %in% old$url, ])
    dir.create(dirname(file), showWarnings = FALSE, recursive = TRUE)
    con <- gzfile(file, "w", encoding = "UTF-8")
    utils::write.csv(all, con, row.names = FALSE, fileEncoding = "UTF-8")
    close(con)
  }
  out <- do.call(rbind, status) %||% data.frame(id = character(), ok = logical(), articles = integer(), message = character())
  attr(out, "articles") <- new
  out
}

# ---- stories and their indicators -------------------------------------------------------------------

# How an article is written: live blog, opinion, analysis or report (from its URL, section, title, tags).
ww_news_framing <- function(d) {
  s <- tolower(paste(d$section, d$tags))
  u <- tolower(d$url); t <- tolower(d$title)
  out <- rep("Report", nrow(d))
  analysis <- grepl("^analysis\\b|\\banalysis:|explainer|explained\\b|what we know|\\bq&a\\b|the big picture", t, perl = TRUE) |
    grepl("explainers?\\b|\\banalysis\\b", s, perl = TRUE)
  opinion <- grepl("/commentisfree/|/opinion/|/editorials?/|/comment/", u) |
    grepl("^(opinion|comment is free|editorial|letters)\\b", tolower(d$section), perl = TRUE) |
    grepl("\\b(opinion|editorials?)\\b", s, perl = TRUE)
  live <- grepl("/live/|/liveblog/", u) | grepl("\\blive( updates| blog)?$|as it happened|\\blive: ", t, perl = TRUE)
  out[analysis] <- "Analysis"; out[opinion] <- "Opinion"; out[live] <- "Live"
  out
}

# Outlets behind the articles: the registry (by domain), else what the article says.
ww_news_outlets <- function(a, sources) {
  dom <- unique(a$outlet[nzchar(a$outlet)])
  reg <- sources[nzchar(sources$domain), ]
  hit <- match(dom, reg$domain)
  for (i in which(is.na(hit))) {            # subdomains of a registered domain (edition.cnn.com...)
    m <- which(endsWith(dom[i], paste0(".", reg$domain)))
    if (length(m)) hit[i] <- m[1]
  }
  first_country <- function(d) { v <- a$outlet_country[a$outlet == d & nzchar(a$outlet_country)]; if (length(v)) v[1] else "" }
  data.frame(
    outlet = dom,
    name = ifelse(is.na(hit), dom, reg$name[hit]),
    source = ifelse(is.na(hit), "", reg$id[hit]),
    country = ifelse(is.na(hit) | !nzchar(reg$country[hit] %||% ""), vapply(dom, first_country, ""), reg$country[hit]),
    ownership = ifelse(is.na(hit), "Unknown", reg$ownership[hit]),
    focus = ifelse(is.na(hit), "", reg$focus[hit]),
    lean = ifelse(is.na(hit), "", reg$lean[hit]),
    stringsAsFactors = FALSE
  )
}

ww_count_string <- function(x, levels = NULL) {
  x <- x[!is.na(x) & nzchar(x)]
  if (!length(x)) return("")
  t <- table(factor(x, levels = levels %||% unique(x)))
  t <- t[t > 0]
  t <- t[order(-t, match(names(t), levels %||% names(t)))]
  paste(names(t), as.integer(t), sep = ":", collapse = "|")
}

# The news desk for the page. `events`: the Events lab's data (its catalogue, results and panel), to
# say what the charts did during each story.
ww_build_news <- function(articles = ww_news_load(), sources = ww_news_sources(), events = NULL, per_topic = 8L,
                          headlines = 10L, baseline = 28L) {
  if (is.null(articles) || !nrow(articles)) return(NULL)
  a <- articles
  a$date <- as.Date(a$date)
  a <- a[!is.na(a$date), ]
  a$framing <- ww_news_framing(a)
  outlets <- ww_news_outlets(a, sources)
  rel <- ww_news_by_topic(a)
  rel$framing <- a$framing[match(rel$url, a$url)]
  first <- min(a$date); last <- max(a$date)
  eps <- ww_news_episodes(rel, first + 28, last, per_topic = per_topic)
  panel <- events$panel
  cat_ids <- if (!is.null(events)) events$catalogue$id else character()
  home <- stats::setNames(outlets$country, outlets$outlet)
  own <- stats::setNames(outlets$ownership, outlets$outlet)
  lean <- stats::setNames(outlets$lean, outlets$outlet)
  stories <- lapply(eps, function(e) {
    ep <- rel[e$rows, ]
    ep <- ep[!duplicated(ep$url), ]
    places <- strsplit(e$places, " ", fixed = TRUE)[[1]]
    places <- places[places != "ALL"]
    hc <- unname(home[ep$outlet])
    local <- if (length(places)) mean(hc %in% places) else NA_real_
    # what the charts did: the Events lab's tested result, or the same test run now
    ev_id <- if (e$id %in% cat_ids) e$id else ""
    h <- if (nzchar(ev_id)) events$results[[ev_id]] else NULL
    if (is.null(h) && !is.null(panel) && e$start - baseline >= panel$dates[1] && e$end <= max(panel$dates)) {
      r <- tryCatch(ww_event_effect(panel, e$start, e$end, e$places, baseline), error = function(err) NULL)
      if (!is.null(r)) h <- ww_event_headline(r)
    }
    flags <- c(
      if (length(unique(ep$outlet)) == 1L) "one-outlet",
      if (length(unique(hc[nzchar(hc)])) == 1L && length(unique(ep$outlet)) > 1L) "one-country",
      if (length(places) && !any(hc %in% places)) "from-abroad",
      if (!is.null(h) && identical(h$verdict, "none") && e$ratio >= 8) "loud-news-quiet-charts",
      if (!is.null(h) && identical(h$verdict, "clear")) "charts-moved"
    )
    o <- order(grepl(WW_NEWS_ROUNDUPS, ep$title, perl = TRUE), abs(as.numeric(ep$date - e$peak)), ep$date)
    hl <- utils::head(ep[o, ], headlines)
    hl <- hl[order(hl$date), ]
    list(
      id = e$id, topic = e$topic, label = e$label, category = e$category, title = e$title,
      start = format(e$start), end = format(e$end), peak = format(e$peak),
      articles = nrow(ep), outlets = length(unique(ep$outlet)), peak_count = e$peak_count, usual = round(e$usual, 2),
      ratio = round(e$ratio, 1), days = as.integer(e$end - e$start) + 1L, after = e$after,
      places = paste(places, collapse = " "), local = if (is.na(local)) NULL else round(local, 3),
      by_outlet = ww_count_string(ep$outlet),
      by_country = ww_count_string(hc),
      by_ownership = ww_count_string(unname(own[ep$outlet]), WW_NEWS_OWNERSHIP),
      by_frame = ww_count_string(ep$framing, WW_NEWS_FRAMES),
      by_lean = ww_count_string(unname(lean[ep$outlet])),
      by_desk = ww_count_string(ep$section[nzchar(ep$section)]),
      flags = paste(flags, collapse = " "),
      event = ev_id,
      verdict = if (is.null(h)) "" else h$verdict, metric = if (is.null(h)) "" else h$metric,
      effect = if (is.null(h)) NULL else round(h$effect, 4), z = if (is.null(h) || is.na(h$z)) NULL else round(h$z, 2),
      p = if (is.null(h) || is.na(h$p_family)) NULL else round(h$p_family, 3),
      timeline = list(start = format(e$start - 14), counts = e$timeline),
      headlines = data.frame(date = format(hl$date), outlet = hl$outlet, title = hl$title, url = hl$url,
                             frame = hl$framing, section = hl$section, stringsAsFactors = FALSE)
    )
  })
  stories <- stories[order(vapply(stories, function(s) s$start, ""), decreasing = TRUE)]
  # coverage by week and category, for the desk's overview
  wk <- as.Date(cut(rel$date, "week", start.on.monday = TRUE))
  cats <- unique(WW_NEWS_TOPICS$category)
  tcat <- WW_NEWS_TOPICS$category[match(rel$topic, WW_NEWS_TOPICS$keyword)]
  weeks <- seq(min(wk), max(wk), by = "week")
  cover <- lapply(stats::setNames(cats, cats), function(cg) tabulate(match(wk[tcat == cg & !duplicated(paste(rel$url, tcat))], weeks), nbins = length(weeks)))
  cover <- cover[vapply(cover, sum, 0) > 0]
  n_by_src <- table(a$source)
  src <- sources
  src$articles <- as.integer(ifelse(src$id %in% names(n_by_src), n_by_src[src$id], 0L))
  src$status <- ifelse(src$articles > 0, "in this build",
                       ifelse(nzchar(src$key_env) & src$connector != "guardian_api", "needs a key", "can be fetched"))
  ol <- outlets
  ol$articles <- as.integer(table(factor(a$outlet, levels = ol$outlet)))
  list(
    first = format(first), last = format(last), articles = nrow(a), outlets = ol[order(-ol$articles), ],
    sources = src[, c("id", "name", "domain", "country", "language", "ownership", "owner", "focus", "connector", "key_env",
                      "lean", "lean_source", "notes", "articles", "status")],
    topics = WW_NEWS_TOPICS[, c("keyword", "label", "category")],
    stories = stories,
    coverage = list(start = format(weeks[1]), weeks = length(weeks), categories = cover),
    frames = WW_NEWS_FRAMES, ownership = WW_NEWS_OWNERSHIP,
    rated = any(nzchar(sources$lean))
  )
}
