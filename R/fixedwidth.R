# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-20 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/fixedwidth.R
# =============================================================================
# Helpers for reading and editing DSSAT fixed-width files.
#
# DSSAT files put a header line beginning with "@" above value lines. Numeric
# columns are right-justified under their header label; leading text columns
# (codes, names) are left-justified. To stay correct for both, edits are located
# from the *data* line's own tokens, and output tables are read with end-aligned
# column spans.

# Split a line into non-space tokens with their 1-based character spans.
tokenize <- function(line) {
  m <- gregexpr("\\S+", line)[[1]]
  if (identical(as.integer(m), -1L))
    return(data.frame(text = character(0), start = integer(0),
                      stop = integer(0), stringsAsFactors = FALSE))
  starts <- as.integer(m)
  lens <- attr(m, "match.length")
  data.frame(text = substring(line, starts, starts + lens - 1L),
             start = starts, stop = starts + lens - 1L,
             stringsAsFactors = FALSE)
}

# Column names from a "@" header line (leading "@" stripped from the first).
header_names <- function(header_line) {
  t <- tokenize(header_line)
  if (nrow(t) == 0L) return(character(0))
  t$text[1] <- sub("^@", "", t$text[1])
  t$text
}

# Resolve a short column key (e.g. "WSTA", "XCRD") to the actual header token,
# which in DSSAT files is often padded with dots ("WSTA....", "...........XCRD").
resolve_col <- function(header_line, key) {
  nm <- header_names(header_line)
  if (key %in% nm) return(key)
  stripped <- gsub("^[.]+|[.]+$", "", nm)
  hit <- which(stripped == key)
  if (length(hit)) return(nm[hit[1]])
  hit <- which(startsWith(nm, key))
  if (length(hit)) return(nm[hit[1]])
  stop(sprintf("Column key '%s' not found in header: %s",
               key, paste(nm, collapse = " ")))
}

# Column spans implied by a "@" header line. DSSAT aligns the two value kinds
# differently, so each column carries two spans:
#   * numeric  [num_left, num_right]  right-justified to the header token's right
#     edge (leading pad from the previous column is available).
#   * text     [txt_left, txt_right]  left-justified from the token's own start,
#     running up to just before the next column -- so codes wider than their
#     label (e.g. a 10-char soil id under "ID_SOIL") still fit.
# Neither relies on the data row tokenizing cleanly (cultivar names may contain
# spaces, e.g. "McCurdy 84aa").
header_fields <- function(header_line) {
  t <- tokenize(header_line)
  names0 <- t$text; names0[1] <- sub("^@", "", names0[1])
  data.frame(name      = names0,
             num_left  = c(1L, utils::head(t$stop, -1L) + 1L),
             num_right = t$stop,
             txt_left  = t$start,
             txt_right = c(t$start[-1] - 1L, NA_integer_),
             stringsAsFactors = FALSE)
}

.field_of <- function(f, column) {
  fc <- f[f$name == column, ]
  if (nrow(fc) == 0L)
    stop(sprintf("Column '%s' not in header. Available: %s",
                 column, paste(f$name, collapse = ", ")))
  fc[1, ]
}

# Read the value of `column` (numeric-aligned span) from a data line.
get_line_value <- function(line, header_line, column) {
  f <- header_fields(header_line)
  # First-column codes (e.g. VAR#) can be wider than their "@..." label, so read
  # them as the leading token instead of by the label's width.
  if (identical(column, f$name[1])) {
    t <- tokenize(line)
    return(if (nrow(t) == 0L) NA_character_ else t$text[1])
  }
  fc <- .field_of(f, column)
  trimws(substr(line, fc$num_left, fc$num_right))
}

# Read a text/code column using the left-justified text span (for station codes,
# soil ids, cultivar codes and names that can be wider than their header label).
get_line_text <- function(line, header_line, column) {
  fc <- .field_of(header_fields(header_line), column)
  right <- if (is.na(fc$txt_right)) nchar(line) else fc$txt_right
  trimws(substr(line, fc$txt_left, right))
}

