# Delivery (taiga delivery model, taiga/inst/guides/DELIVERY_MODEL.md): one front end, shipped as a
# Shiny app and as one standalone HTML file. The page (ww_page()) and the assets
# (inst/app/www/css/worldwrapped.css, inst/app/www/js/worldwrapped.js) are the same in both; the data travels as JSON.
#   - HTML:  everything embedded (every country, every song record the page can open), no server.
#   - Shiny: the page carries the periods; countries, song records and the full song search come from
#            the server over one input (input$ww_msg) and one custom message ("ww-msg") (DLV-11).
# Function definitions only.

WW_VERSION <- "2.1.0"

# taiga: the installed package when available, otherwise the vendored subset (R/taiga_lite.R).
ww_taiga <- function() {
  if (requireNamespace("taiga", quietly = TRUE)) return(asNamespace("taiga"))
  list(taiga_json_script = tl_json_script, taiga_check_assets = tl_check_assets, taiga_html_page = tl_html_page,
       taiga_export_html = tl_export_html, taiga_contrast = tl_contrast, taiga_luminance = tl_luminance,
       taiga_css_vars = tl_css_vars)
}

# The front end: one stylesheet and three scripts, in load order (the engine is pure and testable
# in Node; the app; the Events lab, which plugs into the app).
WW_SCRIPTS <- c("engine.js", "eda-engine.js", "you-engine.js", "worldwrapped.js", "events.js", "news.js", "you.js", "stocks.js", "explore.js")

ww_assets <- function() {
  www <- ww_asset_dir()
  list(css = file.path(www, "css", "worldwrapped.css"), js = file.path(www, "js", WW_SCRIPTS))
}

# The JSON the front end reads. Same serialiser for the embedded payload and for Shiny replies,
# so both hosts see identical data (DLV-31). Data frames travel as columns (each key written once,
# about 40% smaller); the front end turns them back into rows (WW.rows()).
ww_to_json <- function(x) {
  as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null", na = "null", digits = 4, dataframe = "columns"))
}

# ---- payload -----------------------------------------------------------------------------------

ww_round <- function(df, digits = 3) {
  for (n in names(df)) if (is.double(df[[n]])) df[[n]] <- round(df[[n]], digits)
  df
}

# Compact song rows for the front end.
ww_track_rows <- function(tr) {
  if (!nrow(tr)) return(data.frame())
  out <- data.frame(
    id = tr$id, name = tr$name, artists = tr$artists, album = tr$album_name,
    year = tr$release_year, cover = ww_cover_index(tr$name, tr$artists), url = tr$album_cover_url,
    markets = tr$markets, points = tr$points, best = tr$best_rank, avg = round(tr$avg_rank, 1),
    days1 = tr$days_at_1, n1 = tr$number_one_markets, explicit = tr$is_explicit,
    dur = round(tr$duration_ms / 1000), global_best = tr$global_best,
    danceability = round(tr$danceability, 3), energy = round(tr$energy, 3), valence = round(tr$valence, 3),
    acousticness = round(tr$acousticness, 3), speechiness = round(tr$speechiness, 3), tempo = round(tr$tempo, 1),
    stringsAsFactors = FALSE
  )
  if (all(is.na(out$url))) out$url <- NULL  # the source has no cover URLs: covers are generated
  if (!is.null(tr$sid) && !all(is.na(tr$sid))) out$sid <- tr$sid   # Spotify id: the 30-second preview
  out
}

# Where one song charted, as "CODE:best:entries:days1|..." (compact, for the embedded records).
ww_charts_string <- function(ch) {
  ch <- ch[order(ch$best_rank, -ch$entries), ]
  paste(ch$country, ch$best_rank, ch$entries, ch$days_at_1, sep = ":", collapse = "|")
}

