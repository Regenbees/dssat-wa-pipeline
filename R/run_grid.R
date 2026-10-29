# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : R/run_grid.R
# =============================================================================
# Run the DSSAT crop model over a whole grid database and return simulated
# yields (HWAM) per grid with coordinates. Splits into <= `chunk`-treatment
# FileX in one batch and stages the per-grid weather from weather_dir.

run_grid <- function(meta, grid_db, weather_dir, work_dir,
                     exe = "C:/DSSAT48/DSCSM048.EXE", chunk = 99, verbose = TRUE) {
  dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
  unlink(list.files(work_dir, full.names = TRUE))

  info <- build_filex_chunked(meta, grid_db, work_dir, chunk = chunk)
  staged <- 0L
  for (w in unique(grid_db$weather)) {
    src <- file.path(weather_dir, paste0(w, ".WTH"))
    if (file.exists(src)) { file.copy(src, work_dir, overwrite = TRUE); staged <- staged + 1L }
  }
  if (verbose) message(sprintf("%s: %d FileX, %d weather files staged, running %d grids",
                               meta$crop, length(info), staged, nrow(grid_db)))
  write_batch_multi(work_dir, info, meta$crop)

  old <- setwd(work_dir)
  file.remove(list.files(".", pattern = "\\.OUT$"))
  system2(exe, c(meta$run_module, "B", "DSSBatch.v48"), stdout = FALSE, stderr = FALSE)
  sy <- tryCatch(sim_yields_by_grid("."), error = function(e) { setwd(old); stop(e) })
  setwd(old)

  out <- merge(sy, grid_db[, c("grid_id", "lat", "lon")],
               by.x = "GridID", by.y = "grid_id", all.x = TRUE)
  if (verbose) message(sprintf("  %d/%d grids returned a yield",
                               sum(is.finite(out$sim)), nrow(out)))
  out
}

# Multi-year variant: simulate `nyers` seasons from `start_year` and return one
# row per grid x year (GridID, year, sim, lat, lon).
run_grid_multiyear <- function(meta, grid_db, weather_dir, work_dir,
                               nyers, start_year,
                               exe = "C:/DSSAT48/DSCSM048.EXE", chunk = 99,
                               verbose = TRUE) {
  dir.create(work_dir, recursive = TRUE, showWarnings = FALSE)
  unlink(list.files(work_dir, full.names = TRUE))

  info <- build_filex_chunked(meta, grid_db, work_dir, chunk = chunk,
                              nyers = nyers, start_year = start_year)
  staged <- 0L
  for (w in unique(grid_db$weather)) {
    src <- file.path(weather_dir, paste0(w, ".WTH"))
    if (file.exists(src)) { file.copy(src, work_dir, overwrite = TRUE); staged <- staged + 1L }
  }
  if (verbose) message(sprintf("%s: %d FileX, %d weather files, %d grids x %d seasons (%d-%d)",
                               meta$crop, length(info), staged, nrow(grid_db),
                               nyers, start_year, start_year + nyers - 1L))
  write_batch_multi(work_dir, info, meta$crop)

  old <- setwd(work_dir)
  file.remove(list.files(".", pattern = "\\.OUT$"))
  system2(exe, c(meta$run_module, "B", "DSSBatch.v48"), stdout = FALSE, stderr = FALSE)
  sy <- tryCatch(sim_yields_by_grid_year("."), error = function(e) { setwd(old); stop(e) })
  setwd(old)

  merge(sy, grid_db[, c("grid_id", "lat", "lon")],
        by.x = "GridID", by.y = "grid_id", all.x = TRUE)
}
