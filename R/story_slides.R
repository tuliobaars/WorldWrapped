# The Wrapped deck: one builder per card. Each builder takes the period data `p` (from
# ww_build_period()) and returns list(id, title, tag) or NULL when the data cannot support the card,
# so the deck adapts to the period and the dataset. Every sentence is computed from `p` (LUM-P-03).
# Register new cards in WW_STORY_CARDS (order = deck order). Function definitions only.

st_delay <- function(x) sprintf("--d:%.2fs;", x)

st_reveal <- function(tag, delay) {
  tag$attribs$class <- paste(c(tag$attribs$class, "st-reveal"), collapse = " ")
  tag$attribs$style <- paste0(tag$attribs$style %||% "", st_delay(delay))
  tag
}

st_tag <- function(text) htmltools::tags$span(class = "st-tag st-reveal", style = st_delay(0), text)
st_title <- function(text, delay = 0.15, size = "lg") st_reveal(htmltools::tags$h3(class = paste0("st-title st-title--", size), ww_inline(text)), delay)
st_text <- function(..., delay = 0.45, class = NULL) st_reveal(htmltools::tags$p(class = paste(c("st-text", class), collapse = " "), ww_inline(...)), delay)

st_count <- function(value, decimals = 0, prefix = "", suffix = "", delay = 0.3, plain = FALSE, from = NULL) {
  shown <- if (plain) as.character(value) else if (decimals == 0) fmt_int(value) else formatC(value, format = "f", digits = decimals)
  htmltools::tags$span(class = "ww-count", `data-target` = value, `data-decimals` = decimals, `data-prefix` = prefix,
                       `data-suffix` = suffix, `data-delay` = delay, `data-plain` = if (plain) "1", `data-from` = from,
                       paste0(prefix, shown, suffix))
}

st_big <- function(value, unit = NULL, delay = 0.3, ...) {
  st_reveal(htmltools::tags$div(class = "st-big", ww_inline(st_count(value, delay = delay + 0.2, ...),
                                if (!is.null(unit)) htmltools::tags$span(class = "st-unit", unit))), delay)
}

st_bar <- function(label, value_txt, width_pct, delay) {
  st_reveal(htmltools::tags$div(
    class = "st-bar",
    htmltools::tags$div(class = "st-bar-label", htmltools::tags$span(label), htmltools::tags$b(value_txt)),
    htmltools::tags$div(class = "st-bar-track",
                        htmltools::tags$i(style = sprintf("--w:%.1f%%;--d:%.2fs;", max(width_pct, 2), delay + 0.2)))
  ), delay)
}

st_duo <- function(a, b) htmltools::tags$div(class = "st-duo", a, b)

st_duo_card <- function(side, code, name, value, suffix, label, delay) {
  htmltools::tags$div(
    class = paste("st-duo-card", side), style = st_delay(delay),
    htmltools::tags$div(class = "st-flag", `aria-hidden` = "true", country_flag(code)),
    htmltools::tags$div(class = "st-duo-name", name),
    htmltools::tags$div(class = "st-duo-num", if (is.character(value)) value else st_count(value, suffix = suffix, delay = delay + 0.4)),
    htmltools::tags$div(class = "st-duo-label", label)
  )
}

st_track_line <- function(tr, delay = 0.5) {
  st_reveal(htmltools::tags$div(class = "st-track", ww_cover(tr$name, tr$artists, "sm", tr$album_cover_url, tr$sid),
                                htmltools::tags$div(htmltools::tags$b(tr$name), htmltools::tags$span(tr$artists)),
                                ww_play_btn(tr, "sm")), delay)
}

mkt_name <- function(code) market_info(code)$name

# ---- the cards ------------------------------------------------------------------------------------