ww_market_json <- function(bundle, period, code, top_n = 15) {
  m <- ww_market_payload(bundle, period, code, top_n)
  if (isTRUE(m$empty)) return(list(code = code, period = period, empty = TRUE))
  rows <- function(df, extra = character()) {
    if (!nrow(df)) return(data.frame())
    out <- data.frame(id = df$id, name = df$name, artists = df$artists, cover = ww_cover_index(df$name, df$artists),
                      url = df$album_cover_url, year = df$release_year, markets = df$markets, points = df$points,
                      best = df$best_rank, entries = df$entries, stringsAsFactors = FALSE)
    if (all(is.na(out$url))) out$url <- NULL
    if (!is.null(df$sid) && !all(is.na(df$sid))) out$sid <- df$sid
    for (e in extra) out[[e]] <- df[[e]]
    out
  }
  prof <- m$profile
  prof <- lapply(prof, function(v) if (is.double(v)) round(v, 4) else v)
  list(
    code = code, period = period, empty = FALSE,
    profile = prof,
    top = rows(m$top, c("days_at_1", "avg_rank")),
    only_here = rows(m$only_here),
    top_artist = m$top_artist
  )
}

ww_record_json <- function(bundle, period, id) {
  r <- ww_track_record(bundle, period, id)
  if (is.null(r)) return(NULL)
  tr <- as.data.frame(r$track, stringsAsFactors = FALSE)
  list(track = as.list(ww_track_rows(tr)), charts = ww_charts_string(r$charts))
}

ww_search_json <- function(bundle, period, query, limit = 12) {
  res <- ww_track_search(bundle, period, query, limit)
  if (!nrow(res)) return(list())
  tr <- bundle$data[[period]]$tracks
  ww_track_rows(tr[match(res$id, tr$id), ])
}

# One period, as the front end sees it. In HTML mode every country and every song the page can open
# is embedded; in Shiny mode those come from the server on request.
ww_period_json <- function(bundle, pid, mode, top_tracks = 150) {
  p <- bundle$data[[pid]]
  tr <- p$tracks
  markets <- NULL
  ids <- c(seq_len(min(top_tracks, nrow(tr))), p$momentum$id,
           unlist(lapply(p$facts, function(f) if (is.numeric(f$id)) f$id)))   # song ids (not event ids)
  if (mode == "html") {
    markets <- lapply(stats::setNames(bundle$markets$code, bundle$markets$code),
                      function(code) ww_market_json(bundle, pid, code))
    ids <- c(ids, unlist(lapply(markets, function(m) c(m$top$id, m$only_here$id))))
  }
  ids <- sort(unique(ids[!is.na(ids)]))
  rows <- ww_track_rows(tr[match(ids, tr$id), ])
  if (mode == "html") {
    ch <- p$track_charts[p$track_charts$id %in% ids, ]
    by_id <- split(ch, ch$id)
    rows$charts <- vapply(as.character(rows$id), function(i) ww_charts_string(by_id[[i]]), "")
  }
  facts <- lapply(p$facts, function(f) { if (!is.null(f$date)) f$date <- format(f$date); f })
  mo <- p$momentum
  list(
    id = pid,
    period = list(id = pid, label = p$period$label, range = p$period$range, days = p$period$days),
    overview = rapply(p$overview, function(v) if (is.double(v)) round(v, 4) else v, how = "replace"),
    dna = lapply(p$dna, round, 4),
    tracks = rows,
    artists = ww_round(utils::head(p$artists, 12)),
    profiles = ww_round(p$profiles, 4),
    mood = ww_round(p$mood, 4),
    momentum = data.frame(id = mo$id, rank_early = round(mo$rank_early, 1), rank_late = round(mo$rank_late, 1),
                          improvement = round(mo$improvement, 1)),
    spread = p$spread,
    facts = facts,
    journey = ww_journey_steps(p),
    story = list(count = length(ww_story_cards(p))),
    markets = markets,
    search = if (mode == "html") "embedded" else "server",
    n_songs = nrow(tr)
  )
}

