# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-19 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/cul_write.R
# =============================================================================
# Write ONE coefficient set into a copy of a crop's .CUL as a new cultivar, so a
# calibration row can be simulated. Values are placed at the header's NUMERIC
# (right-aligned) spans, the same convention read_cul() uses -- writing by token
# would corrupt any row whose name overflows VRNAME.

# master_cul : the crop's DSSAT .CUL
# coefs      : named numeric vector, e.g. c(P1=180, P5=800, G3=6.5)
# out_cul    : where to write the modified copy
# code, name : the new cultivar's INGENO and name (code must be 6 chars)
# eco        : ecotype code to copy from (defaults to the prototype's)
write_cultivar_to_cul <- function(master_cul, coefs, out_cul,
                                  code = "CAL001", name = "CALIBRATION",
                                  eco = NULL) {
  ln <- readLines(master_cul, warn = FALSE, encoding = "latin1")
  ln <- iconv(ln, "latin1", "UTF-8", sub = "")
  h <- grep("^@VAR#", ln)[1]
  hdr <- ln[h]
  f <- header_fields(hdr)
  span <- function(nm) { r <- f[f$name == nm, ]; if (!nrow(r)) NULL else
                           c(r$num_left[1], r$num_right[1]) }

  # prototype = the first real cultivar row, so every column we do not set keeps
  # a valid value (DSSAT rejects blanks)
  body <- setdiff(seq(h + 1, length(ln)), grep("^\\s*[!*@$]|^\\s*$", ln))
  body <- body[body > h]
  is_row <- vapply(ln[body], function(s) grepl("^[A-Za-z0-9]{6} ", s), logical(1))
  proto_i <- body[is_row & !grepl("^99999", ln[body])][1]
  if (is.na(proto_i)) stop("no prototype cultivar row in ", master_cul)
  row <- ln[proto_i]

  put <- function(s, sp, txt) {
    if (is.null(sp)) return(s)
    w <- sp[2] - sp[1] + 1
    if (nchar(s) < sp[2]) s <- paste0(s, strrep(" ", sp[2] - nchar(s)))
    txt <- formatC(txt, width = w, flag = " ")          # right-aligned
    if (nchar(txt) > w) txt <- substr(txt, nchar(txt) - w + 1, nchar(txt))
    paste0(substr(s, 1, sp[1] - 1), txt, substr(s, sp[2] + 1, nchar(s)))
  }
  # code + name
  row <- paste0(sprintf("%-6s", substr(code, 1, 6)), substr(row, 7, nchar(row)))
  sp_eco <- span("ECO#")
  nm_end <- max(7, (sp_eco[1] %||% 24) - 1)
  row <- paste0(substr(row, 1, 6), sprintf(" %-*s", nm_end - 7, substr(name, 1, nm_end - 7)),
                substr(row, nm_end + 1, nchar(row)))
  if (!is.null(eco)) row <- put(row, sp_eco, eco)

  # the coefficients themselves
  for (p in names(coefs)) {
    v <- coefs[[p]]
    if (!is.finite(v)) next
    # DSSAT's own rows keep the value <= 5 characters ("160.0", "0.750", "8.50")
    # so a space always separates the 6-wide columns. Fill the width, then trim
    # decimals until it fits, rather than letting a long value abut its neighbour.
    sp <- span(p); w <- if (is.null(sp)) 6L else sp[2] - sp[1] + 1L
    txt <- if (abs(v - round(v)) < 1e-9) formatC(v, format = "d") else {
      t <- NULL
      for (dg in 3:0) {
        t <- formatC(v, format = "f", digits = dg)
        if (nchar(t) <= w - 1L) break
      }
      sub("\\.$", "", t)
    }
    if (nchar(txt) > w) txt <- formatC(signif(v, max(1, w - 1)), format = "g")
    row <- put(row, sp, txt)
  }

  out <- c(ln[seq_len(h)], row, "")
  dir.create(dirname(out_cul), recursive = TRUE, showWarnings = FALSE)
  writeLines(out, out_cul)
  invisible(code)
}

if (!exists("%||%")) `%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a
