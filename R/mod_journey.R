# The journey: scroll-driven storytelling with one dot per country (lumenJourney's dot grid,
# LUM-C-08: the unit of analysis is on screen). Glass step cards scroll past a sticky stage; at each
# step the dots regroup (by region) or spread along one measure. The narrative is written here, from
# the data, and shipped to the front end with the period (ww_journey_steps()).

mod_journey_ui <- function(id = "journey", bundle) {
  p <- bundle$data[[bundle$default_period]]
  steps <- ww_journey_steps(p)
  htmltools::tags$section(
    id = id, class = "ww-section ww-journey", `aria-labelledby` = paste0(id, "-title"),
    htmltools::tags$div(
      class = "ww-wrap",
      lm_head("The journey", htmltools::tagList("One dot per country. ", lm_grad("Watch them move.")),
              "Each dot is one country\u2019s daily Top 50 chart. Scroll, and the dots sort themselves by what their charts sound like.",
              id = paste0(id, "-title"))
    ),
    htmltools::tags$div(
      class = "ww-scrolly",
      htmltools::tags$div(
        class = "ww-scrolly-stage",
        htmltools::tags$div(class = "ww-legend", `data-legend` = "journey"),
        htmltools::tags$div(class = "ww-dots", `data-dots` = "journey", role = "img",
                            `aria-label` = "Countries as dots, arranged by the current step"),
        htmltools::tags$div(class = "ww-dots-axis", `data-axis` = "journey")
      ),
      htmltools::tags$div(
        class = "ww-steps", `data-steps` = "journey",
        lapply(seq_along(steps), function(i) ww_step_card(steps[[i]], i))
      )
    )
  )
}

ww_step_card <- function(step, i) {
  htmltools::tags$div(
    class = "ww-step", `data-step` = i - 1L,
    htmltools::tags$div(
      class = "ww-step-card",
      htmltools::tags$p(class = "ww-label", paste("Step", i)),
      htmltools::tags$h3(step$title),
      htmltools::tags$p(htmltools::HTML(step$body))
    )
  )
}

# Steps of the journey for one period: id, layout ("regions" or "axis"), the measure, and the text.
ww_journey_steps <- function(p) {
  cp <- p$profiles[p$profiles$country != WW_GLOBAL & p$profiles$days >= 7, ]
  if (nrow(cp) < 3) return(list())
  b <- function(x) paste0("<b>", esc(x), "</b>")
  names_list <- function(x) {
    x <- vapply(x, b, "")
    if (length(x) <= 1) return(x)
    paste0(paste(x[-length(x)], collapse = ", "), " and ", x[length(x)])
  }
  pct <- function(x) fmt_pct(x)
  world <- function(f) if (f == "local_tracks") mean(cp$local_tracks, na.rm = TRUE) else p$dna[[f]]
  ranked <- function(f) cp[order(-cp[[f]]), ]

  reg <- table(factor(cp$region, WW_REGIONS))
  reg <- reg[reg > 0]
  reg <- sort(reg, decreasing = TRUE)
  steps <- list(list(
    id = "regions", layout = "regions", metric = NULL,
    title = paste0(nrow(cp), " countries, ", length(reg), " regions"),
    body = paste0("Each dot is one country\u2019s chart. ", b(names(reg)[1]), " brings the most (", reg[[1]], "), then ",
                  esc(names(reg)[2]), " (", reg[[2]], ") and ", esc(names(reg)[3]), " (", reg[[3]], ").")
  ))
  axis_step <- function(f, title, lead, tail_fun) {
    r <- ranked(f)
    n <- nrow(r)
    list(
      id = f, layout = "axis", metric = f, world = world(f),
      title = title,
      body = paste0(lead(r), " ", tail_fun(r, n))
    )
  }
  steps[[2]] <- axis_step("valence", "Where the charts sound happiest",
    function(r) paste0(b(r$name[1]), " leads at ", pct(r$valence[1]), ", ahead of ", names_list(r$name[2:3]), "."),
    function(r, n) paste0("The moodiest charts are in ", b(r$name[n]), " (", pct(r$valence[n]), "). The world averages ", pct(p$dna$valence), "."))
  steps[[3]] <- axis_step("danceability", "Who dances the most",
    function(r) paste0(names_list(r$name[1:3]), " top the dance floor, all above ", pct(r$danceability[3]), "."),
    function(r, n) paste0(b(r$name[n]), " dances least (", pct(r$danceability[n]), ")."))
  steps[[4]] <- axis_step("energy", "The energy map",
    function(r) paste0(b(r$name[1]), " plays the most intense songs (", pct(r$energy[1]), " energy)."),
    function(r, n) paste0("The calmest charts: ", names_list(r$name[n:(n - 1)]), "."))
  steps[[5]] <- axis_step("speechiness", "Where rap rules",
    function(r) paste0("Spoken words fill the charts of ", names_list(r$name[1:3]), "."),
    function(r, n) paste0("In ", b(r$name[n]), " the songs are sung, not spoken (", pct(r$speechiness[n]), " speechiness)."))
  steps[[6]] <- axis_step("acousticness", "Unplugged",
    function(r) paste0(b(r$name[1]), " has the most acoustic charts (", pct(r$acousticness[1]), "), then ", names_list(r$name[2:3]), "."),
    function(r, n) paste0("The most electronic: ", b(r$name[n]), "."))
  lt <- cp[!is.na(cp$local_tracks) & cp$tracks >= 10, ]
  if (nrow(lt) >= 3) {
    steps[[7]] <- axis_step("local_tracks", "Local heroes",
      function(r) paste0("In ", b(r$name[1]), ", ", pct(r$local_tracks[1]), " of the songs on the chart charted in no other country."),
      function(r, n) paste0("In ", b(r$name[n]), " only ", pct(r$local_tracks[n]), ": its chart moves with the world."))
  }
  steps
}