# The Events lab: the catalogue with each event's tested headline, the songs that rose, the Guardian
# headlines, and the names of every song the lab can show. The panel travels separately
# (ww_panel_json()), so it is only decoded when the lab is opened.
ww_events_json <- function(bundle) {
  ev <- bundle$events
  if (is.null(ev)) return(NULL)
  cat <- ev$catalogue
  res <- ev$results[cat$id]
  num <- function(k) vapply(res, function(r) as.numeric(r[[k]] %||% NA), 0)
  catalogue <- data.frame(
    id = cat$id, name = cat$name, start = format(cat$start), end = format(cat$end), category = cat$category,
    places = cat$places, description = cat$description, reference = cat$reference, source = cat$source,
    metric = vapply(res, `[[`, "", "metric"), effect = round(num("effect"), 4), z = round(num("z"), 2),
    p = round(num("p_family"), 3), verdict = vapply(res, `[[`, "", "verdict"), stringsAsFactors = FALSE
  )
  songs <- lapply(res, function(r) ww_round(r$songs, 2))
  ids <- unique(c(unlist(lapply(songs, `[[`, "id")), as.vector(ev$panel$top1)))
  ids <- sort(ids[!is.na(ids)])
  tr <- bundle$data$all$tracks
  tr <- tr[match(ids, tr$id), ]
  list(
    catalogue = catalogue, songs = songs, headlines = ev$headlines,
    tracks = data.frame(id = tr$id, name = tr$name, artists = tr$artists, cover = ww_cover_index(tr$name, tr$artists),
                        sid = if (is.null(tr$sid)) NA_character_ else tr$sid, stringsAsFactors = FALSE),
    categories = WW_EVENT_CATEGORIES, colours = as.list(WW_EVENT_CATEGORY_COLOURS),
    metrics = WW_EVENT_METRICS[, c("key", "label", "up", "down", "unit")], baseline = ev$baseline,
    first = format(ev$panel$dates[1]), last = format(ev$panel$dates[length(ev$panel$dates)]),
    songs_scope = "The songs compare the event with the 28 days before it, in the affected countries."
  )
}

ww_panel_json <- local({
  memo <- new.env()
  function(bundle) {
    key <- paste(bundle$fingerprint %||% "sample", bundle$built_at)
    if (is.null(memo[[key]])) memo[[key]] <- ww_to_json(ww_panel_encode(bundle$events$panel))
    memo[[key]]
  }
})

ww_payload <- function(bundle, mode = c("shiny", "html")) {
  mode <- match.arg(mode)
  fm <- WW_FEATURE_META
  list(
    meta = list(
      version = WW_VERSION, mode = mode, built_at = bundle$built_at, sample = isTRUE(bundle$sample),
      default_period = bundle$default_period,
      periods = bundle$periods[, c("id", "label", "range", "days", "partial")],
      markets = bundle$markets,
      regions = WW_REGIONS,
      features = fm,
      chart_size = bundle$data[[1]]$overview$chart_size
    ),
    periods = lapply(stats::setNames(bundle$periods$id, bundle$periods$id), function(pid) ww_period_json(bundle, pid, mode)),
    events = ww_events_json(bundle),
    news = ww_news_json(bundle[["news"]]),
    media = ww_media_payload(mode, embed = utils::head(ww_media_wanted(bundle), as.integer(getOption("WorldWrapped.embed_covers", 150L)))),
    you = c(ww_you_rules(), list(catalogue = if (is.null(bundle$catalogue)) "none" else if (mode == "html") "embedded" else "server")),
    stocks = ww_stocks_json(bundle),
    eda = list(rules = ww_eda_rules(), latitudes = as.list(WW_LATITUDES), news = bundle$events$news_counts,
               first = if (!is.null(bundle$events)) format(bundle$events$panel$dates[1]),
               last = if (!is.null(bundle$events)) format(max(bundle$events$panel$dates)))
  )
}

# The logo as an inline SVG favicon (a data URI: no request, no file).
WW_FAVICON <- paste0(
  "data:image/svg+xml,",
  utils::URLencode(paste0(
    "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32'><defs><linearGradient id='g' x1='0' x2='1' y1='0' y2='1'>",
    "<stop offset='0' stop-color='#5e5ce6'/><stop offset='.5' stop-color='#bf5af2'/><stop offset='1' stop-color='#ff375f'/>",
    "</linearGradient></defs><rect width='32' height='32' rx='9' fill='#1c1c1e'/><rect x='7' y='7' width='18' height='18' rx='5' fill='url(#g)'/></svg>"
  ), reserved = TRUE)
)

