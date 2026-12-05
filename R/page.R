# The page: glass navigation, the chapters (modules), the floating period pill, the footer and the
# overlays (sheet, toasts, tooltip). One tag tree for both hosts; `mode` only changes what the
# host can offer (a download in Shiny, print in the HTML file). Function definitions only.

WW_SECTIONS <- c(wrapped = "Wrapped", overview = "Glance", journey = "Journey", trends = "Trends", you = "You",
                 events = "Events", news = "News", stocks = "Stocks", explore = "Explore", markets = "Countries", sound = "Sound")

ww_nav <- function(bundle, mode) {
  htmltools::tags$header(
    class = "ww-nav",
    htmltools::tags$div(
      class = "ww-nav-in",
      htmltools::tags$a(class = "ww-brand", href = "#top", `data-action` = "goto",
                        htmltools::tags$span(class = "ww-logo", `aria-hidden` = "true"),
                        htmltools::tags$span("WorldWrapped")),
      htmltools::tags$nav(class = "ww-links", `aria-label` = "Chapters",
                          lapply(names(WW_SECTIONS), function(id) {
                            htmltools::tags$a(href = paste0("#", id), `data-section` = id, `data-action` = "goto", WW_SECTIONS[[id]])
                          })),
      htmltools::tags$div(
        class = "ww-nav-actions",
        htmltools::tags$span(class = "ww-badge", title = "Built from Spotify's public daily charts. Not affiliated with Spotify.",
                             if (isTRUE(bundle$sample)) "Sample data" else "Unofficial"),
        htmltools::tags$span(class = "ww-mode", title = "How this page is delivered",
                             htmltools::tags$i(class = "ww-dot"), if (mode == "shiny") "Shiny" else "HTML"),
        lm_btn("Play story", "primary", "sm", icon = "play", action = "play-story", class = "ww-hide-sm"),
        if (mode == "shiny") {
          htmltools::tags$a(id = "ww_download", class = "ww-btn is-ghost is-sm shiny-download-link ww-hide-sm", href = "",
                            target = "_blank", download = NA, title = "Download this page as one offline HTML file",
                            ww_icon("download", 14), htmltools::tags$span("Save"))
        } else {
          lm_btn("Print", "ghost", "sm", icon = "print", action = "print", class = "ww-hide-sm", title = "Print or save as PDF")
        },
        lm_icon_btn("sound", "Sound on: mute the previews", action = "sound-toggle", class = "ww-sound-btn"),
        lm_icon_btn("theme", "Switch between cinema (dark) and paper (light)", action = "theme")
      )
    ),
    htmltools::tags$div(class = "ww-progress", `aria-hidden` = "true", htmltools::tags$i())
  )
}

ww_pill <- function(bundle) {
  periods <- bundle$periods
  htmltools::tags$div(
    class = "ww-pill", role = "region", `aria-label` = "Period filter",
    htmltools::tags$span(class = "ww-pill-status",
                         htmltools::tags$i(class = "ww-dot"),
                         htmltools::tags$b(`data-bind` = "overview.n_markets", bundle$data[[bundle$default_period]]$overview$n_markets),
                         htmltools::tags$span(" countries \u00b7 "),
                         htmltools::tags$span(`data-bind` = "period.range", periods$range[periods$id == bundle$default_period])),
    lm_seg("period", stats::setNames(periods$id, periods$label), bundle$default_period, label = "Period", size = "sm",
           class = "is-accent"),
    lm_btn("Share", "plain", "sm", icon = "share", action = "share", title = "Copy a link to this view")
  )
}

ww_footer <- function(bundle, mode) {
  all <- bundle$periods[bundle$periods$id == "all", ]
  ov <- bundle$data$all$overview %||% bundle$data[[1]]$overview
  dl <- function(term, def) htmltools::tagList(htmltools::tags$dt(term), htmltools::tags$dd(def))
  htmltools::tags$footer(
    class = "ww-footer",
    htmltools::tags$div(
      class = "ww-wrap ww-footer-grid",
      htmltools::tags$div(
        htmltools::tags$p(class = "ww-kicker", "About the data"),
        htmltools::tags$h2(class = "ww-footer-title", "How to read the numbers"),
        htmltools::tags$p(ww_inline(
          "Spotify\u2019s daily Top 50 of ", ov$n_markets, " countries, plus the Global Top 50, from ",
          fmt_date(all$from), " to ", fmt_date(all$to), " (", fmt_int(all$days), " chart days, ",
          fmt_int(ov$n_entries), " country chart entries). Songs are identified by title and artists. ",
          "Audio features are Spotify\u2019s own scores, averaged over chart entries."
        )),
        if (isTRUE(bundle$sample)) htmltools::tags$p(class = "ww-warn", "This build uses synthetic sample data: no chart file was found.")
      ),
      htmltools::tags$dl(
        class = "ww-defs",
        dl("Chart entry", "One song on one country\u2019s chart on one day."),
        dl("Chart points", "50 points a day at #1, down to 1 at #50, in every country. They rank songs by how high and how long they charted."),
        dl("Reach", "How many country charts a song appeared on, at least once."),
        dl("The world", "All country charts together. The Global Top 50 is kept apart so songs are not counted twice."),
        dl("Happiness", "Spotify\u2019s valence: how positive a song sounds, from 0 to 100%.")
      )
    ),
    htmltools::tags$div(
      class = "ww-wrap ww-footer-bar",
      htmltools::tags$span(ww_inline("WorldWrapped \u00b7 built ", substr(bundle$built_at, 1, 10), " \u00b7 ",
                                     if (mode == "shiny") "Shiny app" else "standalone HTML file")),
      htmltools::tags$span(class = "ww-effects", htmltools::tags$span("Effects"),
                           lm_seg("effects", c("Full" = "full", "Lite" = "lite"), "full", label = "Visual effects", size = "sm")),
      htmltools::tags$span("Design: taiga Lumen (cinema and paper themes)")
    )
  )
}

