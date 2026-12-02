# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-13
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/98b_build_combined_database.R
# =============================================================================
# ONE DATABASE OF ALL SIMULATIONS: both sowing types, every run (standard, CO2, adaptations, sowing shifts), every scenario (factual,
# counterfactual, low CO2, W5E5), every realization and crop, in one table with columns that say what each row is. Built from the
# report databases of 98_build_report_database.R (database_reports/<run>/<Crop>/<Crop>_grid_year_<scenario>.csv.gz: harvest year,
# duplicates already removed, failed season = 0); nothing there is changed.
#
# Three files with the same descriptive columns, from the most detailed to the smallest:
#   ALL_SIMULATIONS_grid_year_realization.csv.gz   one row per grid cell x year x realization (all detail; for R / Python / DuckDB)
#   ALL_SIMULATIONS_grid_year_ensemble.csv.gz      one row per grid cell x year: mean, median, sd, p10, p90 over the realizations
#   ALL_SIMULATIONS_country_year.csv               one row per country x year: grid-cell mean per realization, then mean and sd over
#                                                  the realizations (small; opens in Excel)
#   COLUMNS.csv                                    what every column means;  ROW_COUNTS.csv  rows per sowing type x run x scenario x crop
#
# Columns: sowing_type, run, adaptation, irrigation, nitrogen, sowing_rule, sowing_shift_days, co2, scenario, forcing, gcm, realization,
#          crop, country, province, GridID, lon, lat, year, yield_kg_ha, sowing_doy   (ensemble and country files: statistics instead of
#          yield_kg_ha and sowing_doy, no gcm/realization)
#
#   Rscript scripts/98b_build_combined_database.R <PKG_ROOT> [--db=<PKG_ROOT>/database_reports] [--out=<db>/combined]
#           [--levels=realization,ensemble,country] [--runs=standard,autosow_std,...] [--force]
suppressMessages(library(data.table))
args <- commandArgs(trailingOnly = TRUE); pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/98b_build_combined_database.R <PKG_ROOT> [--levels=realization,ensemble,country] [--force]")
getarg <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
PKG <- normalizePath(pos[1]); DB <- getarg("db", file.path(PKG, "database_reports")); OUT <- getarg("out", file.path(DB, "combined"))
LEVELS <- strsplit(getarg("levels", "realization,ensemble,country"), ",")[[1]]; FORCE <- "--force" %in% args
log_msg <- function(...) { cat(format(Sys.time(), "%H:%M:%S"), sprintf(...), "\n"); flush.console() }
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")

# ---- what each report database folder is ---------------------------------------------------------------------------------
RUNS <- rbindlist(list(
  list("standard",              "fixed",     "standard",         "none",                           "calibrated", "calibrated", "calibrated fixed date per province",            0L,  "historical CO2"),
  list("co2_284",               "fixed",     "historicalLowCO2", "none",                           "calibrated", "calibrated", "calibrated fixed date per province",            0L,  "284 ppm"),
  list("adapt_irr",             "fixed",     "adapt_irr",        "supplemental irrigation",        "supplemental", "calibrated", "calibrated fixed date per province",          0L,  "historical CO2"),
  list("adapt_fert_L2",         "fixed",     "adapt_fert_L2",    "nitrogen level 2",               "calibrated", "L2",         "calibrated fixed date per province",            0L,  "historical CO2"),
  list("adapt_both_L2",         "fixed",     "adapt_both_L2",    "irrigation + nitrogen level 2",  "supplemental", "L2",       "calibrated fixed date per province",            0L,  "historical CO2"),
  list("sow_m20",               "fixed",     "sow_m20",          "sowing 20 days earlier",         "calibrated", "calibrated", "calibrated fixed date shifted",                -20L, "historical CO2"),
  list("sow_m10",               "fixed",     "sow_m10",          "sowing 10 days earlier",         "calibrated", "calibrated", "calibrated fixed date shifted",                -10L, "historical CO2"),
  list("sow_p10",               "fixed",     "sow_p10",          "sowing 10 days later",           "calibrated", "calibrated", "calibrated fixed date shifted",                 10L, "historical CO2"),
  list("sow_p20",               "fixed",     "sow_p20",          "sowing 20 days later",           "calibrated", "calibrated", "calibrated fixed date shifted",                 20L, "historical CO2"),
  list("autosow_std",           "automatic", "standard",         "none",                           "calibrated", "calibrated", "automatic, best-fit setting per cell",          NA, "historical CO2"),
  list("autosow_co2_284",       "automatic", "historicalLowCO2", "none",                           "calibrated", "calibrated", "automatic, best-fit setting per cell",          NA, "284 ppm"),
  list("autosow_adapt_irr",     "automatic", "adapt_irr",        "supplemental irrigation",        "supplemental", "calibrated", "automatic, best-fit setting per cell",        NA, "historical CO2"),
  list("autosow_adapt_fert_L2", "automatic", "adapt_fert_L2",    "nitrogen level 2",               "calibrated", "L2",         "automatic, best-fit setting per cell",          NA, "historical CO2"),
  list("autosow_adapt_both_L2", "automatic", "adapt_both_L2",    "irrigation + nitrogen level 2",  "supplemental", "L2",       "automatic, best-fit setting per cell",          NA, "historical CO2"),
  list("adapt_autosow",         "automatic", "adapt_sowing",     "automatic sowing, highest-yield setting", "calibrated", "calibrated", "automatic, highest-yield setting per cell", NA, "historical CO2")))
