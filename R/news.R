# News as an event source: The Guardian headlines (raw files in data-raw/news/guardian/, one CSV per
# search keyword, semicolon-separated: data;pais;fonte;tema;titulo;lide;link;secao; shipped as the
# compact inst/extdata/news/articles.csv.gz), plus whatever ww_news_fetch() brought in. The searches are full
# text, so most rows only mention the keyword in passing: an article counts for a topic only when the
# topic's pattern is in its title, lead or tags. Days when a topic's coverage spikes become candidate
# events, with the places the articles are tagged with. Function definitions only.

# Topic rules, one per search keyword. `pattern` is matched (perl) against title, lead and tags;
# `exclude` drops false friends; `sections_out` drops sections where the word means something else.
WW_NEWS_TOPICS <- data.frame(
  keyword = c("6ix9ine", "Amy Winehouse", "Bob Marley", "Bolsonaro", "COP", "Diddy", "Epstein", "Lula",
              "Madonna", "UN", "attack", "earthquake", "heat wave", "hurricane", "louvre", "olympics",
              "oscar", "snowstorm", "storm", "tornado", "tsunami"),
  label = c("6ix9ine", "Amy Winehouse", "Bob Marley", "Bolsonaro", "UN climate summit (COP)", "Diddy",
            "Epstein", "Lula", "Madonna", "United Nations", "Attacks", "Earthquakes", "Heatwaves",
            "Hurricanes", "The Louvre", "Olympics", "Oscars", "Snowstorms", "Storms", "Tornadoes", "Tsunamis"),
  pattern = c("(?i)6ix9ine|tekashi", "(?i)winehouse", "(?i)\\bmarley\\b", "(?i)bolsonaro",
              "(?i)\\bcop ?(2[0-9]|30)\\b|un climate (summit|conference|talks)", "(?i)diddy|sean combs",
              "(?i)epstein", "\\bLula\\b", "(?i)\\bmadonna\\b", "\\bUN\\b|United Nations",
              "(?i)\\b(terror(ist)? )?attacks?\\b", "(?i)earthquake|\\bquake", "(?i)heat ?waves?|extreme heat",
              "(?i)hurricane", "(?i)louvre", "(?i)olympic|paralympic", "(?i)\\boscars?\\b|academy awards?",
              "(?i)snow ?storm|blizzard", "(?i)\\bstorms?\\b", "(?i)tornado", "(?i)tsunami"),
  exclude = c("", "", "", "", "", "", "", "", "(?i)madonna and child", "", "(?i)heart attack|panic attack",
              "", "", "", "", "", "(?i)piastri|oscar wilde|pistorius", "", "(?i)storm of (criticism|protest)", "", ""),
  require = c("", "", "", "", "", "", "", "", "", "",
              "(?i)kill|dead|deadly|death|terror|shoot|stab|bomb|missile|drone|wounded|injur|gunman|attacker",
              "", "", "", "", "", "", "", "", "", ""),
  sections_out = c("", "", "", "", "", "", "", "", "", "", "Sport|Football", "", "", "", "", "", "Sport|Football",
                   "", "Sport|Football", "", ""),
  category = c("Celebrity & news", "Music & awards", "Music & awards", "Politics", "Climate", "Celebrity & news",
               "Celebrity & news", "Politics", "Music & awards", "Politics", "Conflict & security",
               "Disaster & weather", "Disaster & weather", "Disaster & weather", "Culture", "Sport",
               "Music & awards", "Disaster & weather", "Disaster & weather", "Disaster & weather", "Disaster & weather"),
  stringsAsFactors = FALSE
)

# Newsletters and round-ups: they mention everything, so they make poor headlines for a story.
WW_NEWS_ROUNDUPS <- paste0("(?i)^(morning mail|afternoon update|first edition|first thing|five great reads|the week in|this week in|",
                           "weekend|saturday|sunday|evening briefing|morning briefing|the briefing|what we.re reading|",
                           "today in focus|headlines)\\b|\\bbusiness live\\b|\\bas it happened\\b|^.{0,25}\\bquiz\\b|",
                           "\\|\\s*(first thing|morning mail|afternoon update|the briefing|first edition)\\s*$|",
                           "(;[^;]*){2,}")   # three items or more in one title: a round-up