ww_overlays <- function() {
  htmltools::tagList(
    htmltools::tags$div(
      class = "ww-scrim", hidden = NA, `data-scrim` = "",
      htmltools::tags$div(
        class = "ww-sheet", role = "dialog", `aria-modal` = "true", `aria-labelledby` = "ww-sheet-title", tabindex = "-1",
        lm_icon_btn("close", "Close", action = "close-sheet", class = "ww-sheet-close"),
        htmltools::tags$div(class = "ww-sheet-body", `data-sheet` = "")
      )
    ),
    htmltools::tags$div(class = "ww-toasts", role = "status", `aria-live` = "polite"),
    # the preview player: stored preview addresses play here at once; songs without one go through
    # Spotify's embedded player, loaded on the first such play (never before)
    htmltools::tags$div(
      class = "ww-player", hidden = NA, role = "region", `aria-label` = "Song preview", `data-player` = "",
      htmltools::tags$div(class = "ww-player-head",
                          htmltools::tags$span(class = "ww-player-title", `data-player-title` = ""),
                          htmltools::tags$span(class = "ww-player-eq", `aria-hidden` = "true", htmltools::tags$i(), htmltools::tags$i(), htmltools::tags$i()),
                          lm_icon_btn("play", "Play", action = "player-toggle", class = "ww-player-btn ww-player-toggle"),
                          lm_icon_btn("sound", "Sound on: mute the previews", action = "sound-toggle", class = "ww-player-btn ww-sound-btn"),
                          lm_icon_btn("close", "Close the player", action = "player-close", class = "ww-player-btn")),
      htmltools::tags$div(class = "ww-player-bar", `data-player-bar` = "", title = "Jump to a moment", htmltools::tags$i()),
      htmltools::tags$p(class = "ww-player-hint", "Tap anywhere on the page to let the previews play with sound."),
      htmltools::tags$div(class = "ww-player-embed", `data-player-embed` = ""),
      htmltools::tags$p(class = "ww-player-note", `data-player-note` = "",
                        "30-second previews (an internet connection is needed).")
    ),
    htmltools::tags$div(class = "ww-tip", role = "tooltip", hidden = NA)
  )
}

# Ambient light: lumenJourney's bokeh (fixed, non-interactive, slow; off in print and capture).
ww_ambient <- function() {
  htmltools::tags$div(class = "ww-ambient", `aria-hidden` = "true", lapply(1:12, function(i) htmltools::tags$i()))
}

# Sets the saved theme before the first paint (DLV-07); the markup already carries the default.
ww_theme_boot <- function() {
  htmltools::tags$script(htmltools::HTML(paste0(
    "(function(r){try{var t=localStorage.getItem('ww-theme');if(t==='dark'||t==='paper')r.setAttribute('data-theme',t);",
    "var q=location.search,f=/[?&]lite/.test(q)?'lite':/[?&]full/.test(q)?'full':localStorage.getItem('ww-effects');",
    "if(f==='lite'||f==='full')r.setAttribute('data-effects',f);",
    "if(/[?&]capture/.test(q))r.setAttribute('data-capture','1');}catch(e){}})(document.currentScript.parentNode);"
  )))
}

# The whole page as one tag tree. `data` is the JSON payload (ww_payload()).
ww_page <- function(bundle, mode = c("shiny", "html"), theme = "dark", data = ww_payload(bundle, mode)) {
  mode <- match.arg(mode)
  htmltools::tags$div(
    class = "ww", id = "ww", `data-mode` = mode, `data-theme` = theme, `data-period` = bundle$default_period,
    ww_theme_boot(),
    htmltools::tags$a(class = "ww-skip", href = "#wrapped", "Skip to the story"),
    ww_ambient(),
    ww_nav(bundle, mode),
    htmltools::tags$main(
      mod_hero_ui("top", bundle),
      mod_wrapped_story_ui("wrapped", bundle),
      mod_overview_ui("overview", bundle),
      mod_journey_ui("journey", bundle),
      mod_insights_ui("trends", bundle),
      mod_you_ui("you", bundle),
      mod_events_ui("events", bundle),
      mod_news_ui("news", bundle),
      mod_stocks_ui("stocks", bundle),
      mod_explore_ui("explore", bundle),
      mod_country_ui("markets", bundle),
      mod_audio_dna_ui("sound", bundle)
    ),
    ww_footer(bundle, mode),
    ww_pill(bundle),
    ww_overlays(),
    htmltools::tags$noscript(htmltools::tags$p(class = "ww-noscript", "The charts and the story need JavaScript.")),
    ww_taiga()$taiga_json_script(structure(ww_to_json(data), class = "json"), "ww-data")
  )
}
