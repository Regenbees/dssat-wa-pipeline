# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-13
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/79_autosow_rasters.R
# =============================================================================
# THE FILES OF THE AUTOMATIC SOWING THAT THE FIXED SOWING DATE HAS AND THE AUTOMATIC SOWING DID NOT HAVE YET, so that
# B_automatic_sowing_date has the same sections as A_fixed_sowing_date (99_arrange_final.R). Nothing is re-simulated and nothing is
# overwritten: every output goes to a new folder; existing files are skipped unless --overwrite is given.
#
#   --parts=tuning     rasters of the 18 sowing settings (calibration rasters, like 1b_calibration_rasters of the fixed date), read from
#                      the archived Summary.OUT of every province and setting (results_autoplant/<set>/<Crop>/summary_out/WIN_*/):
#                        results_autoplant/<set>/rasters/<Crop>/<setting>/<Crop>_yield_<y0>-<y1>.tif   yearly stack
#                                                                           <Crop>_yield_mean.tif         long-term mean (yield > 0)
#                                                                           <Crop>_yield_nvalid_years.tif years in that mean
#                        results_autoplant/<set>/rasters/<Crop>/chosen_setting/<Crop>_chosen_{depth_cm,soil_water_pct,window_half_days,window_shift_days}.tif
#                                       the setting chosen for every grid cell (highest R2), from calibration_db/autoplant/<Crop>_autosow_calib_cells.csv
#   --parts=accuracy   accuracy of every province x setting run (like 1c_accuracy_database of the fixed date):
#                        results_autoplant/<set>/accuracy/<Crop>_run_accuracy.csv           summary_task*.csv stacked (one row per run)
#                        results_autoplant/<set>/accuracy/<Crop>_run_province_accuracy.csv  subnational/*.csv stacked (one row per run x province)
#                      with the setting split into depth_cm, soil_water_pct, window_half_days, window_shift_days
#   --parts=w5e5       W5E5 rasters of the automatic-sowing run with the chosen setting per cell, in the same form as the fixed date's
#                      results_finalrun/rasters_final (one file per year + stack + mean + number of valid years + grid-year table):
#                        <run>/rasters_final/<Crop>/<Crop>_yield_<year>.tif, <Crop>_yield_<y0>-<y1>.tif, <Crop>_yield_mean.tif,
#                        <Crop>_yield_nvalid_years.tif, <Crop>_grid_year.csv     (default runs: results_scen_autosow_std, results_scen_adapt_autosow)
#
#   --parts=summary    (2026-11-13) the DSSAT Summary.OUT of the W5E5 run WITH THE CHOSEN SETTING OF EVERY CELL. The scenario runs keep only
#                      the processed tables, so the rows are taken from the tuning Summary.OUT: for every grid cell, its rows in the run of its
#                      own province with its own setting (same weather, parameters and 50-day start as the automatic-sowing runs):
#                        results_scen_autosow_std/summary_out_best_setting/<Crop>_best_setting_Summary.csv.gz     (calib cells: highest R2)
#                        results_scen_adapt_autosow/summary_out_best_setting/<Crop>_best_setting_Summary.csv.gz   (adapt cells: highest yield)
#                      every Summary.OUT column + GridID, Year (harvest year), tuning_run, setting, depth_cm, soil_water_pct, window_half_days,
#                      window_shift_days; CHECK_against_W5E5_table.csv compares the yield with the run's own W5E5 table, cell by cell and year.
#                      Rice: the rainfed cells only (irrigated cells keep the fixed date and are not in the tuning); no cassava.
#   source slurm/config.env && Rscript scripts/79_autosow_rasters.R <PKG_ROOT> [--parts=tuning,accuracy,w5e5] [--set=window_fao]
#          [--crops=Maize,Rice,Sorghum,PearlMillet] [--runs=results_scen_autosow_std,results_scen_adapt_autosow] [--overwrite]
args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/79_autosow_rasters.R <PKG_ROOT> [--parts=tuning,accuracy,w5e5] [--set=window_fao]")
getarg <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
PKG <- normalizePath(pos[1])
PARTS <- strsplit(getarg("parts", "tuning,accuracy,w5e5,summary"), ",")[[1]]
SET <- getarg("set", "window_fao")
TCROPS <- strsplit(getarg("crops", "Maize,Rice,Sorghum,PearlMillet"), ",")[[1]]               # crops with automatic sowing
WRUNS <- strsplit(getarg("runs", "results_scen_autosow_std,results_scen_adapt_autosow"), ",")[[1]]
OVER <- "--overwrite" %in% args
suppressMessages(library(terra))
log_msg <- function(...) { cat(format(Sys.time(), "%H:%M:%S"), sprintf(...), "\n"); flush.console() }
GDAL <- "COMPRESS=LZW"                                   # LZW: DEFLATE is missing in some cluster GDAL builds (see hpc_rasterize_best.R)
TROOT <- file.path(PKG, "results_autoplant", SET)

