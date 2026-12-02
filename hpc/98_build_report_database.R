# 98_build_report_database.R - REPORT DATABASES and the MASTER CATALOGUE of all scenario simulations (2026-10-28).
# Same 6-column format as the transfer database used by Report 2 (post_processing_scripts/01_build_database.R):
#   GridID, Yield, scenario, gcm, crop, year      (one row per grid cell, harvest year, scenario and gcm; a failed season = 0)
#   + sowing_doy (sowing day of year of that season; added 2026-11-02, other scripts read the first six columns by name)
#   scenario  w5e5 | historical (= historicalssp245) | historicalLowCO2 (run co2_284: historical at 284 ppm CO2) | hist-nat        gcm  w5e5 | miroc6_<realization>
# Duplicate grid-years (a season crossing 31 December sharing its harvest year): the same rule as 01_build_database.R
# (keep the smaller PDOY + MDAP; on a tie the higher yield).
#
#   Rscript scripts/98_build_report_database.R <PKG_ROOT> [--out=<PKG_ROOT>/database_reports] [--runs=standard,co2_284,...] [--force]
#
# Runs (each only if its folder exists): standard = results_scen_clean with rice from results_scen_clean_rice2 and W5E5 from the
# final run (results_finalrun/validation); every other results_scen_<label> folder (co2_284, adapt_irr, adapt_fert_L2,
# adapt_both_L2, sow_m20 ...) with its own w5e5 folder when present. results_scen_co2380 is ignored.
# Output:  <out>/<run>/<Crop>/<Crop>_grid_year_<scenario>.csv.gz      (existing files are kept unless --force)
#          <out>/CATALOGUE.csv and CATALOGUE.xlsx   MASTER CATALOGUE: one row per run x scenario x realization x crop with the cluster
#                                                   path of its simulation table (csv.gz), its raster folder and number of rasters,
#                                                   and the report database file that contains it
#          <out>/database_summary.csv               rows, gcms, grids, years per database file
suppressMessages(library(data.table))
args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/98_build_report_database.R <PKG_ROOT> [--out=...] [--runs=...] [--force]")
getarg <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
PKG <- normalizePath(pos[1]); OUT <- getarg("out", file.path(PKG, "database_reports")); FORCE <- any(args == "--force")
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
SCEN <- c("historicalssp245" = "historical", "hist-nat" = "hist-nat", "w5e5" = "w5e5")
log_msg <- function(...) { cat(format(Sys.time(), "%H:%M:%S"), sprintf(...), "\n"); flush.console() }
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)

# ---- the runs -------------------------------------------------------------------------------------------------------------
runs <- list()
if (dir.exists(file.path(PKG, "results_scen_clean")))
  runs$standard <- list(dir = "results_scen_clean", crop_dir = if (dir.exists(file.path(PKG, "results_scen_clean_rice2"))) c(Rice = "results_scen_clean_rice2") else character(0), w5e5_final = TRUE)
for (d in list.files(PKG, pattern = "^results_scen_")) {
  if (d %in% c("results_scen_clean", "results_scen_clean_rice2", "results_scen_co2380") || grepl("_old", d) || !dir.exists(file.path(PKG, d))) next   # *_old*: set aside (2026-11-05)
  runs[[sub("^results_scen_", "", d)]] <- list(dir = d, crop_dir = character(0), w5e5_final = FALSE)
}
sel <- getarg("runs", ""); if (nzchar(sel)) runs <- runs[intersect(names(runs), strsplit(sel, ",")[[1]])]
log_msg("runs: %s", paste(sprintf("%s (%s)", names(runs), vapply(runs, `[[`, "", "dir")), collapse = ", "))

finish <- function(dt) {                       # duplicate rule of 01_build_database.R
  key <- c("GridID", "gcm", "year")
  dt[, .cross := .PDOY + .MDAP]; setorderv(dt, c(key, ".cross", "Yield"), c(1L, 1L, 1L, 1L, -1L))
  dup <- duplicated(dt, by = key); nd <- sum(dup); dt <- dt[!dup]
  dt[, sowing_doy := as.integer(round(.PDOY))]   # sowing day of year of the season (2026-11-02: kept for the sowing-date maps)
  dt[, c(".cross", ".PDOY", ".MDAP") := NULL]; setcolorder(dt, c("GridID", "Yield", "scenario", "gcm", "crop", "year", "sowing_doy")); setorder(dt, gcm, GridID, year)
  attr(dt, "n_dup") <- nd; dt
}
read_tab <- function(f, scen_label, gcm, crop) {
  x <- fread(f, select = c("GridID", "Year", "sim", "PDOY", "MDAP"), showProgress = FALSE)
  data.table(GridID = x$GridID, Yield = round(as.numeric(x$sim), 3), scenario = scen_label, gcm = gcm, crop = crop, year = as.integer(x$Year),
             .PDOY = suppressWarnings(as.numeric(x$PDOY)), .MDAP = suppressWarnings(as.numeric(x$MDAP)))
}

