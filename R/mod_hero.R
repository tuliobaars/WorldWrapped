# Hero: the first screen (LUM-C-02). Headline promise as display type with gradient key words,
# lede, count-up stats, period chips and a "Begin" cue (lumenJourney's cinema hero).

mod_hero_ui <- function(id = "top", bundle) {
  p <- bundle$data[[bundle$default_period]]
  ov <- p$overview
  all <- bundle$periods[bundle$periods$id == "all", ]
  periods <- bundle$periods
  period_choices <- stats::setNames(periods$id, periods$label)
  stat <- function(value, label, bind) {
    htmltools::tags$div(class = "ww-stat",
                        htmltools::tags$b(class = "ww-stat-num", ww_count(value, bind = bind)),
                        htmltools::tags$span(class = "ww-stat-label", label))
  }
  htmltools::tags$section(
    id = id, class = "ww-hero", `aria-labelledby` = "ww-hero-title",
    htmltools::tags$p(class = "ww-hero-kicker", ww_inline(
      "Spotify daily Top 50 \u00b7 ", ov$n_markets, " countries \u00b7 ", all$range
    )),
    htmltools::tags$h1(id = "ww-hero-title", class = "ww-display", ww_inline("The world, ", lm_grad("wrapped."))),
    htmltools::tags$p(class = "ww-hero-lede", ww_inline(
      "The planet pressed play. This is what it played. ",
      htmltools::tags$span(class = "ww-soft", fmt_int(ov$n_tracks), " songs, ", fmt_int(ov$n_artists), " artists and ",
                           fmt_int(ov$n_days), " days of charts from ", ov$n_markets,
                           " countries. Flip through the Wrapped cards, follow the journey, then explore it yourself.")
    )),
    htmltools::tags$p(class = "ww-hero-note", ww_inline(
      if (isTRUE(bundle$sample)) "Sample data: no chart file was found, so the numbers below are synthetic. " else NULL,
      "Built from Spotify\u2019s daily Top 50 charts (one per country, plus the Global Top 50). ",
      "An unofficial analysis, not affiliated with Spotify."
    )),
    htmltools::tags$div(
      class = "ww-stats",
      stat(ov$n_markets, "markets", "overview.n_markets"),
      stat(ov$n_tracks, "songs", "overview.n_tracks"),
      stat(ov$n_artists, "artists", "overview.n_artists"),
      stat(ov$n_days, "chart days", "overview.n_days")
    ),
    htmltools::tags$p(class = "ww-hero-hint", "Rewrap the whole story for one year:"),
    htmltools::tags$div(class = "ww-chips", role = "radiogroup", `aria-label` = "Period", `data-seg` = "period",
      lapply(seq_len(nrow(periods)), function(i) {
        on <- periods$id[i] == bundle$default_period
        htmltools::tags$button(type = "button", class = "ww-chip is-choice", role = "radio",
                               `aria-checked` = if (on) "true" else "false", tabindex = if (on) "0" else "-1",
                               `data-value` = periods$id[i], title = periods$range[i],
                               periods$label[i], if (isTRUE(periods$partial[i])) htmltools::tags$small(" partial"))
      })
    ),
    htmltools::tags$a(class = "ww-link", href = "#markets", `data-action` = "goto",
                      paste0("Or open one country\u2019s chart: ", ov$n_markets, " to choose from "), htmltools::HTML("&rarr;")),
    htmltools::tags$a(class = "ww-begin", href = "#wrapped", `data-action` = "goto",
                      htmltools::tags$span("Begin"), htmltools::tags$span(class = "ww-mouse", `aria-hidden` = "true", htmltools::tags$i()))
  )
}