lonlat <- function(crop, ids) { gm <- utils::read.csv(file.path(PKG, "inputs", "project", crop, "grid_main.csv"), stringsAsFactors = FALSE)
  i <- match(ids, gm$grid_id); data.frame(lon = gm$lon[i], lat = gm$lat[i]) }
template <- function(s) terra::rast(terra::ext(min(s$lon) - .25, max(s$lon) + .25, min(s$lat) - .25, max(s$lat) + .25), resolution = 0.5, crs = "EPSG:4326")
put <- function(r, f, ...) { if (file.exists(f) && !OVER) return(invisible(FALSE)); terra::writeRaster(r, f, overwrite = TRUE, gdal = GDAL, NAflag = -9999, ...); invisible(TRUE) }
one_layer <- function(z, tmpl, field) terra::rasterize(terra::vect(z, geom = c("lon", "lat"), crs = "EPSG:4326"), tmpl, field = field)

# yearly stack, long-term mean (yield > 0) and number of valid years; singles = also one file per year (as rasters_final)
write_yield <- function(s, crop, out, singles = FALSE) {
  dir.create(out, recursive = TRUE, showWarnings = FALSE)
  s <- s[is.finite(s$lon) & is.finite(s$lat) & is.finite(s$Year), ]
  if (!nrow(s)) { log_msg("  %s: no rows with coordinates, nothing written to %s", crop, out); return(invisible(0)) }
  tmpl <- template(s); years <- sort(unique(s$Year))
  layers <- lapply(years, function(y) { z <- s[s$Year == y & is.finite(s$sim), c("lon", "lat", "sim")]
    r <- if (nrow(z)) one_layer(z, tmpl, "sim") else terra::init(tmpl, NA); names(r) <- as.character(y)
    if (singles) put(r, file.path(out, sprintf("%s_yield_%d.tif", crop, y))); r })
  st <- terra::rast(layers); terra::time(st) <- as.Date(sprintf("%d-01-01", years))
  put(st, file.path(out, sprintf("%s_yield_%d-%d.tif", crop, min(years), max(years))))
  st_mean <- terra::ifel(st <= 0, NA, st)                # failed seasons (<= 0) are left out of the mean, as in hpc_rasterize_best.R
  put(terra::app(st_mean, mean, na.rm = TRUE), file.path(out, sprintf("%s_yield_mean.tif", crop)))
  put(terra::app(st_mean, function(x) sum(is.finite(x))), file.path(out, sprintf("%s_yield_nvalid_years.tif", crop)), datatype = "INT2S")
  invisible(length(years))
}
split_setting <- function(x) {                            # d05_t20_h10_p00 -> depth 5 cm, soil water 20 %, window +/-10 d, shift 0 d
  m <- regmatches(x, regexec("d([0-9]+)_t([0-9]+)_h([0-9]+)_([mp])([0-9]+)", x))
  data.frame(depth_cm = as.integer(vapply(m, `[`, "", 2)), soil_water_pct = as.integer(vapply(m, `[`, "", 3)),
             window_half_days = as.integer(vapply(m, `[`, "", 4)),
             window_shift_days = ifelse(vapply(m, `[`, "", 5) == "m", -1L, 1L) * as.integer(vapply(m, `[`, "", 6))) }