cat_rows <- list(); sum_rows <- list()
for (rn in names(runs)) {
  r <- runs[[rn]]
  for (crop in CROPS) {
    src <- if (crop %in% names(r$crop_dir)) r$crop_dir[[crop]] else r$dir
    for (sc in names(SCEN)) {
      lab <- SCEN[[sc]]
      # 2026-10-29 (user): the historical run with CO2 fixed at the pre-industrial 284 ppm is labelled "historicalLowCO2"
      if (grepl("(^|_)co2_", rn) && lab == "historical") lab <- "historicalLowCO2"   # also autosow_co2_284 (2026-11-02)
      of <- file.path(OUT, rn, crop, sprintf("%s_grid_year_%s.csv.gz", crop, lab))
      if (sc == "w5e5" && r$w5e5_final) {          # standard W5E5 = final run
        fs <- file.path(PKG, "results_finalrun", "validation", sprintf("%s_grid_year_sim_obs.csv", crop)); reals <- "w5e5"
        rast <- file.path(PKG, "results_finalrun", "rasters_final", crop)
      } else {
        sdir <- file.path(PKG, src, sc); if (!dir.exists(sdir)) next
        reals <- list.dirs(sdir, recursive = FALSE, full.names = FALSE)
        if (sc != "w5e5") reals <- reals[grepl("^r[0-9]+i", reals)][order(as.integer(sub("^r([0-9]+)i.*$", "\\1", reals[grepl("^r[0-9]+i", reals)])))]
        fs <- file.path(sdir, reals, crop, sprintf("%s_simulated_grid_year.csv.gz", crop))
        rast <- if (sc == "w5e5") rep(NA_character_, length(reals)) else file.path(PKG, src, "rasters", "realizations", sc, reals)
      }
      ok <- file.exists(fs); if (!any(ok)) next
      gcm <- ifelse(reals == "w5e5", "w5e5", paste0("miroc6_", reals))
      cat_rows[[length(cat_rows) + 1L]] <- data.table(run = rn, source_folder = src, scenario = lab, realization = reals, crop = crop,
        simulation_table = fs, table_found = ok, raster_folder = rast,
        n_rasters = vapply(seq_along(rast), function(i) if (is.na(rast[i]) || !dir.exists(rast[i])) 0L else length(list.files(rast[i], pattern = sprintf("^%s_.*\\.tif$", crop))), 1L),
        report_database = of)
      if (file.exists(of) && !FORCE) { log_msg("%-14s %-12s %-10s exists - kept", rn, crop, lab); next }
      dt <- rbindlist(lapply(which(ok), function(i) read_tab(fs[i], lab, gcm[i], crop)))
      dt <- finish(dt)
      dir.create(dirname(of), recursive = TRUE, showWarnings = FALSE); fwrite(dt, of, compress = "gzip")
      sum_rows[[length(sum_rows) + 1L]] <- data.table(run = rn, crop = crop, scenario = lab, rows = nrow(dt), gcms = uniqueN(dt$gcm), grids = uniqueN(dt$GridID),
        year_min = min(dt$year), year_max = max(dt$year), duplicates_removed = attr(dt, "n_dup"), missing_tables = sum(!ok), file = of)
      log_msg("%-14s %-12s %-10s %9d rows, %2d gcm, %4d grids, %d-%d%s", rn, crop, lab, nrow(dt), uniqueN(dt$gcm), uniqueN(dt$GridID), min(dt$year), max(dt$year),
              if (sum(!ok)) sprintf("  (%d tables MISSING)", sum(!ok)) else "")
      rm(dt); invisible(gc())
    }
  }
}
catl <- rbindlist(cat_rows); fwrite(catl, file.path(OUT, "CATALOGUE.csv"))
if (length(sum_rows)) { s <- rbindlist(sum_rows); sf <- file.path(OUT, "database_summary.csv")
  if (file.exists(sf)) { o <- fread(sf); s <- rbind(o[!paste(run, crop, scenario) %in% paste(s$run, s$crop, s$scenario)], s) }; fwrite(s, sf) }
if (requireNamespace("writexl", quietly = TRUE)) {
  overview <- catl[, .(realizations = .N, tables_found = sum(table_found), rasters = sum(n_rasters > 0), source_folder = source_folder[1],
                       report_database = report_database[1]), by = .(run, scenario, crop)]
  writexl::write_xlsx(list(overview = overview, all_simulations = catl), file.path(OUT, "CATALOGUE.xlsx"))
}
log_msg("catalogue: %d simulation tables (%d found) -> %s", nrow(catl), sum(catl$table_found), file.path(OUT, "CATALOGUE.xlsx"))
log_msg("done")
