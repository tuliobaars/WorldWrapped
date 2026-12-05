# Countries: one country against the world (or against another country), in the layout of
# lumenJourney's efficacy chapter: "Comparing A with B" selects, a verdict card with a difference
# plot, paired bars, key numbers and the country's own chart. In Shiny the country data comes from
# the server on request (mod_country_handlers()); the HTML file embeds every country.

WW_POPULAR <- c("US", "BR", "MX", "JP", "KR", "DE", "GB", "IN", "FR", "NG")

mod_country_ui <- function(id = "markets", bundle) {
  mk <- bundle$markets
  mk <- mk[order(mk$code != WW_GLOBAL, mk$name), ]
  default <- if ("BR" %in% mk$code) "BR" else mk$code[mk$code != WW_GLOBAL][1]
  choices <- stats::setNames(mk$code, mk$name)
  groups <- ifelse(mk$code == WW_GLOBAL, "Worldwide", mk$region)
  ord <- order(match(groups, c("Worldwide", WW_REGIONS)), mk$name)
  cmp <- c(stats::setNames("WORLD", "the world (all countries)"), choices[ord])
  cmp_groups <- c("Worldwide", groups[ord])
  popular <- intersect(WW_POPULAR, mk$code)

  htmltools::tags$section(
    id = id, class = "ww-section", `aria-labelledby` = paste0(id, "-title"),
    htmltools::tags$div(
      class = "ww-wrap",
      lm_head("Countries", htmltools::tagList("Pick a country. ", lm_grad("Hear the difference.")),
              "Every country has its own Top 50. See what makes one chart sound different from the world, or from another country.",
              id = paste0(id, "-title")),
      htmltools::tags$div(
        class = "ww-compare",
        htmltools::tags$span("Comparing"),
        lm_select("market", choices[ord], default, "Country", groups = groups[ord]),
        htmltools::tags$span("with"),
        lm_select("versus", cmp, "WORLD", "Compare with", groups = cmp_groups)
      ),
      htmltools::tags$div(class = "ww-chips is-quick", `aria-label` = "Popular countries",
                          lapply(popular, function(code) {
                            htmltools::tags$button(type = "button", class = "ww-chip", `data-market` = code,
                                                   htmltools::tags$span(`aria-hidden` = "true", country_flag(code)), " ",
                                                   market_info(code)$name)
                          })),
      htmltools::tags$div(
        class = "ww-market", `data-market-view` = "", `aria-live` = "polite",
        htmltools::tags$div(
          class = "ww-market-grid",
          lm_card(class = "ww-verdict", kicker = "The verdict", htmltools::tags$div(`data-part` = "verdict")),
          lm_card(class = "ww-kpis", kicker = "Key numbers", htmltools::tags$div(`data-part` = "kpis"))
        ),
        htmltools::tags$div(
          class = "ww-market-grid is-even",
          lm_card(kicker = "Audio DNA", title = htmltools::tags$span(`data-part` = "dna-title", "Sound profile"),
                  htmltools::tags$div(`data-part` = "dna")),
          lm_card(kicker = "Ranked by chart points in this country", title = htmltools::tags$span(`data-part` = "top-title", "Top songs"),
                  htmltools::tags$div(class = "ww-rows is-compact", `data-part` = "top", role = "list"),
                  htmltools::tags$div(class = "ww-card-foot", lm_btn("Show more", "ghost", "sm", action = "more-market")))
        ),
        lm_card(class = "ww-local-card", kicker = "Local heroes", title = htmltools::tags$span(`data-part` = "local-title", "Only here"),
                htmltools::tags$div(`data-part` = "local"))
      )
    )
  )
}

# Server side (Shiny only): answers the front end's requests for one country.
mod_country_handlers <- function(bundle) {
  list(
    market = function(msg) {
      code <- toupper(as.character(msg$code %||% ""))
      period <- as.character(msg$period %||% bundle$default_period)
      if (!period %in% names(bundle$data)) stop("unknown period")
      if (!code %in% bundle$markets$code) stop("unknown country")
      ww_market_json(bundle, period, code)
    }
  )
}
