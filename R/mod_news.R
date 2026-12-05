# News desk: the stories behind the Events lab's news events, told by every outlet WorldWrapped reads,
# with indicators of how each was covered (outlets, ownership, where they are based, framing, lean when
# rated, blind spots) and what the charts did meanwhile. Shell here; inst/app/www/js/news.js draws it. In Shiny,
# "Fetch latest" reads the sources' feeds and APIs (ww_news_fetch()) and redraws the desk. Function
# definitions only.

# Domain palettes (LUM-V-05): 3:1 on both canvases, like the event categories.
WW_NEWS_COLOURS <- list(
  ownership = c("Public broadcaster" = "#0f9b8e", "State-funded" = "#c92a2a", "Trust-owned" = "#5e5ce6",
                "Non-profit" = "#2b8a3e", "Listed company" = "#1c7ed6", "Private company" = "#e8590c",
                "Aggregator" = "#ae3ec9", "Unknown" = "#868e96"),
  frames = c(Report = "#1c7ed6", Analysis = "#0f9b8e", Opinion = "#e8590c", Live = "#d6336c"),
  countries = c("#5e5ce6", "#0f9b8e", "#e8590c", "#1c7ed6", "#ae3ec9", "#2b8a3e", "#d6336c", "#a2845e")
)

WW_NEWS_FLAGS <- data.frame(
  id = c("one-outlet", "one-country", "from-abroad", "loud-news-quiet-charts", "charts-moved"),
  label = c("One outlet", "One country", "Seen from abroad", "Loud news, quiet charts", "The charts moved"),
  what = c("Only one outlet covered it here: there is nothing to compare its telling with.",
           "Several outlets, all based in the same country.",
           "No outlet based in the places the story is about covered it: it was told from outside.",
           "Coverage jumped well above its usual level, but the charts of the places it touched did not change.",
           "The charts of the places it touched changed more than in 95% of ordinary windows (the Events lab's test)."),
  stringsAsFactors = FALSE
)