setnames(RUNS, c("db_folder", "sowing_type", "run", "adaptation", "irrigation", "nitrogen", "sowing_rule", "sowing_shift_days", "co2"))
RUNS <- RUNS[dir.exists(file.path(DB, db_folder))]
sel <- getarg("runs", ""); if (nzchar(sel)) RUNS <- RUNS[db_folder %in% strsplit(sel, ",")[[1]]]
other <- setdiff(list.dirs(DB, recursive = FALSE, full.names = FALSE), c(RUNS$db_folder, "combined", "clean_rice2"))
other <- other[!grepl("_old", other)]
if (length(other) && !nzchar(sel)) log_msg("NOTE: report database folders not described in RUNS and left out: %s", paste(other, collapse = ", "))
FORCING <- c(historical = "factual", `hist-nat` = "counterfactual", historicalLowCO2 = "factual, CO2 284 ppm", w5e5 = "observed weather (W5E5)")
adm <- fread(file.path(PKG, "inputs", "lookup", "grid_admin_lookup.csv"), select = c("GridID", "lon", "lat", "country_shp", "region"))
setnames(adm, c("country_shp", "region"), c("country", "province"))
META <- c("sowing_type", "run", "adaptation", "irrigation", "nitrogen", "sowing_rule", "sowing_shift_days", "co2", "scenario", "forcing")
SITE <- c("crop", "country", "province", "GridID", "lon", "lat")

dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
FILES <- c(realization = "ALL_SIMULATIONS_grid_year_realization.csv.gz", ensemble = "ALL_SIMULATIONS_grid_year_ensemble.csv.gz", country = "ALL_SIMULATIONS_country_year.csv")
for (lv in LEVELS) if (file.exists(file.path(OUT, FILES[[lv]])) && !FORCE) { log_msg("%s exists - use --force to rebuild", FILES[[lv]]); LEVELS <- setdiff(LEVELS, lv) }
if (!length(LEVELS)) quit(save = "no")
TMP <- file.path(OUT, ".parts"); unlink(TMP, recursive = TRUE); dir.create(TMP)
log_msg("runs: %s | levels: %s", paste(RUNS$db_folder, collapse = ", "), paste(LEVELS, collapse = ","))

q <- function(x, p) as.numeric(quantile(x, p, na.rm = TRUE, names = FALSE))
k <- 0L; cnt <- list(); ctry <- list()
for (i in seq_len(nrow(RUNS))) { R <- RUNS[i]
  for (crop in CROPS) for (f in Sys.glob(file.path(DB, R$db_folder, crop, sprintf("%s_grid_year_*.csv.gz", crop)))) {
    x <- fread(f, showProgress = FALSE); if (!nrow(x)) next
    k <- k + 1L
    x[, realization := fifelse(gcm == "w5e5", "w5e5", sub("^miroc6_", "", gcm))][, gcm := fifelse(gcm == "w5e5", "w5e5", "MIROC6")]
    for (m in setdiff(names(RUNS), "db_folder")) set(x, j = m, value = R[[m]])
    x[, forcing := FORCING[scenario]]
    x <- adm[x, on = "GridID"]
    setnames(x, "Yield", "yield_kg_ha")
    if (!"sowing_doy" %in% names(x)) x[, sowing_doy := NA_integer_]
    setcolorder(x, c(META, "gcm", "realization", SITE, "year", "yield_kg_ha", "sowing_doy"))
    cnt[[k]] <- data.table(R[, META[1:8], with = FALSE], scenario = x$scenario[1], crop = crop, rows = nrow(x), realizations = uniqueN(x$realization),
                           grids = uniqueN(x$GridID), year_min = min(x$year), year_max = max(x$year), source = f)
    if ("realization" %in% LEVELS) fwrite(x, file.path(TMP, sprintf("r_%04d.csv.gz", k)), col.names = k == 1L, compress = "gzip")
    if ("ensemble" %in% LEVELS) {
      e <- x[, .(n_realizations = .N, yield_mean = round(mean(yield_kg_ha), 1), yield_median = round(median(yield_kg_ha), 1),
                 yield_sd = round(sd(yield_kg_ha), 1), yield_p10 = round(q(yield_kg_ha, .1), 1), yield_p90 = round(q(yield_kg_ha, .9), 1),
                 failed_pct = round(100 * mean(yield_kg_ha <= 0), 1), sowing_doy_mean = round(mean(sowing_doy, na.rm = TRUE), 1)),
             by = c(META, SITE, "year")]
      fwrite(e, file.path(TMP, sprintf("e_%04d.csv.gz", k)), col.names = k == 1L, compress = "gzip") }
    if ("country" %in% LEVELS) {
      cr <- x[!is.na(country), .(y = mean(yield_kg_ha), doy = mean(sowing_doy, na.rm = TRUE), n_grids = .N), by = c(META, "crop", "country", "year", "realization")]
      ctry[[k]] <- cr[, .(n_realizations = .N, n_grids = max(n_grids), yield_mean = round(mean(y), 1), yield_sd = round(sd(y), 1),
                          yield_min = round(min(y), 1), yield_max = round(max(y), 1), sowing_doy_mean = round(mean(doy, na.rm = TRUE), 1)),
                      by = c(META, "crop", "country", "year")] }
    log_msg("%-22s %-11s %-17s %10s rows", R$db_folder, crop, x$scenario[1], format(nrow(x), big.mark = ","))
    rm(x); invisible(gc()) } }
