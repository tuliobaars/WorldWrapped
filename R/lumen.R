# Lumen components for WorldWrapped, in R (htmltools). They follow the anatomy of the taiga Lumen
# styleguide (taiga/inst/guides/lumen/STYLEGUIDE.md, section 7) and are styled by
# inst/app/www/css/worldwrapped.css under the root class `.ww`. Function definitions only.

# ---- formatting -------------------------------------------------------------------------------

fmt_int <- function(x) format(round(x), big.mark = ",", scientific = FALSE, trim = TRUE)
fmt_pct <- function(x, digits = 0) paste0(formatC(100 * x, format = "f", digits = digits), "%")
fmt_dur <- function(seconds) sprintf("%d:%02d", as.integer(seconds %/% 60), as.integer(round(seconds %% 60)))
fmt_date <- function(d) paste(as.integer(format(d, "%d")), format(d, "%B %Y"))
esc <- function(x) htmltools::htmlEscape(x)

# Domain palettes (LUM-V-05: domain colours live in code, not in the UI token sheet). Every colour
# reaches 3:1 against both the cinema canvas (#000) and the paper card (#fffefb); see the tests.
WW_FEATURE_META <- data.frame(
  key = c("danceability", "energy", "valence", "acousticness", "speechiness", "tempo"),
  label = c("Danceability", "Energy", "Happiness", "Acousticness", "Speechiness", "Tempo"),
  short = c("Dance", "Energy", "Happy", "Acoustic", "Speech", "Tempo"),
  colour = c("#bf5af2", "#e8590c", "#ff375f", "#0f9b8e", "#5e5ce6", "#a2845e"),
  low = c("stiller", "calmer", "moodier", "more electronic", "more sung", "slower"),
  high = c("more danceable", "more energetic", "happier", "more acoustic", "more spoken", "faster"),
  help = c(
    "How suitable a track is for dancing, from tempo, rhythm stability and beat strength (0-100%).",
    "Perceived intensity and activity: fast, loud and noisy tracks score high (0-100%).",
    "Spotify's valence: how positive a track sounds. Cheerful and euphoric tracks score high (0-100%).",
    "Confidence that a track is acoustic rather than electronic (0-100%).",
    "Presence of spoken words: rap and spoken-word tracks score high (0-100%).",
    "Beats per minute."
  ),
  stringsAsFactors = FALSE
)

# Story card accents: a Wrapped deck is loud by design, so each card owns a colour (on the
# always-dark stage). Kept as a constant so slide modules stay data, not style.
WW_SLIDE_ACCENTS <- c(
  intro = "#2997ff", anthem = "#bf5af2", podium = "#5e5ce6", artists = "#ff375f", number_ones = "#ff9f0a",
  reign = "#ffd60a", heartbeat = "#ff6b3d", vibe = "#64d2ff", mood = "#ffd60a", local = "#ff9f0a",
  climber = "#30d158", explicit = "#ff375f", minutes = "#64d2ff", key = "#bf5af2", throwback = "#ffb340",
  december = "#ff453a", news_effect = "#5e5ce6", outro = "#2997ff"
)

# Generative cover art: a stable gradient per song, so no image is fetched from the network
# (DLV-02). The index selects one of the --ww-cv-* gradients of the token sheet.
ww_cover_index <- function(name, artists = "", n = 8L) {
  vapply(paste(name, artists), function(s) {
    h <- 7
    for (cp in utf8ToInt(enc2utf8(s))) h <- (h * 31 + cp) %% 4294967291
    as.integer(h %% n)
  }, integer(1), USE.NAMES = FALSE)
}

ww_initial <- function(name) {
  ch <- substr(gsub("^[^[:alnum:]]+", "", name), 1, 1)
  ifelse(nzchar(ch), toupper(ch), "\u266a")
}