card_intro <- function(p) {
  ov <- p$overview
  list(id = "intro", title = "The planet pressed play", tag = htmltools::tagList(
    st_tag(paste0("WORLDWRAPPED \u00b7 ", toupper(p$period$label))),
    st_title(htmltools::tagList("The planet ", htmltools::tags$em("pressed play."))),
    st_big(ov$n_markets, " countries"),
    st_text("charted Spotify\u2019s daily Top 50 for ", fmt_int(ov$n_days), " days.", delay = 0.45),
    st_reveal(htmltools::tags$div(
      class = "st-pills",
      htmltools::tags$div(htmltools::tags$b(st_count(ov$n_tracks, delay = 0.8)), htmltools::tags$span("songs")),
      htmltools::tags$div(htmltools::tags$b(st_count(ov$n_artists, delay = 0.9)), htmltools::tags$span("artists")),
      htmltools::tags$div(htmltools::tags$b(st_count(round(ov$n_entries / 1e6, 1), decimals = 1, suffix = "M", delay = 1)), htmltools::tags$span("chart entries"))
    ), 0.6),
    st_reveal(htmltools::tags$div(class = "st-eq", `aria-hidden` = "true", lapply(1:9, function(i) htmltools::tags$span())), 0.8)
  ))
}

card_anthem <- function(p) {
  tr <- p$tracks[1, ]
  list(id = "anthem", title = "The anthem", tag = htmltools::tagList(
    st_tag("THE UNDISPUTED ANTHEM"),
    htmltools::tags$div(class = "st-vinyl-wrap", ww_play_btn(tr, "lg", "st-vinyl-play", inner = htmltools::tags$div(class = "st-vinyl",
      htmltools::tags$div(class = "st-vinyl-label", ww_cover(tr$name, tr$artists, "xl", tr$album_cover_url, tr$sid))))),
    st_title(tr$name, 0.5, "md"),
    st_text(tr$artists, delay = 0.62, class = "st-strong"),
    st_text("On the charts of ", st_count(tr$markets, delay = 0.9), " of ", p$overview$n_markets,
            " countries, and #1 in ", tr$number_one_markets, ". ", fmt_int(tr$points), " chart points.", delay = 0.78)
  ))
}

card_podium <- function(p) {
  if (nrow(p$tracks) < 5) return(NULL)
  top <- p$tracks[2:5, ]
  list(id = "podium", title = "The podium", tag = htmltools::tagList(
    st_tag("THE REST OF THE PODIUM"),
    st_title("Four more songs the world could not skip.", 0.15, "md"),
    htmltools::tags$ol(class = "st-podium", start = 2, lapply(seq_len(nrow(top)), function(i) {
      tr <- top[i, ]
      st_reveal(htmltools::tags$li(
        htmltools::tags$span(class = "st-rank", i + 1),
        ww_cover(tr$name, tr$artists, "sm", tr$album_cover_url, tr$sid),
        htmltools::tags$div(htmltools::tags$b(tr$name), htmltools::tags$span(tr$artists)),
        ww_play_btn(tr, "sm"),
        htmltools::tags$em(tr$markets, htmltools::tags$small(" countries"))
      ), 0.35 + 0.15 * i)
    })),
    st_text("Ranked by chart points: 50 a day at #1, down to 1 at #50, in every country.", delay = 1.1, class = "st-small")
  ))
}

card_artists <- function(p) {
  ta <- utils::head(p$artists, 5)
  if (nrow(ta) < 3) return(NULL)
  mx <- max(ta$points)
  list(id = "artists", title = "Names on repeat", tag = htmltools::tagList(
    st_tag("THE NAMES ON REPEAT"),
    st_title(htmltools::tagList(ta$artist[1], " owned the charts."), 0.15, "md"),
    st_text("Reached ", ta$markets[1], " countries with ", ta$tracks[1], " songs.", delay = 0.3),
    htmltools::tags$div(class = "st-bars", lapply(seq_len(nrow(ta)), function(i) {
      st_bar(paste0(i, ". ", ta$artist[i]), paste0(fmt_int(ta$points[i] / 1000), "k"), 100 * ta$points[i] / mx, 0.4 + 0.13 * i)
    })),
    st_text("Chart points across all countries (collaborations count for every artist).", delay = 1.3, class = "st-small")
  ))
}