# Place names in tags and titles -> country codes (the country names, plus common variants).
WW_PLACE_ALIASES <- c(
  "US" = "US", "USA" = "US", "US news" = "US", "America" = "US", "UK" = "GB", "UK news" = "GB", "Britain" = "GB",
  "England" = "GB", "Scotland" = "GB", "Wales" = "GB", "London" = "GB", "Australia news" = "AU",
  "South Korea" = "KR", "Korea" = "KR", "Czech Republic" = "CZ", "T\u00fcrkiye" = "TR", "UAE" = "AE", "Dubai" = "AE",
  "Paris" = "FR", "Rio de Janeiro" = "BR", "S\u00e3o Paulo" = "BR", "Mexico City" = "MX", "Tokyo" = "JP",
  "Los Angeles" = "US", "New York" = "US", "Florida" = "US", "Texas" = "US", "California" = "US",
  "Valencia" = "ES", "Madrid" = "ES", "Berlin" = "DE", "Buenos Aires" = "AR", "Manila" = "PH", "Bangkok" = "TH"
)

# The raw Guardian files (data-raw/news/guardian/, one CSV per search keyword). Used by
# data-raw/news.R to build the compact article file shipped in inst/extdata/news/.
ww_read_news <- function(dir) {
  files <- list.files(dir, pattern = "\\.csv$", full.names = TRUE)
  if (!length(files)) return(NULL)
  rows <- lapply(files, function(f) {
    d <- utils::read.csv(f, sep = ";", quote = "\"", encoding = "UTF-8", fileEncoding = "UTF-8-BOM",
                         stringsAsFactors = FALSE, colClasses = "character", check.names = FALSE, row.names = NULL)
    d[, intersect(c("data", "pais", "tema", "titulo", "lide", "link", "secao"), names(d)), drop = FALSE]
  })
  d <- do.call(rbind, rows)
  data.frame(
    date = as.Date(substr(d$data, 1, 10)), keyword = d$pais, tags = d$tema, title = d$titulo,
    lead = gsub("<[^>]+>", "", d$lide), url = d$link, section = d$secao, stringsAsFactors = FALSE
  )
}

# Keep the articles that are about their topic, and tag them with a topic id.
ww_news_relevant <- function(news, topics = WW_NEWS_TOPICS) {
  out <- lapply(seq_len(nrow(topics)), function(i) {
    tp <- topics[i, ]
    d <- news[news$keyword == tp$keyword, ]
    if (!nrow(d)) return(NULL)
    txt <- paste(d$title, d$lead, d$tags)
    keep <- grepl(tp$pattern, txt, perl = TRUE)
    if (nzchar(tp$exclude)) keep <- keep & !grepl(tp$exclude, txt, perl = TRUE)
    if (nzchar(tp$require)) keep <- keep & grepl(tp$require, paste(d$title, d$lead), perl = TRUE)
    if (nzchar(tp$sections_out)) keep <- keep & !grepl(paste0("^(", tp$sections_out, ")$"), d$section)
    d <- d[keep & !is.na(d$date), ]
    if (!nrow(d)) return(NULL)
    d$topic <- tp$keyword
    d[!duplicated(d$url), ]
  })
  do.call(rbind, out)
}

# Countries an article is about, from its tags, section and title.
ww_news_places <- function(d) {
  names_map <- c(stats::setNames(WW_MARKETS$code, WW_MARKETS$name), WW_PLACE_ALIASES)
  keys <- names(names_map)
  pat <- paste0("(?<![\\w])(", paste(gsub("([.()])", "\\\\\\1", keys), collapse = "|"), ")(?![\\w])")
  lapply(paste(d$tags, d$section, d$title, sep = "; "), function(s) {
    m <- regmatches(s, gregexpr(pat, s, perl = TRUE))[[1]]
    unique(unname(names_map[m]))
  })
}