ww_cover <- function(name, artists = "", size = "md", url = NA_character_, sid = NA_character_) {
  cls <- paste0("ww-cover ww-cover--", size, " ww-cv-", ww_cover_index(name, artists))
  htmltools::tags$span(
    class = cls, `aria-hidden` = "true",
    `data-sid` = if (length(sid) == 1 && !is.na(sid) && grepl("^[0-9A-Za-z]{22}$", sid)) sid,   # the stored cover is added in the browser
    htmltools::tags$b(ww_initial(name)),
    if (length(url) == 1 && !is.na(url) && nzchar(url)) {
      htmltools::tags$img(src = url, alt = "", loading = "lazy", referrerpolicy = "no-referrer",
                          onerror = "this.remove()")
    }
  )
}

# ---- icons (inline SVG, stroke = currentColor; no icon font or CDN) ---------------------------

WW_ICONS <- list(
  play = '<path d="M7 4.5v15l13-7.5z" fill="currentColor" stroke="none"/>',
  sound = '<path d="M4 9.5h3.5L12 5.5v13l-4.5-4H4z" fill="currentColor" stroke="none"/><path d="M15.5 9a4 4 0 0 1 0 6M18 6.5a7.5 7.5 0 0 1 0 11"/>',
  mute = '<path d="M4 9.5h3.5L12 5.5v13l-4.5-4H4z" fill="currentColor" stroke="none"/><path d="M16 9.5l5 5M21 9.5l-5 5"/>',
  pause = '<path d="M7 4h3.5v16H7zM13.5 4H17v16h-3.5z" fill="currentColor" stroke="none"/>',
  prev = '<path d="M15 5l-7 7 7 7"/>',
  `next` = '<path d="M9 5l7 7-7 7"/>',
  expand = '<path d="M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5"/>',
  close = '<path d="M6 6l12 12M18 6L6 18"/>',
  theme = '<circle cx="12" cy="12" r="8.5"/><path d="M12 3.5a8.5 8.5 0 0 1 0 17z" fill="currentColor" stroke="none"/>',
  share = '<path d="M12 3v12M7 8l5-5 5 5M5 13v6a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-6"/>',
  search = '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4.5 4.5"/>',
  download = '<path d="M12 4v11M7 10l5 5 5-5M5 20h14"/>',
  print = '<path d="M7 9V4h10v5M7 17H5a1 1 0 0 1-1-1v-6a1 1 0 0 1 1-1h14a1 1 0 0 1 1 1v6a1 1 0 0 1-1 1h-2M7 14h10v6H7z"/>',
  arrow = '<path d="M5 12h14M13 6l6 6-6 6"/>',
  up = '<path d="M12 19V5M6 11l6-6 6 6"/>',
  globe = '<circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17M12 3.5c2.5 2.6 3.6 5.4 3.6 8.5s-1.1 5.9-3.6 8.5c-2.5-2.6-3.6-5.4-3.6-8.5s1.1-5.9 3.6-8.5z"/>',
  plus = '<path d="M12 5v14M5 12h14"/>',
  check = '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
  lock = '<rect x="5" y="11" width="14" height="9" rx="2"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>',
  flask = '<path d="M9 3h6M10 3v6l-5.5 9.5A1.7 1.7 0 0 0 6 21h12a1.7 1.7 0 0 0 1.5-2.5L14 9V3"/><path d="M7.5 15h9"/>',
  spark = '<path d="M12 3l2.2 6.3L20.5 12l-6.3 2.2L12 21l-2.2-6.8L3.5 12l6.3-2.7z" fill="currentColor" stroke="none"/>'
)

ww_icon <- function(name, size = 16, label = NULL) {
  body <- WW_ICONS[[name]]
  if (is.null(body)) stop("unknown icon: ", name, call. = FALSE)
  htmltools::HTML(sprintf(
    '<svg class="ww-i" width="%d" height="%d" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" %s>%s</svg>',
    size, size, if (is.null(label)) 'aria-hidden="true" focusable="false"' else sprintf('role="img" aria-label="%s"', esc(label)), body
  ))
}