card_number_ones <- function(p) {
  f <- p$facts$number_ones
  if (is.null(f) || f$markets < 2) return(NULL)
  tr <- p$tracks[p$tracks$id == f$id, ]
  list(id = "number_ones", title = "Number one, everywhere", tag = htmltools::tagList(
    st_tag("NUMBER ONE, EVERYWHERE"),
    st_title("No song topped more charts.", 0.15, "md"),
    st_big(f$markets, " countries", 0.3),
    st_text("where ", htmltools::tags$b(tr$name), " by ", tr$artists, " reached #1.", delay = 0.5),
    st_track_line(tr, 0.7)
  ))
}

card_reign <- function(p) {
  f <- p$facts$reign
  if (is.null(f) || f$days < 3) return(NULL)
  tr <- p$tracks[p$tracks$id == f$id, ]
  share <- f$days / p$overview$n_days
  list(id = "reign", title = "The longest reign", tag = htmltools::tagList(
    st_tag("THE LONGEST REIGN"),
    st_title(htmltools::tagList(tr$name, " ruled ", mkt_name(f$country), "."), 0.15, "md"),
    st_reveal(htmltools::tags$div(class = "st-ring", style = sprintf("--t:%d;", round(100 * share)),
                                  htmltools::tags$div(class = "st-ring-val", st_count(f$days, delay = 0.4),
                                                      htmltools::tags$small("days at #1"))), 0.3),
    st_text(tr$artists, " held ", mkt_name(f$country), "\u2019s #1 spot on ", fmt_pct(share),
            " of the ", fmt_int(p$overview$n_days), " chart days.", delay = 0.6)
  ))
}

card_heartbeat <- function(p) {
  bpm <- round(p$dna$tempo)
  if (!is.finite(bpm) || bpm <= 0) return(NULL)
  vibe <- if (bpm < 100) "a slow-burn groove" else if (bpm < 125) "a steady, danceable groove" else "pure adrenaline"
  list(id = "heartbeat", title = "The world\u2019s heartbeat", tag = htmltools::tagList(
    st_tag("THE WORLD\u2019S HEARTBEAT"),
    st_title("The planet\u2019s playlist beats at", 0.15, "md"),
    htmltools::tags$div(class = "st-heart", style = sprintf("--beat:%.3fs;", 60 / bpm),
                        htmltools::tags$div(class = "st-heart-num", st_count(bpm), htmltools::tags$small("BPM"))),
    st_text("That\u2019s ", vibe, ": the average tempo of every chart entry.", delay = 0.6)
  ))
}

card_vibe <- function(p) {
  d <- p$dna
  dance <- round(d$danceability * 100)
  list(id = "vibe", title = "Vibe check", tag = htmltools::tagList(
    st_tag("GLOBAL VIBE CHECK"),
    st_title(htmltools::tagList("The world wanted to ", htmltools::tags$em("dance.")), 0.15, "md"),
    st_reveal(htmltools::tags$div(class = "st-ring", style = sprintf("--t:%d;", dance),
                                  htmltools::tags$div(class = "st-ring-val", st_count(dance, suffix = "%", delay = 0.3),
                                                      htmltools::tags$small("danceable"))), 0.3),
    st_bar("Energy", fmt_pct(d$energy), d$energy * 100, 0.7),
    st_bar("Happiness", fmt_pct(d$valence), d$valence * 100, 0.85),
    st_bar("Acousticness", fmt_pct(d$acousticness), d$acousticness * 100, 1.0)
  ))
}

markets_only <- function(p) p$profiles[p$profiles$country != WW_GLOBAL & p$profiles$days >= 7, ]

