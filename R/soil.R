# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/soil.R
# =============================================================================
# Edit a single soil profile inside a DSSAT SOIL.SOL file.
#
# Two edit modes:
#   scalar : whole-profile parameters on a one-row block
#            (e.g. SLPF fertility factor, SALB albedo, SLDR, U, SWCON)
#   scale  : multiply every layer value of a depth-resolved property
#            (e.g. SDUL, SLLL, SBDM) by a factor
# Only the profile matched by soil id is touched.

.soil_profile_range <- function(lines, soil_id) {
  start <- which(startsWith(lines, "*") & grepl(soil_id, lines, fixed = TRUE))
  if (length(start) == 0L) stop(sprintf("Soil id '%s' not found", soil_id))
  start <- start[1]
  nxt <- which(startsWith(lines, "*")); nxt <- nxt[nxt > start]
  end <- if (length(nxt)) nxt[1] - 1L else length(lines)
  c(start, end)
}

# Sections within the profile: each = header line index + its data-row indices.
.soil_sections <- function(lines, rng) {
  sections <- list(); i <- rng[1]
  while (i <= rng[2]) {
    if (startsWith(trimws(lines[i]), "@")) {
      hidx <- i; rows <- integer(0); j <- i + 1L
      while (j <= rng[2]) {
        sj <- trimws(lines[j])
        if (!nzchar(sj) || startsWith(sj, "@") || startsWith(sj, "*")) break
        rows <- c(rows, j); j <- j + 1L
      }
      sections[[length(sections) + 1L]] <- list(header = hidx, rows = rows)
      i <- j
    } else {
      i <- i + 1L
    }
  }
  sections
}

.find_soil_section <- function(lines, sections, column, multi_row) {
  for (sec in sections) {
    if (column %in% header_names(lines[sec$header])) {
      if (is.na(multi_row) || (multi_row == (length(sec$rows) > 1L))) return(sec)
    }
  }
  stop(sprintf("Column '%s' not found in soil profile", column))
}

# updates: named list column -> value; modes: named list column -> "scalar"|"scale"
edit_soil <- function(path, soil_id, updates, modes = list()) {
  lines <- readLines(path, warn = FALSE)
  rng <- .soil_profile_range(lines, soil_id)
  sections <- .soil_sections(lines, rng)

  for (col in names(updates)) {
    mode <- if (!is.null(modes[[col]])) modes[[col]] else "scalar"
    if (mode == "scale") {
      sec <- .find_soil_section(lines, sections, col, multi_row = TRUE)
      header_line <- lines[sec$header]
      for (idx in sec$rows) {
        cur <- suppressWarnings(as.numeric(get_line_value(lines[idx], header_line, col)))
        if (is.na(cur)) next
        lines[idx] <- set_line_value(lines[idx], header_line, col,
                                     cur * as.numeric(updates[[col]]))
      }
    } else {
      sec <- .find_soil_section(lines, sections, col, multi_row = FALSE)
      header_line <- lines[sec$header]
      idx <- sec$rows[1]
      lines[idx] <- set_line_value(lines[idx], header_line, col,
                                   as.numeric(updates[[col]]))
    }
  }
  writeLines(lines, path)
  invisible(path)
}
