# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/runner.R
# =============================================================================
# Stage inputs into a working directory and run the DSSAT CSM in batch mode.

# Canonical DSSBatch header (matches the file DSSAT itself writes for v4.8):
# FILEX name occupies 89 chars, then five 7-wide integer columns.
.BATCH_HEADER <- paste0(
  "@FILEX", strrep(" ", 88),
  "TRTNO     RP     SQ     OP     CO")

write_batch <- function(work_dir, filex_name, treatments, crop = "DSSAT") {
  rows <- vapply(treatments, function(t)
    sprintf("%-89s%7d%7d%7d%7d%7d", filex_name, as.integer(t), 1L, 0L, 0L, 0L),
    character(1))
  writeLines(c(sprintf("$BATCH(%s)", crop), "", .BATCH_HEADER, rows),
             file.path(work_dir, "DSSBatch.v48"))
}

# The WSTA (weather station) codes referenced by a FileX's FIELDS section.
filex_weather_codes <- function(filex_path) {
  sec <- read_filex_sections(filex_path)
  flds <- sub_blocks(get_section(sec, "\\*FIELDS"))[[1]]
  unique(vapply(flds$rows,
                function(r) get_line_text(r, flds$header, resolve_col(flds$header, "WSTA")),
                character(1)))
}

# Copy each WSTA's <WSTA>.WTH from weather_dir into the run directory.
stage_weather_from_dir <- function(work_dir, filex_name, weather_dir) {
  codes <- filex_weather_codes(file.path(work_dir, filex_name))
  missing <- character(0)
  for (w in codes) {
    src <- file.path(weather_dir, paste0(w, ".WTH"))
    if (file.exists(src)) file.copy(src, work_dir, overwrite = TRUE)
    else missing <- c(missing, paste0(w, ".WTH"))
  }
  if (length(missing))
    warning(sprintf("%d weather file(s) not found in %s (e.g. %s)",
                    length(missing), weather_dir, missing[1]))
  invisible(codes)
}

# Copy the fixed inputs (FileX, weather) into the run directory once.
stage_static_inputs <- function(cfg) {
  dir.create(cfg$work_dir, recursive = TRUE, showWarnings = FALSE)
  file.copy(cfg$filex, file.path(cfg$work_dir, basename(cfg$filex)), overwrite = TRUE)
  for (w in cfg$weather_files) {
    if (!file.exists(w)) stop(sprintf("Weather file not found: %s", w))
    file.copy(w, cfg$work_dir, overwrite = TRUE)
  }
  if (!is.null(cfg$weather_dir) && nzchar(cfg$weather_dir))
    stage_weather_from_dir(cfg$work_dir, basename(cfg$filex), cfg$weather_dir)
  write_batch(cfg$work_dir, basename(cfg$filex), cfg$treatments, cfg$batch_crop)
  invisible(cfg$work_dir)
}

# Run DSCSM048 in batch mode. Returns the captured console output invisibly.
run_dssat <- function(cfg) {
  old <- setwd(cfg$work_dir)
  on.exit(setwd(old))

  # Remove stale outputs so a failed run cannot be mistaken for a fresh one.
  stale <- list.files(".", pattern = "\\.(OUT|out)$")
  if (length(stale)) file.remove(stale)

  out <- suppressWarnings(system2(cfg$exe_path, c(cfg$module, "B", "DSSBatch.v48"),
                                  stdout = TRUE, stderr = TRUE))
  status <- attr(out, "status")
  if (!is.null(status) && status != 0) {
    warning(sprintf("DSSAT exited with status %s (see ERROR.OUT in %s)",
                    status, cfg$work_dir))
  }
  invisible(out)
}