# Spikes in a topic's daily coverage: days well above the previous four weeks (median + 3 MAD and at
# least `min_articles`), merged when less than four days apart, inside [from, to]. Each episode is
# scored by its excess coverage (articles above the usual level); the `per_topic` strongest are kept.
# rel: one row per article and topic (ww_news_by_topic()). Returns one list per episode: its rows in
# `rel`, dates, usual level, peak, places, headline and a daily timeline (14 days either side).
ww_news_episodes <- function(rel, from, to, min_articles = 5, min_excess = 8, per_topic = 6, max_days = 14) {
  if (is.null(rel) || !nrow(rel)) return(list())
  days <- seq(from - 60, to + 14, by = "day")
  out <- list()
  for (tp in unique(rel$topic)) {
    tinfo <- WW_NEWS_TOPICS[WW_NEWS_TOPICS$keyword == tp, ]
    if (!nrow(tinfo)) next
    idx <- which(rel$topic == tp)
    cnt <- tabulate(match(rel$date[idx], days), nbins = length(days))
    spike <- logical(length(days)); usual <- numeric(length(days))
    for (t in 29:length(days)) {
      prev <- cnt[(t - 28):(t - 1)]
      usual[t] <- stats::median(prev)
      spike[t] <- cnt[t] >= max(min_articles, usual[t] + 3 * max(stats::mad(prev, constant = 1), 1))
    }
    sd <- which(spike & days >= from & days <= to)
    if (!length(sd)) next
    groups <- cumsum(c(1, diff(sd) > 3))
    eps <- lapply(unique(groups), function(g) {
      span <- sd[groups == g]
      start <- days[min(span)]; end <- min(days[max(span)], start + max_days - 1)
      span <- span[days[span] <= end]
      list(span = span, start = start, end = end, excess = sum(cnt[span] - usual[span]))
    })
    eps <- Filter(function(e) e$excess >= min_excess, eps)
    eps <- utils::head(eps[order(-vapply(eps, `[[`, 0, "excess"))], per_topic)
    for (e in eps) {
      in_ep <- idx[rel$date[idx] >= e$start & rel$date[idx] <= e$end]
      ep <- rel[in_ep, ]
      pk <- e$span[which.max(cnt[e$span])]
      peak <- days[pk]
      pl <- table(unlist(ww_news_places(ep)))
      pl <- sort(pl[pl >= max(2, 0.25 * nrow(ep))], decreasing = TRUE)
      pl <- utils::head(names(pl), 5)
      # the headline: an article on the peak day whose title names the topic, else the nearest one
      on_topic <- grepl(tinfo$pattern, ep$title, perl = TRUE) & !is.na(ep$title) & nzchar(ep$title)
      roundup <- grepl(WW_NEWS_ROUNDUPS, ep$title, perl = TRUE)
      score <- ifelse(on_topic, 0, 100) + ifelse(roundup, 50, 0) + abs(as.numeric(ep$date - peak))
      lead <- ep[order(score), ][1, ]
      u <- mean(usual[e$span])
      i0 <- match(e$start, days); i1 <- match(e$end, days)
      tl <- cnt[max(1, i0 - 14):min(length(days), i1 + 14)]
      after <- cnt[(i1 + 1):min(length(days), i1 + 14)]
      out[[length(out) + 1]] <- list(
        id = paste0("news-", gsub("[^a-z0-9]+", "-", tolower(tp)), "-", format(e$start, "%Y%m%d")),
        topic = tp, label = tinfo$label, category = tinfo$category, title = trimws(lead$title),
        start = e$start, end = e$end, peak = peak, peak_count = cnt[pk], usual = u,
        ratio = cnt[pk] / max(u, 1), excess = e$excess, rows = in_ep, order = order(score),
        places = if (length(pl)) paste(pl, collapse = " ") else "ALL",
        timeline = tl, after = sum(after > 0)
      )
    }
  }
  out[order(vapply(out, function(e) as.numeric(e$start), 0))]
}

