# Trends: the world's mood day by day (annotated line chart with a segmented control), the names on
# repeat and the rising stars. Shells here; the front end draws the SVG charts and lists.

mod_insights_ui <- function(id = "trends", bundle) {
  htmltools::tags$section(
    id = id, class = "ww-section", `aria-labelledby` = paste0(id, "-title"),
    htmltools::tags$div(
      class = "ww-wrap",
      lm_head("Trends", htmltools::tagList("How the world\u2019s mood ", lm_grad("moved.")),
              "The average sound of all country charts, day by day. Hover or tap the chart to read any day.",
              id = paste0(id, "-title")),
      lm_card(
        class = "ww-mood-card", kicker = "Daily average of every chart entry", title = "Danceability, energy and happiness",
        aside = lm_seg("mood", c("All" = "all", "Danceability" = "danceability", "Energy" = "energy", "Happiness" = "valence"),
                       label = "Measure", size = "sm"),
        htmltools::tags$div(class = "ww-chart", `data-chart` = "mood", role = "img",
                            `aria-label` = "Line chart of the daily average danceability, energy and happiness"),
        htmltools::tags$p(class = "ww-note", `data-bind` = "note.mood", "")
      ),
      htmltools::tags$div(
        class = "ww-grid-2",
        lm_card(kicker = "Chart points, collaborations credited to every artist", title = "Names on repeat",
                htmltools::tags$div(class = "ww-bars", `data-list` = "artists")),
        lm_card(kicker = "Average rank, first half of the period vs second half", title = "Rising stars",
                htmltools::tags$div(class = "ww-rows is-compact", `data-list` = "momentum", role = "list"))
      )
    )
  )
}
