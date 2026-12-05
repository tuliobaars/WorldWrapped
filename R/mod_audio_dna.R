# The sound: the hit formula as a bubble chart (one bubble per song, size = countries reached,
# colour = happiness) with segmented controls for both axes, and the profile of the average hit.

mod_audio_dna_ui <- function(id = "sound", bundle) {
  fm <- WW_FEATURE_META
  axes <- stats::setNames(fm$key, fm$label)
  htmltools::tags$section(
    id = id, class = "ww-section", `aria-labelledby` = paste0(id, "-title"),
    htmltools::tags$div(
      class = "ww-wrap",
      lm_head("The sound", htmltools::tagList("The ", lm_grad("hit formula.")),
              "Each bubble is one of the period\u2019s biggest songs. Pick what goes on each axis; hover or tap a bubble to meet the song.",
              id = paste0(id, "-title")),
      htmltools::tags$div(
        class = "ww-sound-grid",
        lm_card(
          class = "ww-scatter-card",
          htmltools::tags$div(
            class = "ww-axis-pickers",
            htmltools::tags$div(htmltools::tags$span(class = "ww-label", "Across"),
                                lm_seg("x", axes, "danceability", label = "Horizontal axis", size = "sm")),
            htmltools::tags$div(htmltools::tags$span(class = "ww-label", "Up"),
                                lm_seg("y", axes, "energy", label = "Vertical axis", size = "sm"))
          ),
          htmltools::tags$div(class = "ww-chart is-square", `data-chart` = "scatter", role = "img",
                              `aria-label` = "Bubble chart of the biggest songs"),
          htmltools::tags$div(class = "ww-legend is-inline", `data-legend` = "scatter")
        ),
        lm_card(class = "ww-avg-hit", kicker = "The average hit", title = "What the charts sound like",
                htmltools::tags$div(`data-part` = "avg-hit"))
      )
    )
  )
}
