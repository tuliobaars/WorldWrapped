# At a glance: big-number tiles with mini charts (lumenJourney "At a glance") and the chart
# dominators list with search. The shells are built here; the front end fills them from the period
# data and redraws them when the period changes.

mod_overview_ui <- function(id = "overview", bundle) {
  htmltools::tags$section(
    id = id, class = "ww-section", `aria-labelledby` = paste0(id, "-title"),
    htmltools::tags$div(
      class = "ww-wrap",
      lm_head("At a glance", "The charts, in plain language.",
              "The key findings of the period. Every number follows the period you pick in the pill at the bottom of the screen.",
              id = paste0(id, "-title")),
      htmltools::tags$div(
        class = "ww-bento",
        lm_tile("Global #1 anthem", class = "is-wide", tile = "anthem"),
        lm_tile("Most-charted artist", tile = "artist"),
        lm_tile("The average hit", tile = "vibe"),
        lm_tile("Local or global?", tile = "reach"),
        lm_tile("Global Top 50", tile = "global"),
        lm_tile("Chart habits", class = "is-wide", tile = "habits")
      ),
      lm_card(
        class = "ww-dominators", kicker = "The chart", title = "Worldwide chart dominators",
        aside = htmltools::tags$div(
          class = "ww-card-tools",
          htmltools::tags$label(class = "ww-search",
                                ww_icon("search", 16),
                                htmltools::tags$span(class = "ww-visually-hidden", "Search songs or artists"),
                                htmltools::tags$input(type = "search", placeholder = "Search any song or artist",
                                                      autocomplete = "off", `data-search` = "tracks",
                                                      `aria-controls` = paste0(id, "-results"))),
          lm_seg("sort", c("Points" = "points", "Reach" = "markets", "#1s" = "n1"), label = "Sort by", size = "sm")
        ),
        htmltools::tags$div(class = "ww-search-results", id = paste0(id, "-results"), role = "listbox", hidden = NA),
        htmltools::tags$div(class = "ww-rows", `data-list` = "dominators", role = "list"),
        htmltools::tags$div(
          class = "ww-card-foot",
          htmltools::tags$p(class = "ww-note", `data-bind` = "note.dominators", "Chart points: 50 a day at #1, down to 1 at #50, in every country."),
          lm_btn("Show more", "ghost", "sm", action = "more-dominators")
        )
      )
    )
  )
}