# Format a numeric value with the same decimal precision as an existing token.
format_like <- function(original, value) {
  if (grepl("\\.", original)) {
    digits <- nchar(sub("^[^.]*\\.", "", original))
    formatC(value, format = "f", digits = digits)
  } else if (value == round(value)) {
    as.character(as.integer(round(value)))
  } else {
    as.character(value)
  }
}

# Return `line` with `column`'s numeric value replaced, right-justified into the
# numeric span so the column's right edge and overall line width are preserved.
set_line_value <- function(line, header_line, column, value) {
  fc <- .field_of(header_fields(header_line), column)
  left <- fc$num_left; right <- fc$num_right
  width <- right - left + 1L
  if (nchar(line) < right) line <- formatC(line, width = right, flag = "-")
  orig <- trimws(substr(line, left, right))
  txt <- formatC(format_like(orig, as.numeric(value)), width = width)
  if (nchar(txt) > width)
    warning(sprintf("value '%s' wider than column '%s' (%d); layout may shift",
                    value, column, width))
  paste0(substr(line, 1L, left - 1L), txt, substr(line, right + 1L, nchar(line)))
}

# Set a text/code column (station, soil id, cultivar name, single-char switch).
# justify = "left" fills the text span from the column's start (default for
# codes/names); "right" aligns to the numeric right edge (for 1-char switches).
set_line_text <- function(line, header_line, column, value, justify = "left") {
  fc <- .field_of(header_fields(header_line), column)
  if (justify == "right") {
    left <- fc$num_left; right <- fc$num_right
  } else {
    left <- fc$txt_left
    right <- if (is.na(fc$txt_right)) max(nchar(line), left + nchar(value) - 1L) else fc$txt_right
  }
  width <- right - left + 1L
  if (nchar(line) < right) line <- formatC(line, width = right, flag = "-")
  value <- as.character(value)
  if (nchar(value) > width) value <- substr(value, 1L, width)
  txt <- if (justify == "right") formatC(value, width = width)
         else formatC(value, width = -width)
  paste0(substr(line, 1L, left - 1L), txt, substr(line, right + 1L, nchar(line)))
}

# Read a DSSAT "@"-headed fixed-width table into a character data.frame.
# Column i spans from just after header token i-1 to the end of header token i
# (the last column runs to end of line), matching DSSAT's right-justified
# numeric output.
read_fw_table <- function(path) {
  lines <- readLines(path, warn = FALSE)
  s <- trimws(lines)
  keep <- nzchar(s) & !startsWith(s, "*") & !startsWith(s, "!")
  lines <- lines[keep]; s <- s[keep]
  hdr <- which(startsWith(s, "@"))
  if (!length(hdr)) return(data.frame())

  # A file may carry several "@" headers (DSSAT re-emits one per block); each
  # header governs the data lines up to the next one. Columns are cut with a
  # vectorised substr() over the whole block rather than line by line - at
  # ~4,000 rows x 100 columns per Summary.OUT that is the difference between
  # seconds and minutes, and this runs once per simulation.
  ends <- c(utils::tail(hdr, -1L) - 1L, length(lines))
  blocks <- list()
  for (b in seq_along(hdr)) {
    t <- tokenize(lines[hdr[b]])
    nm <- t$text; nm[1] <- sub("^@", "", nm[1])
    lefts  <- c(1L, utils::head(t$stop, -1L) + 1L)
    rights <- t$stop; rights[length(rights)] <- .Machine$integer.max
    dat <- lines[seq_len(ends[b] - hdr[b]) + hdr[b]]
    if (!length(dat)) next
    cols <- lapply(seq_along(nm), function(i) trimws(substr(dat, lefts[i], rights[i])))
    z <- as.data.frame(cols, stringsAsFactors = FALSE, check.names = FALSE)
    names(z) <- nm          # assigned after: the first header token can be empty
    blocks[[length(blocks) + 1L]] <- z
  }
  if (!length(blocks)) return(data.frame())
  if (length(blocks) == 1L) { df <- blocks[[1]] } else {
    all_names <- unique(unlist(lapply(blocks, names)))
    df <- do.call(rbind, lapply(blocks, function(z) {
      for (n in setdiff(all_names, names(z))) z[[n]] <- NA_character_
      z[all_names]
    }))
  }
  rownames(df) <- NULL
  df
}
