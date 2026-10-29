# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-19 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/cul_read.R
# =============================================================================
# Read every cultivar out of a DSSAT .CUL file: code, name, ecotype and all of
# its genetic coefficients, as a tidy data.frame (one row per cultivar, one
# column per coefficient).
#
# .CUL layout: a "@VAR#" header names the columns, then fixed-width rows. The
# MINIMA/MAXIMA rows (999991/999992) are the calibration bounds, not cultivars,
# so they are returned separately.

read_cul <- function(cul_path) {
  ln <- readLines(cul_path, warn = FALSE, encoding = "latin1")
  ln <- iconv(ln, "latin1", "UTF-8", sub = "")
  h <- grep("^@VAR#", ln)[1]
  if (is.na(h)) stop("no @VAR# header in ", cul_path)
  hdr <- ln[h]
  # header tokens: @VAR#, VRNAME.., EXPNO/EXP#, ECO#, then the coefficients
  tok <- strsplit(trimws(sub("^@", "", hdr)), "\\s+")[[1]]
  coefs <- tok[-(1:4)]                                  # drop VAR#, VRNAME, EXPNO, ECO#

  body <- ln[(h + 1):length(ln)]
  body <- body[!grepl("^\\s*[!*@$]", body) & nzchar(trimws(body))]

  # Extract by the header's FIXED-WIDTH column positions. Token-splitting fails
  # two different ways in the shipped .CUL files:
  #   - from the left: a name that overflows VRNAME shifts every column
  #     (maize GF0001 "Base Garst808-wh403");
  #   - from the right: a header may declare more coefficients than the rows
  #     carry (sorghum declares 13, the rows hold 11 - no PBASE/PSAT),
  #     which shifts the values the other way.
  # Reading each column at its header position handles both, and a short line
  # simply yields NA for the trailing columns.
  nc <- length(coefs)
  f <- header_fields(hdr)
  # .CUL values are RIGHT-aligned to each header token's right edge, so use the
  # NUMERIC span (num_left..num_right), not the text span.
  span <- function(nm) { r <- f[f$name == nm, ]; if (!nrow(r)) NULL else
                           c(r$num_left[1], r$num_right[1]) }
  cut_at <- function(s, sp) if (is.null(sp) || nchar(s) < sp[1]) NA_character_ else
                              trimws(substr(s, sp[1], min(sp[2], nchar(s))))
  sp_eco <- span("ECO#"); sp_coef <- lapply(coefs, span)
  parse_row <- function(s) {
    code <- trimws(substr(s, 1, 6))
    name <- trimws(sub("\\s*\\.\\s*$", "",
                       substr(s, 7, max(7, (sp_eco[1] %||% 24) - 1))))
    eco <- cut_at(s, sp_eco)
    vals <- vapply(sp_coef, function(sp) {
      v <- suppressWarnings(as.numeric(cut_at(s, sp)))
      if (length(v) != 1) NA_real_ else v }, numeric(1))
    list(code = code, name = name, eco = eco, vals = unname(vals))
  }

  rows <- lapply(body, parse_row)
  rows <- Filter(Negate(is.null), rows)
  rows <- rows[vapply(rows, function(r) nzchar(r$code), logical(1))]
  mat <- t(vapply(rows, function(r) {
    v <- r$vals; length(v) <- nc; v }, numeric(nc)))
  out <- data.frame(cultivar_code = vapply(rows, `[[`, "", "code"),
                    cultivar_name = vapply(rows, `[[`, "", "name"),
                    ecotype = vapply(rows, `[[`, "", "eco"),
                    stringsAsFactors = FALSE)
  out <- cbind(out, as.data.frame(mat, stringsAsFactors = FALSE))
  names(out)[-(1:3)] <- coefs

  bounds <- out[out$cultivar_code %in% c("999991", "999992"), ]
  cult <- out[!out$cultivar_code %in% c("999991", "999992") &
              !grepl("^99999", out$cultivar_code), ]
  rownames(cult) <- NULL; rownames(bounds) <- NULL
  list(cultivars = cult, bounds = bounds, coefficients = coefs)
}
