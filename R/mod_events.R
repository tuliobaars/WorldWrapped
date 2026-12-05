# Events lab: pick an event (curated, spotted in The Guardian's coverage, or your own) and test whether
# the charts of the places it touched sounded different while it happened. The experiment runs in the
# browser on the country-day panel (inst/app/www/js/engine.js, the same arithmetic as ww_event_effect()), so
# new events get an answer at once, in Shiny and in the HTML file alike. Function definitions only.

# Category colours (a domain palette, LUM-V-05): 3:1 on both canvases.
WW_EVENT_CATEGORY_COLOURS <- c(
  "Holiday & culture" = "#e8590c", "Religion" = "#a2845e", "Music release" = "#bf5af2", "Music & awards" = "#ff375f",
  "Sport" = "#0f9b8e", "Politics" = "#5e5ce6", "Disaster & weather" = "#d9480f", "Conflict & security" = "#c92a2a",
  "Climate" = "#2b8a3e", "Celebrity & news" = "#ae3ec9", "Culture" = "#1c7ed6", "Economy & markets" = "#0c8599",
  "Other" = "#868e96"
)

# Other event sources worth joining (shown in the lab and in the README).
WW_EVENT_SOURCES <- data.frame(
  name = c("GDELT", "Wikipedia Current events portal", "Wikipedia pageviews API", "Google Trends",
           "Nager.Date public holidays", "ACLED", "EM-DAT", "Copernicus ERA5 / Meteostat", "MusicBrainz",
           "setlist.fm"),
  what = c("Worldwide news events coded daily by country and theme, back to 2015: the broadest free feed.",
           "A day-by-day, human-curated list of notable events.",
           "Daily attention to any article (a person, a film, a disaster), per language edition.",
           "Search interest by country and day for any topic.",
           "Public holidays of 100+ countries as JSON: a clean source of local events.",
           "Political violence and protests, geocoded and dated.",
           "Natural and technological disasters by country, with their scale.",
           "Daily weather by place: heatwaves and cold snaps as events.",
           "Release dates of albums and singles, to test release weeks.",
           "Concert dates and places: tours as local events."),
  stringsAsFactors = FALSE
)

mod_events_ui <- function(id = "events", bundle) {
  ev <- bundle$events
  n_cur <- if (is.null(ev)) 0 else sum(ev$catalogue$source == "Curated")
  n_news <- if (is.null(ev)) 0 else sum(ev$catalogue$source != "Curated")
  htmltools::tags$section(
    id = id, class = "ww-section ww-events", `aria-labelledby` = paste0(id, "-title"),
    htmltools::tags$div(
      class = "ww-wrap",
      lm_head("Events lab", htmltools::tagList("Did the news ", lm_grad("change the music?")),
              paste0("Pick an event, from a curated list, from spikes in The Guardian\u2019s coverage, or one of your own, and ",
                     "test whether the charts of the places it touched sounded different while it happened."),
              id = paste0(id, "-title")),
      if (is.null(ev)) htmltools::tags$p(class = "ww-empty", "This build has no events data.") else htmltools::tags$div(
        class = "ww-events-grid",
        htmltools::tags$aside(
          class = "ww-card ww-ev-picker", `aria-label` = "Events",
          lm_seg("evsource", stats::setNames(c("curated", "news", "mine"),
                                             c(paste0("Curated \u00b7 ", n_cur), paste0("In the news \u00b7 ", n_news), "Yours")),
                 label = "Event source", size = "sm"),
          htmltools::tags$label(class = "ww-search",
                                ww_icon("search", 16),
                                htmltools::tags$span(class = "ww-visually-hidden", "Search events"),
                                htmltools::tags$input(type = "search", placeholder = "Search events", autocomplete = "off",
                                                      `data-search` = "events")),
          htmltools::tags$div(class = "ww-ev-cats", `data-ev-cats` = ""),
          htmltools::tags$div(class = "ww-ev-list", role = "listbox", `aria-label` = "Events", `data-ev-list` = ""),
          htmltools::tags$div(
            class = "ww-ev-actions",
            lm_btn("New event", "primary", "sm", icon = "plus", action = "ev-new"),
            lm_btn("Import CSV", "ghost", "sm", action = "ev-import", title = "name, start, end, category, places"),
            lm_btn("Export yours", "ghost", "sm", action = "ev-export"),
            htmltools::tags$input(type = "file", accept = ".csv,text/csv", hidden = NA, `data-ev-file` = "")
          )
        ),
        htmltools::tags$div(class = "ww-ev-result", `data-ev-result` = "", `aria-live` = "polite",
                            htmltools::tags$p(class = "ww-empty", "Pick an event to run its experiment."))
      ),
      htmltools::tags$details(
        class = "ww-method",
        htmltools::tags$summary("How the experiment works, and where to find more events"),
        htmltools::tags$div(
          class = "ww-method-grid",
          htmltools::tags$div(
            htmltools::tags$p(ww_inline(
              htmltools::tags$b("The comparison. "), "For each measure, the average of the affected countries\u2019 charts during the event ",
              "minus their average over the days before it (the baseline), minus the same change in every other country. ",
              "Subtracting the other countries removes what happened everywhere at once, like the Christmas songs of December. ",
              "Worldwide events have no other countries to compare with: their change is shown as it is."
            )),
            htmltools::tags$p(ww_inline(
              htmltools::tags$b("The placebo test. "), "The same comparison is repeated on every ordinary window of the same length ",
              "that starts on the same weekday and does not touch the event. A change counts as clear when its strongest measure ",
              "beats 95% of those windows, where each window also gets to pick its strongest of the eight measures, so testing ",
              "eight measures does not inflate the false alarms (a max-statistic permutation test)."
            )),
            htmltools::tags$p(ww_inline(
              htmltools::tags$b("What it cannot tell. "), "It is observational: a change during an event is not proof the event caused it. ",
              "Look at the chart, check what else happened in the baseline, and try another baseline length."
            ))
          ),
          htmltools::tags$div(
            htmltools::tags$p(htmltools::tags$b("More event sources to join")),
            htmltools::tags$dl(class = "ww-defs is-compact", lapply(seq_len(nrow(WW_EVENT_SOURCES)), function(i) htmltools::tagList(
              htmltools::tags$dt(WW_EVENT_SOURCES$name[i]), htmltools::tags$dd(WW_EVENT_SOURCES$what[i]))))
          )
        )
      )
    )
  )
}