card_mood <- function(p) {
  cp <- markets_only(p)
  cp <- cp[!is.na(cp$valence), ]
  if (nrow(cp) < 2) return(NULL)
  hi <- cp[which.max(cp$valence), ]
  lo <- cp[which.min(cp$valence), ]
  list(id = "mood", title = "Mood swings", tag = htmltools::tagList(
    st_tag("MOOD SWINGS"),
    st_title("Same planet, very different feelings.", 0.15, "md"),
    st_duo(st_duo_card("left", hi$country, hi$name, round(hi$valence * 100), "%", "happiest-sounding charts", 0.4),
           st_duo_card("right", lo$country, lo$name, round(lo$valence * 100), "%", "moodiest charts", 0.6)),
    st_text("Happiness is Spotify\u2019s valence score: how positive a song sounds.", delay = 1.1, class = "st-small")
  ))
}

card_local <- function(p) {
  ls <- markets_only(p)
  ls <- ls[!is.na(ls$local_tracks) & ls$tracks >= 10, ]
  if (nrow(ls) < 2 || max(ls$local_tracks) <= min(ls$local_tracks)) return(NULL)
  a <- ls[which.max(ls$local_tracks), ]
  b <- ls[which.min(ls$local_tracks), ]
  list(id = "local", title = "Local heroes", tag = htmltools::tagList(
    st_tag("LOCAL HEROES"),
    st_title("Some countries march to their own beat.", 0.15, "md"),
    st_duo(st_duo_card("left", a$country, a$name, round(a$local_tracks * 100), "%", "of its songs chart nowhere else", 0.4),
           st_duo_card("right", b$country, b$name, round(b$local_tracks * 100), "%", "local-only: most in sync with the world", 0.6))
  ))
}

card_climber <- function(p) {
  mo <- p$momentum
  if (!nrow(mo) || !isTRUE(mo$improvement[1] > 0)) return(NULL)
  m <- mo[1, ]
  list(id = "climber", title = "Biggest climber", tag = htmltools::tagList(
    st_tag("BIGGEST CLIMBER"),
    st_reveal(htmltools::tags$div(class = "st-climb", `aria-hidden` = "true", ww_icon("up", 56)), 0.2),
    st_title(m$name, 0.4, "md"),
    st_text(m$artists, delay = 0.55, class = "st-strong"),
    st_big(round(m$improvement, 1), " places", 0.7, decimals = 1, prefix = "+"),
    st_text("Average rank went from #", round(m$rank_early), " in the first half of the period to #",
            round(m$rank_late), " in the second.", delay = 0.9)
  ))
}

card_explicit <- function(p) {
  ov <- p$overview
  cp <- markets_only(p)
  if (!is.finite(ov$explicit) || nrow(cp) < 2) return(NULL)
  hi <- cp[which.max(cp$explicit), ]
  lo <- cp[which.min(cp$explicit), ]
  title <- if (abs(ov$explicit - 1 / 3) <= 0.04) {
    "One chart entry in three came with a warning label."
  } else {
    paste0(fmt_pct(ov$explicit), " of chart entries came with a warning label.")
  }
  list(id = "explicit", title = "Parental advisory", tag = htmltools::tagList(
    st_tag("PARENTAL ADVISORY"),
    st_title(title, 0.15, "md"),
    st_big(round(ov$explicit * 100), "% explicit", 0.3),
    st_duo(st_duo_card("left", hi$country, hi$name, round(hi$explicit * 100), "%", "most explicit charts", 0.5),
           st_duo_card("right", lo$country, lo$name, round(lo$explicit * 100), "%", "cleanest charts", 0.7))
  ))
}

