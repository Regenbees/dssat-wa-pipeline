# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/genotype.R
# =============================================================================
# Edit DSSAT cultivar (.CUL) / ecotype (.ECO) coefficient files in place.
# Only the numeric value of the named column for the matching VAR#/ECO# row is
# changed; the rest of the fixed-format file is preserved byte-for-byte.

.genotype_header_index <- function(lines) {
  idx <- which(grepl("^\\s*@(VAR#|ECO#)", lines))
  if (length(idx) == 0L) stop("No '@VAR#'/'@ECO#' header found")
  idx[1]
}

.genotype_row_index <- function(lines, header_line, hidx, code) {
  for (i in seq(hidx + 1L, length(lines))) {
    s <- trimws(lines[i])
    if (!nzchar(s) || startsWith(s, "@") || startsWith(s, "*") || startsWith(s, "!")) next
    if (get_line_value(lines[i], header_line, header_names(header_line)[1]) == code)
      return(i)
  }
  NA_integer_
}

# updates: named list/vector  column_name -> numeric value
edit_genotype <- function(path, code, updates) {
  lines <- readLines(path, warn = FALSE)
  hidx <- .genotype_header_index(lines)
  header_line <- lines[hidx]
  ridx <- .genotype_row_index(lines, header_line, hidx, code)
  if (is.na(ridx))
    stop(sprintf("Cultivar/ecotype code '%s' not found in %s", code, path))

  for (col in names(updates)) {
    lines[ridx] <- set_line_value(lines[ridx], header_line, col,
                                  as.numeric(updates[[col]]))
  }
  writeLines(lines, path)
  invisible(path)
}

# Read one coefficient's current value (for baselines / reporting).
get_genotype_value <- function(path, code, column) {
  lines <- readLines(path, warn = FALSE)
  hidx <- .genotype_header_index(lines)
  header_line <- lines[hidx]
  ridx <- .genotype_row_index(lines, header_line, hidx, code)
  if (is.na(ridx)) return(NA_character_)
  get_line_value(lines[ridx], header_line, column)
}