if (!k) stop("no report database files found under ", DB)

# ---- join the parts (gzip members can be concatenated: the result is one valid .csv.gz) --------------------------------------
join_parts <- function(prefix, target) { parts <- sort(list.files(TMP, sprintf("^%s_[0-9]+\\.csv\\.gz$", prefix), full.names = TRUE))
  tmp <- paste0(target, ".tmp"); unlink(tmp)
  for (p in parts) file.append(tmp, p)
  file.rename(tmp, target); log_msg("%s (%.2f GB)", basename(target), file.size(target) / 1e9) }
if ("realization" %in% LEVELS) join_parts("r", file.path(OUT, FILES[["realization"]]))
if ("ensemble" %in% LEVELS) join_parts("e", file.path(OUT, FILES[["ensemble"]]))
if ("country" %in% LEVELS) { fwrite(rbindlist(ctry), file.path(OUT, FILES[["country"]])); log_msg("%s: %s rows", FILES[["country"]], format(sum(vapply(ctry, nrow, 1L)), big.mark = ",")) }
unlink(TMP, recursive = TRUE)
fwrite(rbindlist(cnt), file.path(OUT, "ROW_COUNTS.csv"))

fwrite(data.table(column = c(META, "gcm", "realization", SITE, "year", "yield_kg_ha", "sowing_doy",
                             "n_realizations", "yield_mean", "yield_median", "yield_sd", "yield_p10", "yield_p90", "yield_min", "yield_max", "failed_pct", "sowing_doy_mean", "n_grids"),
  meaning = c("fixed = calibrated fixed sowing date per province; automatic = sown by soil moisture inside a window around the FAO date (best setting per grid cell)",
              "standard, historicalLowCO2, adapt_irr, adapt_fert_L2, adapt_both_L2, adapt_sowing (automatic only), sow_m20/m10/p10/p20 (fixed only)",
              "the adaptation of the run in words (none for standard and historicalLowCO2)",
              "calibrated = water practice of the calibration (rainfed; rice: practice per province); supplemental = supplemental irrigation",
              "calibrated = fertiliser of the calibration; L2 = nitrogen level 2",
              "how the sowing day is set", "shift of the fixed sowing date in days (negative = earlier); empty for automatic sowing",
              "CO2 of the run: historical CO2 or held at 284 ppm",
              "historical (MIROC6 all forcing), hist-nat (MIROC6 natural forcing only), historicalLowCO2 (historical weather, CO2 284 ppm), w5e5 (observed weather 1979-2017)",
              "factual / counterfactual / factual with low CO2 / observed weather",
              "MIROC6 or w5e5", "MIROC6 realization r1i1p1f1 ... r50i1p1f1, or w5e5",
              "crop (Cassava: fixed planting date in every run; yield as fresh roots)", "country", "province (admin level 1)", "0.5 degree grid cell id",
              "cell centre longitude", "cell centre latitude", "harvest year",
              "simulated yield, kg/ha (0 = failed season)", "sowing day of year of the season",
              "number of realizations behind the statistics (1 for w5e5)", "mean over the realizations (failed seasons count as 0)", "median over the realizations",
              "standard deviation over the realizations", "10th percentile over the realizations", "90th percentile over the realizations",
              "country file: lowest realization mean", "country file: highest realization mean", "share of realizations with a failed season (yield 0), %",
              "mean sowing day of year", "country file: number of grid cells averaged (unweighted mean of the cells)")),
  file.path(OUT, "COLUMNS.csv"))
log_msg("done: %s", OUT)