card_minutes <- function(p) {
  ov <- p$overview
  cp <- markets_only(p)
  if (!is.finite(ov$duration_s) || nrow(cp) < 2) return(NULL)
  lo <- cp[which.min(cp$duration_s), ]
  hi <- cp[which.max(cp$duration_s), ]
  list(id = "minutes", title = "Three minutes", tag = htmltools::tagList(
    st_tag("THE LENGTH OF A HIT"),
    st_title(htmltools::tagList("The average hit lasts ", htmltools::tags$em(fmt_dur(ov$duration_s)), "."), 0.15, "md"),
    st_reveal(htmltools::tags$div(class = "st-clock", `aria-hidden` = "true",
                                  htmltools::tags$i(style = sprintf("--a:%.1fdeg;", 360 * (ov$duration_s %% 60) / 60))), 0.3),
    st_duo(st_duo_card("left", lo$country, lo$name, fmt_dur(lo$duration_s), "", "shortest songs on average", 0.5),
           st_duo_card("right", hi$country, hi$name, fmt_dur(hi$duration_s), "", "longest songs on average", 0.7))
  ))
}

card_key <- function(p) {
  ov <- p$overview
  if (!is.finite(ov$major)) return(NULL)
  major <- round(ov$major * 100)
  list(id = "key", title = "The key of the world", tag = htmltools::tagList(
    st_tag("THE KEY OF THE WORLD"),
    st_title(htmltools::tagList("The planet hums in ", htmltools::tags$em(ov$top_key), "."), 0.15, "md"),
    st_text("The most common key, in ", fmt_pct(ov$top_key_share), " of chart entries.", delay = 0.3),
    st_reveal(htmltools::tags$div(class = "st-ring", style = sprintf("--t:%d;", major),
                                  htmltools::tags$div(class = "st-ring-val", st_count(major, suffix = "%", delay = 0.5),
                                                      htmltools::tags$small("in a major key"))), 0.45),
    st_text(if (major >= 50) "Bright major keys still beat minor ones, but only just." else "Minor keys won: the charts leaned melancholy.", delay = 0.7)
  ))
}

card_throwback <- function(p) {
  f <- p$facts$oldest
  if (is.null(f) || !is.finite(p$overview$throwback)) return(NULL)
  tr <- p$tracks[p$tracks$id == f$id, ]
  list(id = "throwback", title = "Throwbacks", tag = htmltools::tagList(
    st_tag("OLD SONGS, NEW PLAYS"),
    st_title(htmltools::tagList(fmt_pct(p$overview$throwback), " of chart entries were at least five years old."), 0.15, "md"),
    st_big(f$year, NULL, 0.35, plain = TRUE, from = as.integer(format(p$period$to, "%Y"))),
    st_text("The oldest regular on the charts: ", htmltools::tags$b(tr$name), " by ", tr$artists,
            ", in ", tr$markets, " countries.", delay = 0.55),
    st_track_line(tr, 0.75)
  ))
}

card_december <- function(p) {
  f <- p$facts$peak_happy
  if (is.null(f)) return(NULL)
  tr <- p$tracks[p$tracks$id == f$id, ]
  december <- format(f$date, "%m") == "12"
  list(id = "december", title = if (december) "The December effect" else "The happiest day", tag = htmltools::tagList(
    st_tag(if (december) "THE DECEMBER EFFECT" else "THE HAPPIEST DAY"),
    st_title(htmltools::tagList("The world was happiest on ", htmltools::tags$em(fmt_date(f$date)), "."), 0.15, "md"),
    st_big(round(f$valence * 100), "% happy", 0.3),
    st_text("That day, ", htmltools::tags$b(tr$name), " by ", tr$artists, " charted in ", f$markets, " countries.", delay = 0.55),
    st_track_line(tr, 0.75),
    if (!is.null(p$facts$low_happy)) st_text("The gloomiest day: ", fmt_date(p$facts$low_happy$date), " (",
                                             fmt_pct(p$facts$low_happy$valence), ").", delay = 0.95, class = "st-small")
  ))
}

# "None of the 71 ordinary windows moved as much." / "Only 2 of 71 ..."
ww_placebo_words <- function(p, n) {
  k <- max(0, round(p * (n + 1) - 1))
  if (k == 0) paste0("None of the ", n, " ordinary windows moved as much.") else paste0("Only ", k, " of ", n, " ordinary windows moved as much.")
}

