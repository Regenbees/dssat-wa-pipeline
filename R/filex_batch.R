# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/filex_batch.R
# =============================================================================
# Build multiple FileX (<= `chunk` treatments each) for a large grid database,
# plus one DSSBatch.v48 listing them all -- DSSAT caps treatments per experiment,
# so country/region-scale grids are split across several FileX in one batch.

build_filex_chunked <- function(meta, rows, out_dir, chunk = 99,
                                nyers = 1L, start_year = NULL) {
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  n <- nrow(rows)
  nchunks <- max(1L, ceiling(n / chunk))
  info <- list()
  for (k in seq_len(nchunks)) {
    idx <- seq((k - 1) * chunk + 1, min(k * chunk, n))
    out_path <- file.path(out_dir, sprintf("GRID%s%02d.%s", toupper(meta$cr), k, meta$ext))
    build_filex(meta, rows[idx, , drop = FALSE], out_path,
                nyers = nyers, start_year = start_year)
    info[[k]] <- list(filex = basename(out_path), ntrt = length(idx))
  }
  info
}

# Write one batch file referencing several FileX (all treatments of each).
write_batch_multi <- function(work_dir, info, crop = "DSSAT") {
  hdr <- paste0("@FILEX", strrep(" ", 88), "TRTNO     RP     SQ     OP     CO")
  lines <- c(sprintf("$BATCH(%s)", toupper(crop)), "", hdr)
  for (fi in info)
    for (t in seq_len(fi$ntrt))
      lines <- c(lines, sprintf("%-89s%7d%7d%7d%7d%7d", fi$filex, t, 1L, 0L, 0L, 0L))
  writeLines(lines, file.path(work_dir, "DSSBatch.v48"))
}

# Extract simulated yield per grid from Summary.OUT. Joins by the treatment name
# (TNAM), which the generator sets to the GridID -- robust across multiple FileX
# where TRNO restarts per experiment.
sim_yields_by_grid <- function(work_dir, yield_col = "HWAM") {
  s <- read_summary(work_dir)
  tn <- names(s)[startsWith(names(s), "TNAM")][1]
  yc <- names(s)[startsWith(names(s), yield_col)][1]
  if (is.na(tn) || is.na(yc))
    stop("Summary.OUT missing TNAM or yield column.")
  data.frame(GridID = trimws(s[[tn]]), sim = to_numeric(s[[yc]]),
             stringsAsFactors = FALSE)
}

# Season year from a DSSAT date token (YYYYDDD or YYDDD).
.season_year <- function(x) {
  x <- trimws(as.character(x))
  ifelse(nchar(x) >= 7, as.integer(substr(x, 1, 4)),
         { y2 <- suppressWarnings(as.integer(substr(x, 1, 2)))
           ifelse(is.na(y2), NA_integer_, ifelse(y2 < 50, 2000L + y2, 1900L + y2)) })
}

# Yield per grid AND season year, for multi-year (NYERS>1) runs.
sim_yields_by_grid_year <- function(work_dir, yield_col = "HWAM") {
  s <- read_summary(work_dir)
  tn <- names(s)[startsWith(names(s), "TNAM")][1]
  yc <- names(s)[startsWith(names(s), yield_col)][1]
  yrcol <- if ("SDAT" %in% names(s)) "SDAT" else if ("PDAT" %in% names(s)) "PDAT" else NA
  if (is.na(tn) || is.na(yc) || is.na(yrcol))
    stop("Summary.OUT missing TNAM, yield, or date column.")
  data.frame(GridID = trimws(s[[tn]]), year = .season_year(s[[yrcol]]),
             sim = to_numeric(s[[yc]]), stringsAsFactors = FALSE)
}
