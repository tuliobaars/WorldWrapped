# Wrapped: the story deck on the home page. Every period gets its own deck (built in R from
# story_slides.R); the front end shows the deck of the selected period, plays it (autoplay with
# progress bars, pause, keyboard, full screen) and counts numbers up as each card enters.

# The song a card features: its first play button (the deck plays it while the card is on screen).
st_song <- function(tag) {
  if (inherits(tag, "shiny.tag")) {
    if (!is.null(tag$attribs$`data-sid`) && identical(tag$attribs$`data-action`, "preview")) {
      return(list(sid = tag$attribs$`data-sid`, name = tag$attribs$`data-name`, artists = tag$attribs$`data-artists`))
    }
    return(st_song(tag$children))
  }
  if (is.list(tag)) for (x in tag) { s <- st_song(x); if (!is.null(s)) return(s) }
  NULL
}

st_slide <- function(card, index, total) {
  song <- st_song(card$tag)
  htmltools::tags$article(
    class = "ww-slide", `data-index` = index - 1L, `data-card` = card$id,
    `data-sid` = song$sid, `data-name` = song$name, `data-artists` = song$artists,
    style = paste0("--accent:", card$accent, ";"),
    role = "group", `aria-roledescription` = "slide", `aria-label` = sprintf("%d of %d: %s", index, total, card$title),
    htmltools::tags$div(class = "st-bg", `aria-hidden` = "true",
                        htmltools::tags$span(class = "st-blob b1"), htmltools::tags$span(class = "st-blob b2"),
                        htmltools::tags$span(class = "st-blob b3")),
    htmltools::tags$div(class = "st-body", card$tag)
  )
}

mod_wrapped_story_ui <- function(id = "wrapped", bundle) {
  periods <- bundle$periods$id
  decks <- stats::setNames(lapply(periods, function(pid) ww_story_cards(bundle$data[[pid]])), periods)
  n_default <- length(decks[[bundle$default_period]])
  hidden_unless <- function(pid) if (pid != bundle$default_period) NA

  htmltools::tags$section(
    id = id, class = "ww-section ww-wrapped", `aria-labelledby` = paste0(id, "-title"),
    htmltools::tags$div(
      class = "ww-wrap ww-story-grid",
      htmltools::tags$div(
        class = "ww-story-side",
        lm_head("Wrapped", htmltools::tagList("The world\u2019s charts, in ",
                                              lm_grad(ww_bind("story.count", n_default), " cards.")),
                "Spotify Wrapped, for the planet. Each card is one finding from the daily charts of the period you pick.",
                id = paste0(id, "-title")),
        lapply(periods, function(pid) {
          cards <- decks[[pid]]
          htmltools::tags$ol(
            class = "ww-deck-index", `data-period` = pid, hidden = hidden_unless(pid),
            lapply(seq_along(cards), function(i) {
              htmltools::tags$li(htmltools::tags$button(
                type = "button", `data-goto` = i - 1L, style = paste0("--accent:", cards[[i]]$accent, ";"),
                htmltools::tags$span(class = "ww-deck-num", sprintf("%02d", i)),
                htmltools::tags$span(class = "ww-deck-title", cards[[i]]$title)
              ))
            })
          )
        }),
        htmltools::tags$p(class = "ww-keys", ww_inline(
          htmltools::tags$kbd("\u2190"), " ", htmltools::tags$kbd("\u2192"), " browse \u00b7 ",
          htmltools::tags$kbd("P"), " pause \u00b7 ", htmltools::tags$kbd("M"), " sound \u00b7 ", htmltools::tags$kbd("F"), " full screen"
        ))
      ),
      htmltools::tags$div(
        class = "ww-stage-col",
        htmltools::tags$div(
          class = "ww-stage is-autoplay", `data-theme` = "dark", tabindex = "0", role = "region",
          `aria-roledescription` = "carousel", `aria-label` = "WorldWrapped story cards",
          htmltools::tags$div(class = "ww-stage-progress", `aria-hidden` = "true"),
          # the default period's deck is live; the others wait in inert templates (no layout, no style)
          lapply(periods, function(pid) {
            cards <- decks[[pid]]
            deck <- htmltools::tags$div(class = "ww-deck", `data-period` = pid, `aria-live` = "polite",
                                        lapply(seq_along(cards), function(i) st_slide(cards[[i]], i, length(cards))))
            if (pid == bundle$default_period) deck else htmltools::tags$template(`data-deck` = pid, deck)
          }),
          htmltools::tags$div(
            class = "ww-stage-controls",
            lm_icon_btn("prev", "Previous card", action = "story-prev"),
            lm_icon_btn("pause", "Pause autoplay", action = "story-pause", class = "ww-story-pause"),
            lm_icon_btn("next", "Next card", action = "story-next"),
            lm_icon_btn("sound", "Sound on: mute the previews", action = "sound-toggle", class = "ww-sound-btn"),
            htmltools::tags$span(class = "ww-stage-count", `aria-hidden` = "true", "1 / ", n_default),
            lm_icon_btn("expand", "Full screen", action = "story-full")
          )
        ),
        htmltools::tags$p(class = "ww-caption", "Autoplay pauses while the deck is off screen.")
      )
    )
  )
}