# ---- building blocks ----------------------------------------------------------------------------

# A button that plays a song's 30-second preview (through Spotify's own embedded player, in the player
# dock), when the song's Spotify id is known. `vinyl` wraps the story deck's record in it.
ww_play_btn <- function(tr, size = "sm", class = NULL, inner = NULL) {
  sid <- tr$sid %||% NA_character_
  if (!length(sid) || is.na(sid) || !grepl("^[0-9A-Za-z]{22}$", sid)) return(inner)
  htmltools::tags$button(
    type = "button", class = paste(c("ww-play", paste0("is-", size), class), collapse = " "),
    `data-action` = "preview", `data-sid` = sid, `data-name` = tr$name, `data-artists` = tr$artists,
    `aria-label` = paste0("Play a preview of ", tr$name, " by ", tr$artists), title = "Play a 30-second preview",
    inner, htmltools::tags$span(class = "ww-play-icon", ww_icon("play", if (size == "lg") 28 else 14))
  )
}

# Inline content (text mixed with <b>, <em>, counters) joined without the line breaks htmltools
# puts between children, which would show up as stray spaces ("Korea ." instead of "Korea.").
ww_inline <- function(...) {
  render <- function(x) {
    if (is.null(x)) return("")
    if (inherits(x, "shiny.tag.list") || (is.list(x) && !inherits(x, "shiny.tag"))) return(paste0(vapply(x, render, ""), collapse = ""))
    if (inherits(x, "shiny.tag")) {
      x$children <- list(htmltools::HTML(render(x$children)))
      return(as.character(x))
    }
    if (inherits(x, "html")) return(as.character(x))
    paste0(esc(as.character(x)), collapse = "")
  }
  htmltools::HTML(render(list(...)))
}

# Gradient on the key words of a display line (LUM-V-06: never the whole line).
lm_grad <- function(...) htmltools::tags$span(class = "ww-grad", ...)

lm_kicker <- function(text, class = NULL) htmltools::tags$p(class = paste(c("ww-kicker", class), collapse = " "), text)

# Section head: kicker, display title, lede.
lm_head <- function(kicker, title, lede = NULL, id = NULL, align = "left") {
  htmltools::tags$header(
    class = paste0("ww-head ww-head--", align),
    lm_kicker(kicker),
    htmltools::tags$h2(class = "ww-title", id = id, ww_inline(title)),
    if (!is.null(lede)) htmltools::tags$p(class = "ww-lede", ww_inline(lede))
  )
}

# Buttons: pills (one shape per app, LUM-V-10). Variants: primary (accent fill + glow), ghost,
# white, plain. `action` is read by the front end (data-action).
lm_btn <- function(label, variant = "ghost", size = "md", icon = NULL, icon_after = NULL, action = NULL,
                   href = NULL, class = NULL, ...) {
  cls <- paste(c("ww-btn", paste0("is-", variant), if (size != "md") paste0("is-", size), class), collapse = " ")
  inner <- htmltools::tagList(
    if (!is.null(icon)) ww_icon(icon, if (size == "sm") 14 else 16),
    htmltools::tags$span(label),
    if (!is.null(icon_after)) htmltools::tags$span(class = "ww-btn-trail", ww_icon(icon_after, 16))
  )
  if (!is.null(href)) {
    htmltools::tags$a(class = cls, href = href, `data-action` = action, ..., inner)
  } else {
    htmltools::tags$button(type = "button", class = cls, `data-action` = action, ..., inner)
  }
}

lm_icon_btn <- function(icon, label, action = NULL, class = NULL, ...) {
  htmltools::tags$button(type = "button", class = paste(c("ww-icon-btn", class), collapse = " "),
                         `aria-label` = label, title = label, `data-action` = action, ..., ww_icon(icon, 18))
}