card_news_effect <- function(p) {
  f <- p$facts$news_effect
  if (is.null(f)) return(NULL)
  m <- WW_EVENT_METRICS[WW_EVENT_METRICS$key == f$metric, ]
  is_bpm <- f$metric == "tempo"
  size <- if (is_bpm) round(abs(f$effect), 1) else round(abs(f$effect) * 100, 1)
  codes <- if (isTRUE(f$worldwide)) character() else ww_event_markets(f$places, WW_MARKETS$code)
  nm <- market_info(codes)$name
  whose <- if (isTRUE(f$worldwide)) "The world\u2019s charts" else if (length(nm) == 1) paste0(nm, if (grepl("s$", nm)) "\u2019" else "\u2019s", " charts") else
    if (length(nm) <= 3) paste0("The charts of ", paste(nm, collapse = " and ")) else paste0("The charts of ", length(nm), " countries")
  moved <- if (f$metric == "debuts") { if (f$effect > 0) "took in more new songs" else "took in fewer new songs" } else
    paste("got", if (f$effect > 0) m$up else m$down)
  list(id = "news_effect", title = "The news effect", tag = htmltools::tagList(
    st_tag("THE NEWS EFFECT"),
    st_text(htmltools::tags$b(f$name), delay = 0.1, class = "st-strong"),
    st_title(htmltools::tagList(whose, " ", htmltools::tags$em(moved), "."), 0.2, "md"),
    st_big(size, if (is_bpm) " BPM" else " points", 0.3, decimals = 1, prefix = if (f$effect > 0) "+" else "\u2212"),
    st_text(m$label, if (is_bpm) "" else " (0\u2013100)", ", compared with the 28 days before", if (isTRUE(f$worldwide)) "" else
      " and with every other country", ". ", ww_placebo_words(f$p_family, f$n_placebo), delay = 0.5),
    if (!is.null(f$riser)) st_text("The song that rose most with it:", delay = 0.6, class = "st-small"),
    if (!is.null(f$riser)) st_track_line(list(name = f$riser$name, artists = f$riser$artists, album_cover_url = NA_character_), 0.65),
    st_text("A coincidence in time, not proof of cause. Test your own events in the Events lab.", delay = 0.8, class = "st-small")
  ))
}

card_outro <- function(p) {
  links <- c("At a glance" = "overview", "The journey" = "journey", "Events lab" = "events", "Countries" = "markets")
  list(id = "outro", title = "Your turn", tag = htmltools::tagList(
    st_tag("EXPLORE THE DATA"),
    st_title(htmltools::tagList("Your turn to ", htmltools::tags$em("dig deeper.")), 0.15),
    st_text("Every chapter below follows the period you pick.", delay = 0.3),
    htmltools::tags$div(class = "st-cta", lapply(seq_along(links), function(i) {
      st_reveal(htmltools::tags$a(class = "ww-btn is-white", href = paste0("#", links[[i]]), `data-action` = "goto",
                                  htmltools::tags$span(names(links)[i]), htmltools::tags$span(class = "ww-btn-trail", ww_icon("arrow", 16))),
                0.45 + 0.12 * i)
    }))
  ))
}

WW_STORY_CARDS <- list(
  card_intro, card_anthem, card_podium, card_artists, card_number_ones, card_reign, card_heartbeat,
  card_vibe, card_mood, card_local, card_climber, card_explicit, card_minutes, card_key, card_throwback,
  card_december, card_news_effect, card_outro
)

# Build the deck of one period: a list of cards (id, title, tag, accent).
ww_story_cards <- function(p, cards = WW_STORY_CARDS) {
  out <- lapply(cards, function(f) tryCatch(f(p), error = function(e) {
    warning("WorldWrapped: story card skipped (", conditionMessage(e), ")", call. = FALSE)
    NULL
  }))
  out <- Filter(Negate(is.null), out)
  lapply(out, function(card) {
    card$accent <- WW_SLIDE_ACCENTS[[card$id]] %||% "#2997ff"
    card
  })
}