mod_news_ui <- function(id = "news", bundle) {
  nw <- bundle[["news"]]
  tile <- function(label, value, bind) {
    htmltools::tags$div(class = "ww-nd-stat", htmltools::tags$b(`data-nd-stat` = bind, value), htmltools::tags$span(label))
  }
  htmltools::tags$section(
    id = id, class = "ww-section ww-news-desk", `aria-labelledby` = paste0(id, "-title"),
    htmltools::tags$div(
      class = "ww-wrap",
      lm_head("News desk", htmltools::tagList("Every story, ", lm_grad("and who told it.")),
              paste0("The stories behind the Events lab, grouped from every outlet WorldWrapped reads: who covered each one, who owns ",
                     "them, where they are based, how they framed it, what went uncovered, and what the charts did meanwhile."),
              id = paste0(id, "-title")),
      if (is.null(nw)) htmltools::tags$p(class = "ww-empty", "This build has no news data.") else htmltools::tagList(
        htmltools::tags$div(
          class = "ww-nd-stats",
          tile("stories", length(nw$stories), "stories"),
          tile("articles on topic", fmt_int(nw$articles), "articles"),
          tile(if (nrow(nw$outlets) == 1) "outlet" else "outlets", nrow(nw$outlets), "outlets"),
          tile(sprintf("of %d sources in this build", nrow(nw$sources)), sum(nw$sources$articles > 0), "sources"),
          tile("coverage", paste(format(as.Date(nw$first), "%b %Y"), "\u2013", format(as.Date(nw$last), "%b %Y")), "range")
        ),
        htmltools::tags$div(class = "ww-nd-banner", `data-nd-banner` = "", hidden = NA),
        lm_card(
          class = "ww-nd-river", kicker = "Coverage by week", title = "What the desk read, topic by topic",
          aside = htmltools::tags$div(class = "ww-legend", `data-nd-legend` = ""),
          htmltools::tags$div(class = "ww-nd-river-chart", `data-nd-river` = "", role = "img",
                              `aria-label` = "On-topic articles per week, stacked by category")
        ),
        htmltools::tags$div(
          class = "ww-nd-controls",
          htmltools::tags$label(class = "ww-search",
                                ww_icon("search", 16),
                                htmltools::tags$span(class = "ww-visually-hidden", "Search stories"),
                                htmltools::tags$input(type = "search", placeholder = "Search stories, places, outlets", autocomplete = "off",
                                                      `data-search` = "news")),
          lm_seg("ndsort", c("Latest" = "latest", "Biggest" = "biggest", "Charts moved" = "moved", "Blind spots" = "blind"),
                 "latest", label = "Order stories", size = "sm"),
          htmltools::tags$span(class = "ww-nd-bars-pick", htmltools::tags$span(class = "ww-label", "Bars show"),
                               lm_seg("ndbars", c("Ownership" = "ownership", "Framing" = "frame", "Based in" = "country", "Lean" = "lean"),
                                      "ownership", label = "What the coverage bars show", size = "sm")),
          htmltools::tags$span(
            class = "ww-nd-btns",
            lm_btn("Sources", "ghost", "sm", action = "news-sources", title = "Every source the desk can read"),
            lm_btn("Fetch latest", "primary", "sm", action = "news-fetch", class = "ww-nd-fetch",
                   title = "Read the sources' feeds and APIs now (in the Shiny app)")
          )
        ),
        htmltools::tags$div(class = "ww-nd-cats", `data-nd-cats` = ""),
        htmltools::tags$div(class = "ww-nd-grid", `data-nd-grid` = "", `aria-live` = "polite"),
        htmltools::tags$div(class = "ww-nd-more", lm_btn("Show more stories", "ghost", "sm", action = "news-more")),
        htmltools::tags$details(
          class = "ww-method",
          htmltools::tags$summary("How the news desk works, and what it cannot tell"),
          htmltools::tags$div(
            class = "ww-method-grid",
            htmltools::tags$div(
              htmltools::tags$p(ww_inline(
                htmltools::tags$b("Stories. "), "Every article is matched to the desk\u2019s topics by its title, lead and tags. A story is a ",
                "spike in a topic\u2019s daily coverage, counted across all outlets: days well above the four weeks before (median plus three ",
                "median absolute deviations, and at least five articles), merged when less than four days apart. The same spikes are the ",
                "Events lab\u2019s news events."
              )),
              htmltools::tags$p(ww_inline(
                htmltools::tags$b("Indicators. "), "Outlets: how many told the story. Ownership: public broadcaster, state-funded, trust, ",
                "non-profit, listed or private company, from the source registry. Based in: each outlet\u2019s home country (The Guardian\u2019s ",
                "US and Australian editions count as British). Framing: live blog, opinion, analysis or report, read from the address, ",
                "section and title. Intensity: the peak day against the usual level. Staying power: days with coverage in the two weeks after."
              )),
              htmltools::tags$p(ww_inline(
                htmltools::tags$b("Political lean is not rated here. "), "WorldWrapped does not score outlets. To see lean bars, add a ",
                htmltools::tags$code("lean"), " and its ", htmltools::tags$code("lean_source"), " (a published rating you trust) to ",
                htmltools::tags$code("inst/extdata/news/sources.csv"), "."
              ))
            ),
            htmltools::tags$div(
              htmltools::tags$p(htmltools::tags$b("Blind spots")),
              htmltools::tags$dl(class = "ww-defs is-compact", lapply(seq_len(nrow(WW_NEWS_FLAGS)), function(i) htmltools::tagList(
                htmltools::tags$dt(WW_NEWS_FLAGS$label[i]), htmltools::tags$dd(WW_NEWS_FLAGS$what[i])))),
              htmltools::tags$p(class = "ww-note", ww_inline(
                "This build reads ", sum(nw$sources$articles > 0), " of the ", nrow(nw$sources), " registered sources. ",
                "The others are fetched in the Shiny app (Fetch latest) or with ", htmltools::tags$code("WorldWrapped::ww_news_fetch()"),
                ", then baked in by the next build. Feeds give their latest items; the Guardian and GDELT APIs can search back in time."
              ))
            )
          )
        )
      )
    )
  )
}

# The desk as the front end reads it.
ww_news_json <- function(news) {
  if (is.null(news)) return(NULL)
  c(news[setdiff(names(news), "stories")],
    list(stories = lapply(news$stories, function(s) { s$headlines <- ww_round(s$headlines); s }),
         colours = lapply(WW_NEWS_COLOURS, as.list), flags = WW_NEWS_FLAGS))
}

# Shiny: "Fetch latest" reads the chosen sources, then rebuilds the desk for this session.
mod_news_handlers <- function(bundle) {
  list(
    `news-fetch` = function(msg) {
      src <- ww_news_sources()
      ids <- intersect(as.character(unlist(msg$ids %||% character())), src$id)
      if (!length(ids)) stop("pick at least one source")
      days <- min(max(as.integer(msg$days %||% 7L), 1L), 90L)
      status <- ww_news_fetch(ids, from = Sys.Date() - days, to = Sys.Date(), sources = src, quiet = TRUE)
      news <- ww_build_news(ww_news_load(), src, bundle$events)
      list(status = as.data.frame(status)[, c("id", "ok", "articles", "message")], news = ww_news_json(news))
    }
  )
}
