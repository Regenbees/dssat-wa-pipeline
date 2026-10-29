# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/variety_cul.R
# =============================================================================
# Write the Excel varieties into a working DSSAT cultivar (.CUL) file, and read
# the model's own MINIMA/MAXIMA coefficient limits.
#
# New varieties are appended as cultivar rows with unique INGENO codes, cloned
# from an existing row so column widths and the ECO# reference stay valid; only
# the name and the supplied coefficients are changed. The master .CUL is never
# modified -- always write to a copy.

# Read DSSAT's documented coefficient limits from the MINIMA (999991) and
# MAXIMA (999992) rows, if present. Returns data.frame(param, cul_min, cul_max).
cul_minmax <- function(cul_path) {
  lines <- readLines(cul_path, warn = FALSE)
  hidx <- grep("^@VAR#", lines)[1]
  if (is.na(hidx)) return(NULL)
  header <- lines[hidx]
  params <- header_names(header)[-(1:4)]        # drop VAR#, VRNAME, EXPNO, ECO#
  row_of <- function(code) {
    i <- grep(paste0("^", code), lines)
    if (!length(i)) return(NULL)
    setNames(vapply(params, function(p)
      suppressWarnings(as.numeric(get_line_value(lines[i[1]], header, p))),
      numeric(1)), params)
  }
  mn <- row_of("999991"); mx <- row_of("999992")
  if (is.null(mn) || is.null(mx)) return(NULL)
  data.frame(param = params, cul_min = unname(mn), cul_max = unname(mx),
             stringsAsFactors = FALSE)
}

.first_real_cultivar <- function(lines, hidx) {
  for (i in seq(hidx + 1L, length(lines))) {
    s <- trimws(lines[i])
    if (!nzchar(s) || startsWith(s, "!") || startsWith(s, "@") || startsWith(s, "*")) next
    code <- header_names(lines[hidx])[1]
    v <- get_line_value(lines[i], lines[hidx], code)
    if (!v %in% c("999991", "999992")) return(i)
  }
  stop("No prototype cultivar row found.")
}

# cultivars: long-form rows (crop, cultivar, country, param, value) for ONE crop.
# Returns a data.frame mapping cultivar+country -> assigned INGENO.
write_varieties_to_cul <- function(master_cul, crop, cultivars, out_cul,
                                    prefix = "WA") {
  lines <- readLines(master_cul, warn = FALSE)
  hidx <- grep("^@VAR#", lines)[1]
  header <- lines[hidx]
  proto_i <- .first_real_cultivar(lines, hidx)
  proto <- lines[proto_i]
  name_col <- header_names(header)[2]
  code_col <- header_names(header)[1]

  existing <- vapply(lines, function(l) {
    s <- trimws(l)
    if (!nzchar(s) || startsWith(s, "!") || startsWith(s, "@") || startsWith(s, "*")) return("")
    get_line_value(l, header, code_col)
  }, character(1))
  existing <- existing[nzchar(existing)]

  cc <- cultivars[cultivars$crop == crop, ]
  keys <- unique(cc[, c("country", "cultivar")])

  new_rows <- character(0); map <- list(); n <- 0L
  next_code <- function() {
    repeat {
      n <<- n + 1L
      code <- sprintf("%s%04d", prefix, n)
      if (!code %in% existing) return(code)
    }
  }

  for (k in seq_len(nrow(keys))) {
    ctry <- keys$country[k]; cvar <- keys$cultivar[k]
    coeffs <- cc[cc$country == ctry & cc$cultivar == cvar, ]
    code <- next_code()
    label <- substr(gsub("[^A-Za-z0-9-]", "", paste0(cvar)), 1, 16)
    row <- proto
    row <- set_line_text(row, header, code_col, code)
    row <- set_line_text(row, header, name_col, label)
    for (j in seq_len(nrow(coeffs)))
      row <- set_line_value(row, header, coeffs$param[j], coeffs$value[j])
    new_rows <- c(new_rows, row)
    map[[length(map) + 1L]] <- data.frame(crop = crop, country = ctry,
      cultivar = cvar, ingeno = code, stringsAsFactors = FALSE)
  }

  # insert after the last cultivar data row
  last <- proto_i
  for (i in seq(proto_i, length(lines))) {
    s <- trimws(lines[i])
    if (nzchar(s) && !startsWith(s, "!") && !startsWith(s, "@") && !startsWith(s, "*")) last <- i
  }
  out <- c(lines[1:last], new_rows, if (last < length(lines)) lines[(last + 1L):length(lines)] else character(0))
  writeLines(out, out_cul)
  do.call(rbind, map)
}