# The spikes as candidate events for the Events lab.
ww_news_events <- function(rel, from, to, min_articles = 5, min_excess = 8, per_topic = 6, max_days = 14) {
  eps <- ww_news_episodes(rel, from, to, min_articles, min_excess, per_topic, max_days)
  lapply(eps, function(e) {
    ep <- rel[e$rows, ]
    outlets <- unique(ep$outlet %||% rep("", nrow(ep)))
    outlets <- outlets[nzchar(outlets)]
    who <- if (length(outlets) == 1L && outlets == "theguardian.com") "The Guardian" else if (length(outlets) <= 1L) "the news" else sprintf("%d outlets", length(outlets))
    heads <- ep[e$order, c("date", "title", "url", "section")]
    list(
      id = e$id, name = paste0(e$label, ": ", e$title), start = e$start, end = e$end, category = e$category,
      places = e$places,
      description = sprintf("%d articles from %s about %s in %d day%s (usually %s a day).", nrow(ep), who, e$label,
                            as.integer(e$end - e$start) + 1L, if (e$end > e$start) "s" else "", format(round(e$usual, 1))),
      source = if (who == "The Guardian") "The Guardian" else "News desk", topic = e$topic, articles = nrow(ep),
      excess = round(e$excess), headlines = utils::head(heads, 6)
    )
  })
}

# ---- the compact article table --------------------------------------------------------------------------

# One row per article (an article found by several keywords keeps all its topics, ";"-separated).
# The Guardian snapshot: its outlet, country and language are known.
ww_news_compact <- function(rel, source = "guardian", outlet = "theguardian.com", outlet_country = "GB", language = "en") {
  if (is.null(rel) || !nrow(rel)) return(ww_news_empty())
  rel <- rel[order(rel$date, rel$url), ]
  topics <- tapply(rel$topic, rel$url, function(t) paste(sort(unique(t)), collapse = ";"))
  a <- rel[!duplicated(rel$url), ]
  data.frame(date = format(a$date), source = source, outlet = outlet, outlet_country = outlet_country, language = language,
             topics = unname(topics[a$url]), title = a$title, lead = substr(a$lead, 1, 300), url = a$url,
             section = a$section, tags = a$tags, stringsAsFactors = FALSE)
}

ww_news_empty <- function() {
  data.frame(date = character(), source = character(), outlet = character(), outlet_country = character(),
             language = character(), topics = character(), title = character(), lead = character(),
             url = character(), section = character(), tags = character(), stringsAsFactors = FALSE)
}

# Read article tables (the shipped Guardian snapshot and the fetched articles), one row per article.
ww_news_load <- function(files = c(ww_extdata("news", "articles.csv.gz"), ww_news_fetch_file())) {
  files <- files[nzchar(files) & file.exists(files)]
  if (!length(files)) return(ww_news_empty())
  a <- do.call(rbind, lapply(files, function(f) {
    d <- utils::read.csv(f, stringsAsFactors = FALSE, colClasses = "character", encoding = "UTF-8", na.strings = character())
    for (k in setdiff(names(ww_news_empty()), names(d))) d[[k]] <- ""
    if (all(!nzchar(d$outlet)) && all(d$source == "guardian")) { d$outlet <- "theguardian.com"; d$outlet_country <- "GB"; d$language <- "en" }
    d[, names(ww_news_empty())]
  }))
  a <- a[!duplicated(a$url) & nzchar(a$topics), ]
  a[order(a$date, a$url), ]
}

# One row per article and topic, in the shape ww_news_episodes() reads.
ww_news_by_topic <- function(a) {
  if (!nrow(a)) return(NULL)
  tp <- strsplit(a$topics, ";", fixed = TRUE)
  i <- rep(seq_len(nrow(a)), lengths(tp))
  data.frame(date = as.Date(a$date[i]), topic = unlist(tp), title = a$title[i], lead = a$lead[i], url = a$url[i],
             section = a$section[i], tags = a$tags[i], source = a$source[i], outlet = a$outlet[i],
             outlet_country = a$outlet_country[i], stringsAsFactors = FALSE)
}