lm_chip <- function(label, variant = NULL, dot = FALSE, ...) {
  htmltools::tags$span(class = paste(c("ww-chip", if (!is.null(variant)) paste0("is-", variant)), collapse = " "), ...,
                       if (dot) htmltools::tags$i(class = "ww-dot"), label)
}

# Segmented control (LUM-C-06): a radiogroup of buttons; the front end moves aria-checked.
lm_seg <- function(name, choices, selected = NULL, label = NULL, class = NULL, size = "md") {
  if (is.null(names(choices))) names(choices) <- choices
  selected <- selected %||% unname(choices[1])
  htmltools::tags$div(
    class = paste(c("ww-seg", if (size != "md") paste0("is-", size), class), collapse = " "),
    role = "radiogroup", `aria-label` = label %||% name, `data-seg` = name,
    lapply(seq_along(choices), function(i) {
      on <- identical(unname(choices[i]), selected)
      htmltools::tags$button(type = "button", role = "radio", `aria-checked` = if (on) "true" else "false",
                             tabindex = if (on) "0" else "-1", `data-value` = unname(choices[i]), names(choices)[i])
    })
  )
}

# Native select, Lumen-styled (keyboard and screen readers for free).
lm_select <- function(name, choices, selected = NULL, label = NULL, groups = NULL) {
  opts <- if (is.null(groups)) {
    lapply(seq_along(choices), function(i) htmltools::tags$option(value = unname(choices[i]), selected = if (identical(unname(choices[i]), selected)) NA, names(choices)[i]))
  } else {
    lapply(unique(groups), function(g) {
      idx <- which(groups == g)
      htmltools::tags$optgroup(label = g, lapply(idx, function(i) htmltools::tags$option(value = unname(choices[i]), selected = if (identical(unname(choices[i]), selected)) NA, names(choices)[i])))
    })
  }
  htmltools::tags$label(class = "ww-select",
                        if (!is.null(label)) htmltools::tags$span(class = "ww-visually-hidden", label),
                        htmltools::tags$select(`data-select` = name, opts))
}

# Tile (big number + caption + mini chart slot) and card (solid surface with a head).
lm_tile <- function(label, ..., class = NULL, tile = NULL) {
  htmltools::tags$article(class = paste(c("ww-tile", class), collapse = " "), `data-tile` = tile,
                          htmltools::tags$p(class = "ww-label", label), ...)
}

lm_card <- function(..., title = NULL, kicker = NULL, aside = NULL, class = NULL, id = NULL) {
  htmltools::tags$article(
    class = paste(c("ww-card", class), collapse = " "), id = id,
    if (!is.null(title) || !is.null(kicker)) htmltools::tags$div(
      class = "ww-card-head",
      htmltools::tags$div(
        if (!is.null(kicker)) htmltools::tags$p(class = "ww-label", kicker),
        if (!is.null(title)) htmltools::tags$h3(class = "ww-card-title", title)
      ),
      aside
    ),
    ...
  )
}

# Number that counts up to its true value (LUM-P-02: it always ends on the real number; the
# markup carries the final value so print, no-JS and reduced motion show it directly).
ww_count <- function(value, decimals = 0, prefix = "", suffix = "", bind = NULL, format = NULL) {
  shown <- paste0(prefix, if (decimals == 0) fmt_int(value) else formatC(value, format = "f", digits = decimals, big.mark = ","), suffix)
  htmltools::tags$span(class = "ww-count", `data-target` = value, `data-decimals` = decimals,
                       `data-prefix` = prefix, `data-suffix` = suffix, `data-bind` = bind, `data-format` = format, shown)
}

# A value the front end keeps in sync with the selected period (data-bind = path in the period).
ww_bind <- function(path, value, format = "text") {
  htmltools::tags$span(`data-bind` = path, `data-format` = format, value)
}

`%||%` <- function(x, y) if (is.null(x) || length(x) == 0) y else x