log_msg("package %s | parts %s | set %s | overwrite %s", PKG, paste(PARTS, collapse = ","), SET, OVER)

# ---- tuning rasters: every setting across all provinces --------------------------------------------------------------------------
if ("tuning" %in% PARTS) for (crop in TCROPS) {
  sdirs <- list.dirs(file.path(TROOT, crop, "summary_out"), recursive = FALSE)
  sdirs <- sdirs[file.exists(file.path(sdirs, "Summary.OUT"))]
  if (!length(sdirs)) { log_msg("%s: no Summary.OUT under %s - skipped", crop, file.path(TROOT, crop, "summary_out")); next }
  CROP <- crop; source(file.path(PKG, "scripts", "hpc_common.R"), local = FALSE)
  yc <- utils::read.csv(file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", crop)), stringsAsFactors = FALSE)$yield_col[1]
  setting <- sub("^WIN_[0-9]+_", "", basename(sdirs))
  log_msg("%s: %d province x setting runs, %d settings", crop, length(sdirs), length(unique(setting)))
  for (st in sort(unique(setting))) {
    out <- file.path(TROOT, "rasters", crop, st)
    if (!OVER && file.exists(file.path(out, sprintf("%s_yield_mean.tif", crop)))) { log_msg("  %s exists - skipped", st); next }
    s <- collect_rows(sdirs[setting == st], yc)
    if (is.null(s) || !nrow(s)) { log_msg("  %s: no rows", st); next }
    s <- s[!duplicated(s[, c("GridID", "Year")]), c("GridID", "Year", "sim")]
    s <- cbind(s, lonlat(crop, s$GridID))
    n <- write_yield(s, crop, out)
    log_msg("  %s: %d cells x %d years -> %s", st, length(unique(s$GridID)), n, out) }
  cf <- file.path(PKG, "calibration_db", "autoplant", sprintf("%s_autosow_calib_cells.csv", crop))
  if (file.exists(cf)) { cc <- utils::read.csv(cf, stringsAsFactors = FALSE); cc <- cbind(cc, lonlat(crop, cc$GridID)); cc <- cc[is.finite(cc$lon), ]
    out <- file.path(TROOT, "rasters", crop, "chosen_setting"); dir.create(out, recursive = TRUE, showWarnings = FALSE); tm <- template(cc)
    for (v in list(c("ph2od", "depth_cm"), c("ph2ol", "soil_water_pct"), c("window_half", "window_half_days"), c("win_shift", "window_shift_days")))
      if (v[1] %in% names(cc)) put(one_layer(cc[is.finite(cc[[v[1]]]), c("lon", "lat", v[1])], tm, v[1]), file.path(out, sprintf("%s_chosen_%s.tif", crop, v[2])), datatype = "INT2S")
    log_msg("  chosen setting per cell: %d cells -> %s", nrow(cc), out) }
}

# ---- accuracy of every province x setting run ------------------------------------------------------------------------------------
if ("accuracy" %in% PARTS) { out <- file.path(TROOT, "accuracy"); dir.create(out, recursive = TRUE, showWarnings = FALSE)
  for (crop in TCROPS) for (kind in c("summary_task", "subnational")) {
    f <- file.path(out, sprintf("%s_%s.csv", crop, if (kind == "summary_task") "run_accuracy" else "run_province_accuracy"))
    if (file.exists(f) && !OVER) { log_msg("%s exists - skipped", basename(f)); next }
    fs <- list.files(file.path(TROOT, crop, kind), pattern = "\\.csv$", full.names = TRUE); if (!length(fs)) next
    x <- lapply(fs, function(p) { y <- tryCatch(utils::read.csv(p, stringsAsFactors = FALSE), error = function(e) NULL); if (is.null(y) || !nrow(y)) return(NULL)
      if (!"run_id" %in% names(y)) y$run_id <- sub("\\.csv$", "", basename(p)); y })
    x <- x[!vapply(x, is.null, TRUE)]; cols <- unique(unlist(lapply(x, names)))
    x <- do.call(rbind, lapply(x, function(y) { for (k in setdiff(cols, names(y))) y[[k]] <- NA; y[, cols, drop = FALSE] }))
    x$setting <- sub("^WIN_[0-9]+_", "", x$run_id); x <- cbind(x, split_setting(x$setting))
    utils::write.csv(x, f, row.names = FALSE); log_msg("%s: %d rows", basename(f), nrow(x)) } }

# ---- W5E5 rasters of the automatic-sowing runs (chosen setting per cell) ----------------------------------------------------------
if ("w5e5" %in% PARTS) for (rd in WRUNS) for (crop in c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")) {
  f <- file.path(PKG, rd, "w5e5", "w5e5", crop, sprintf("%s_simulated_grid_year.csv.gz", crop))
  if (!file.exists(f)) { log_msg("%s %s: no W5E5 table - skipped", rd, crop); next }
  out <- file.path(PKG, rd, "rasters_final", crop)
  if (!OVER && file.exists(file.path(out, sprintf("%s_yield_mean.tif", crop)))) { log_msg("%s %s exists - skipped", rd, crop); next }
  s <- utils::read.csv(gzfile(f), stringsAsFactors = FALSE)
  s <- cbind(s[, setdiff(names(s), c("lon", "lat"))], lonlat(crop, s$GridID))
  dir.create(out, recursive = TRUE, showWarnings = FALSE)
  utils::write.csv(s, file.path(out, sprintf("%s_grid_year.csv", crop)), row.names = FALSE)
  n <- write_yield(s, crop, out, singles = TRUE)
  log_msg("%s %s: %d cells x %d years -> %s", rd, crop, length(unique(s$GridID)), n, out)
}
# ---- Summary.OUT of the chosen setting per cell (taken from the tuning runs) --------------------------------------------------------
if ("summary" %in% PARTS) for (ch in list(c("calib", "results_scen_autosow_std"), c("adapt", "results_scen_adapt_autosow"))) for (crop in TCROPS) {
  cf <- file.path(PKG, "calibration_db", "autoplant", sprintf("%s_autosow_%s_cells.csv", crop, ch[1]))
  if (!file.exists(cf) || !dir.exists(file.path(PKG, ch[2]))) { log_msg("%s %s: no cells file or run folder - skipped", ch[2], crop); next }
  out <- file.path(PKG, ch[2], "summary_out_best_setting"); of <- file.path(out, sprintf("%s_best_setting_Summary.csv.gz", crop))
  if (file.exists(of) && !OVER) { log_msg("%s exists - skipped", of); next }
  cc <- utils::read.csv(cf, stringsAsFactors = FALSE)
  cc$setting <- sprintf("d%02d_t%02d_h%02d_%s%02d", as.integer(cc$ph2od), as.integer(cc$ph2ol), as.integer(cc$window_half),
                        ifelse(cc$win_shift < 0, "m", "p"), as.integer(abs(cc$win_shift)))
  sdirs <- list.dirs(file.path(TROOT, crop, "summary_out"), recursive = FALSE); sset <- sub("^WIN_[0-9]+_", "", basename(sdirs))
  CROP <- crop; source(file.path(PKG, "scripts", "hpc_common.R"), local = FALSE)
  rows <- list()
  for (st in unique(cc$setting)) { ids <- cc$GridID[cc$setting == st]
    for (d in sdirs[sset == st]) { x <- tryCatch(read_summary(d), error = function(e) NULL); if (is.null(x) || !nrow(x)) next
      x <- x[, nzchar(names(x)), drop = FALSE]; names(x) <- sub("\\.+$", "", names(x))     # drop the unnamed @ column; TNAM.... -> TNAM
      tn <- names(x)[startsWith(names(x), "TNAM")][1]; x$GridID <- trimws(x[[tn]]); x <- x[x$GridID %in% ids, , drop = FALSE]; if (!nrow(x)) next
      x$tuning_run <- basename(d); x$setting <- st; rows[[length(rows) + 1L]] <- x } }
  if (!length(rows)) { log_msg("%s %s: no Summary.OUT rows found", ch[2], crop); next }
  cols <- unique(unlist(lapply(rows, names)))
  s <- do.call(rbind, lapply(rows, function(y) { for (k in setdiff(cols, names(y))) y[[k]] <- NA; y[, cols, drop = FALSE] }))
  hy <- suppressWarnings(as.integer(s$HYEAR)); py <- as.integer(substr(sprintf("%07d", as.integer(s$PDAT)), 1, 4))
  s$Year <- ifelse(is.finite(hy) & hy > 0, hy, py)                        # harvest year, as in collect_rows() and every table of the project
  s <- cbind(s, split_setting(s$setting))
  s <- s[, c("GridID", "Year", "tuning_run", "setting", "depth_cm", "soil_water_pct", "window_half_days", "window_shift_days", setdiff(cols, c("GridID", "tuning_run", "setting")))]
  dir.create(out, recursive = TRUE, showWarnings = FALSE)
  zz <- gzfile(of, "w"); utils::write.csv(s, zz, row.names = FALSE); close(zz)
  # check against the W5E5 table of the run
  yc <- utils::read.csv(file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", crop)), stringsAsFactors = FALSE)$yield_col[1]
  wf <- file.path(PKG, ch[2], "w5e5", "w5e5", crop, sprintf("%s_simulated_grid_year.csv.gz", crop)); chk <- NULL
  if (!file.exists(wf) && file.exists(sub("\\.gz$", "", wf))) wf <- sub("\\.gz$", "", wf)                  # 2026-11-13: plain .csv as well
  why <- c(if (!file.exists(wf)) sprintf("no W5E5 table %s", wf), if (!yc %in% names(s)) sprintf("yield column %s not in Summary.OUT", yc))
  if (length(why)) log_msg("  %s %s: CHECK SKIPPED: %s", ch[2], crop, paste(why, collapse = "; "))
  if (!length(why)) { w <- utils::read.csv(if (grepl("\\.gz$", wf)) gzfile(wf) else wf, stringsAsFactors = FALSE)[, c("GridID", "Year", "sim")]
    m <- merge(data.frame(GridID = s$GridID, Year = s$Year, summary_yield = suppressWarnings(as.numeric(s[[yc]]))), w, by = c("GridID", "Year"))
    chk <- data.frame(run = ch[2], crop = crop, cells_in_summary = length(unique(s$GridID)), cells_in_w5e5_table = length(unique(w$GridID)),
                      matched_grid_years = nrow(m), identical_within_1kg_pct = round(100 * mean(abs(m$summary_yield - m$sim) <= 1, na.rm = TRUE), 2),
                      mean_abs_difference_kg = round(mean(abs(m$summary_yield - m$sim), na.rm = TRUE), 2))
    cfile <- file.path(out, "CHECK_against_W5E5_table.csv")
    old <- if (file.exists(cfile)) utils::read.csv(cfile, stringsAsFactors = FALSE) else NULL
    utils::write.csv(rbind(old[!(old$crop == crop), , drop = FALSE], chk), cfile, row.names = FALSE) }
  log_msg("%s %s: %d rows, %d cells, %d settings -> %s%s", ch[2], crop, nrow(s), length(unique(s$GridID)), length(unique(s$setting)), of,
          if (is.null(chk)) "" else sprintf(" | check: %.1f %% of %d grid-years identical to the W5E5 table", chk$identical_within_1kg_pct, chk$matched_grid_years))
}
log_msg("done")