# ---- HTML ------------------------------------------------------------------------------------------

#' Export WorldWrapped as one standalone HTML file
#'
#' Writes the whole app (styles, scripts and data inline) into one file that opens in any browser,
#' offline: the HTML format of the taiga delivery model.
#'
#' @param bundle The analysis bundle, from [ww_load_bundle()].
#' @param file Output file.
#' @param theme Initial theme: `"dark"` (cinema) or `"paper"`.
#' @return The path of the written file, invisibly.
#' @examples
#' \donttest{
#' b <- ww_load_bundle(data_path = NA)   # the synthetic sample
#' ww_export_html(b, file.path(tempdir(), "worldwrapped.html"))
#' }
#' @export
ww_export_html <- function(bundle, file = file.path("dist", "worldwrapped.html"), theme = "dark") {
  tg <- ww_taiga()
  a <- ww_assets()
  chk <- tg$taiga_check_assets(c(a$css, a$js))
  if (!all(chk$ok)) stop("WorldWrapped: assets are not host-safe (DLV-06): ", paste(chk$file[!chk$ok], collapse = ", "), call. = FALSE)
  read <- function(f) paste(readLines(f, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  page <- ww_page_html(bundle, "html", theme = theme)
  panel <- if (!is.null(bundle$events)) tg$taiga_json_script(structure(ww_panel_json(bundle), class = "json"), "ww-panel")
  catalogue <- if (!is.null(bundle$catalogue)) tg$taiga_json_script(structure(ww_to_json(bundle$catalogue), class = "json"), "ww-catalogue")
  fragment <- paste0(
    '<style id="ww-css">\n', read(a$css), "\n</style>\n",
    page, "\n", if (!is.null(panel)) paste0(as.character(panel), "\n"),
    if (!is.null(catalogue)) paste0(as.character(catalogue), "\n"),
    paste0('<script id="ww-js-', seq_along(a$js), '">\n', vapply(a$js, read, ""), "\n</script>", collapse = "\n")
  )
  tg$taiga_export_html(htmltools::HTML(fragment), file, title = "WorldWrapped: the world's charts, wrapped",
                       head = c('<meta name="description" content="Spotify daily charts of 72 countries, wrapped.">',
                                sprintf('<link rel="icon" href="%s">', WW_FAVICON)))
}

# ---- Shiny -----------------------------------------------------------------------------------------

ww_dependency <- function() {
  htmltools::htmlDependency(
    "worldwrapped", WW_VERSION, src = c(file = normalizePath(ww_asset_dir(), winslash = "/")),
    stylesheet = "css/worldwrapped.css", script = paste0("js/", WW_SCRIPTS), all_files = FALSE
  )
}

# Handlers of the Shiny transport, by message kind. Each returns data for the front end.
ww_handlers <- function(bundle) {
  c(
    mod_country_handlers(bundle),
    mod_explore_handlers(bundle),
    mod_news_handlers(bundle),
    mod_you_handlers(bundle),
    mod_stocks_handlers(bundle),
    list(
      search = function(msg) {
        period <- as.character(msg$period %||% bundle$default_period)
        ww_search_json(bundle, period, as.character(msg$query %||% ""))
      },
      record = function(msg) {
        period <- as.character(msg$period %||% bundle$default_period)
        ww_record_json(bundle, period, as.integer(msg$track))
      },
      panel = function(msg) {
        if (is.null(bundle$events)) stop("this build has no events data")
        structure(ww_panel_json(bundle), class = "json")
      },
      songs = function(msg) {
        cd <- ww_chart_days(bundle)
        if (is.null(cd)) stop("the chart-days cache is missing (run Rscript tools/build.R)")
        baseline <- as.integer(msg$baseline %||% 28L)
        out <- ww_event_songs(cd, bundle$events$panel, as.Date(msg$start), as.Date(msg$end), msg$places %||% "ALL",
                              baseline, chart_size = bundle$data$all$overview$chart_size)
        tr <- bundle$data$all$tracks[match(out$id, bundle$data$all$tracks$id), ]
        out$name <- tr$name; out$artists <- tr$artists; out$cover <- ww_cover_index(tr$name, tr$artists)
        ww_round(out, 2)
      }
    )
  )
}

# A reply as JSON. Data that is already JSON (class "json", e.g. the encoded panel) is spliced in as is,
# instead of being re-encoded as a string.
ww_reply_json <- function(reply) {
  if (inherits(reply$data, "json")) {
    head <- ww_to_json(reply[setdiff(names(reply), "data")])
    return(paste0(substr(head, 1, nchar(head) - 1), ',"data":', as.character(reply$data), "}"))
  }
  ww_to_json(reply)
}

# One request in, one reply out: list(id, ok, data) or list(id, ok = FALSE, error).
ww_reply <- function(handlers, msg) {
  tryCatch({
    h <- handlers[[as.character(msg$kind %||% "")]]
    if (is.null(h)) stop("unknown request: ", msg$kind %||% "(none)")
    list(id = msg$id, ok = TRUE, data = h(msg))
  }, error = function(e) list(id = msg$id, ok = FALSE, error = conditionMessage(e)))
}

# The Shiny server: the transport (one input, one custom message; DLV-11) and the download of the
# standalone HTML file. `send` can be replaced in tests to capture the replies.
ww_server <- function(bundle, send = NULL) {
  handlers <- ww_handlers(bundle)
  html_cache <- NULL
  send <- send %||% function(session, reply) {
    # pre-serialised with the embedded data's serialiser (Shiny's own writes data frames as columns
    # with other options), so both hosts decode the same JSON
    session$sendCustomMessage("ww-msg", list(json = ww_reply_json(reply)))
  }
  function(input, output, session) {
    session$allowReconnect(TRUE)
    shiny::observeEvent(input$ww_msg, send(session, ww_reply(handlers, input$ww_msg)))
    output$ww_download <- shiny::downloadHandler(
      filename = function() "worldwrapped.html",
      content = function(file) {
        if (is.null(html_cache) || !file.exists(html_cache)) {
          html_cache <<- tempfile(fileext = ".html")
          ww_export_html(bundle, html_cache)
        }
        file.copy(html_cache, file, overwrite = TRUE)
      },
      contentType = "text/html"
    )
  }
}

#' The WorldWrapped Shiny app
#'
#' `ww_app()` returns the app (for deployment: `app.R` calls it); `run_app()` starts it.
#'
#' @param bundle The analysis bundle, from [ww_load_bundle()].
#' @param theme Initial theme: `"dark"` (cinema) or `"paper"`.
#' @return A `shiny.appobj`.
#' @examples
#' \dontrun{
#' run_app()
#' }
#' @export
ww_app <- function(bundle = ww_load_bundle(), theme = "dark") {
  # stored covers are served from the media folder
  md <- ww_media_dir()
  if (!dir.exists(md)) try(dir.create(md, recursive = TRUE), silent = TRUE)
  if (dir.exists(md)) shiny::addResourcePath("ww-media", normalizePath(md, winslash = "/"))
  ui <- htmltools::tagList(
    htmltools::tags$head(
      htmltools::tags$title("WorldWrapped: the world's charts, wrapped"),
      htmltools::tags$meta(name = "viewport", content = "width=device-width, initial-scale=1"),
      htmltools::tags$meta(name = "color-scheme", content = "dark light"),
      htmltools::tags$link(rel = "icon", href = WW_FAVICON),
      htmltools::tags$style("html, body { margin: 0; padding: 0; background: #000; }")
    ),
    ww_dependency(),
    htmltools::HTML(ww_page_html(bundle, "shiny", theme = theme))   # rendered once, not per request
  )
  shiny::shinyApp(ui, ww_server(bundle))
}

#' @rdname ww_app
#' @param data Path of the chart file (parquet, csv or rds); see [ww_data_path()].
#' @param ... Passed to [shiny::runApp()] (for example `port` or `launch.browser`).
#' @export
run_app <- function(data = ww_data_path(), theme = "dark", ...) {
  shiny::runApp(ww_app(ww_load_bundle(data), theme = theme), ...)
}
