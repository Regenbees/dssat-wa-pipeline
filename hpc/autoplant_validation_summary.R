# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_validation_summary.R
# =============================================================================
# Validation of automatic sowing (job_autoplant_validation.sbatch): calibrated best combinations, all cells, W5E5 1979-2017.
# For each version (fixed_date, auto_5cm, auto_10cm):
#   sowing    share sown by the soil condition / forced on the last day of the window, share sown on the first day,
#             mean difference to the calibrated sowing date, share of failed seasons (yield 0)
#   accuracy  simulated against reported yield (OBS_FILE, as in the calibration): pooled R2, r, d, NSE, nRMSE, PBIAS,
#             median d per cell (>= 8 years) and per province
# overall, by zone and by country, plus every province and every season.
#   Rscript scripts/autoplant_validation_summary.R <package root> [--crop=Maize]
# Writes results_autoplant/validation/: VALIDATION_SUMMARY.txt, validation_overall.csv, validation_by_zone.csv,
#   validation_by_country.csv, validation_by_province.csv, validation_seasons.csv.gz (cell, year, version, sowing day, yield)
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CROP <- opt("crop", "Maize")
source(file.path(PKG, "scripts", "hpc_common.R"))
ROOT <- file.path(PKG, "results_autoplant", "validation")
VERSIONS <- c("fixed_date", "auto_5cm", "auto_10cm"); HALF <- 15
db <- utils::read.csv(file.path(PKG, "calibration_db", "autoplant", sprintf("%s_validation_db.csv", CROP)), stringsAsFactors = FALSE)
cells <- utils::read.csv(file.path(PKG, "calibration_db", "autoplant", sprintf("%s_validation_cells.csv", CROP)), stringsAsFactors = FALSE)
# calibrated sowing day of every cell = sowing file date + the sow_offset of its run (as prepare_row computes it)
cells$cal_doy <- pmax(1L, pmin(365L, as.integer(wv$sowing_doy[match(cells$GridID, wv$GridID)] + db$sow_offset[match(cells$run_id, db$run_id)])))
i <- match(cells$GridID, adm$GridID)
cells$country <- adm$country_shp[i]
cells$zone <- as.character(cut(adm$lat[i], c(-Inf, 8, 11, 14, Inf), labels = c("Humid coast (<8N)", "Guinea savanna (8-11N)", "Sudan savanna (11-14N)", "Sahel (>14N)")))
obs <- load_obs()
message("observations: ", Sys.getenv("OBS_FILE", "observations_dedup.csv"), ", ", nrow(obs), " cell-years")

all <- list()
for (v in VERSIONS) {
  dirs <- list.dirs(file.path(ROOT, v, CROP, "summary_out"), recursive = FALSE)
  if (!length(dirs)) { message("no output for ", v); next }
  s <- collect_rows(dirs, "HWAM")
  s <- merge(s, cells[, c("GridID", "cal_doy", "region_cell", "filled", "country", "zone")], by = "GridID")
  s$how <- if (v == "fixed_date") ifelse(is.finite(s$PDOY), "fixed_date", "not_sown") else
           ifelse(!is.finite(s$PDOY), "not_sown", ifelse(s$PDOY >= s$cal_doy + HALF, "forced", "by_condition"))
  s$day_in_window <- s$PDOY - (s$cal_doy - HALF)
  s$failed <- !is.finite(s$sim) | s$sim <= 0
  s$version <- v
  all[[v]] <- s
}
S <- do.call(rbind, all)
S <- merge(S, obs[, c("GridID", "Year", "yield")], by = c("GridID", "Year"), all.x = TRUE)

stat <- function(z) {
  m <- z[is.finite(z$yield) & !z$failed, ]                     # failed seasons are dropped, as in the calibration scoring
  mt <- if (nrow(m) >= 10) metrics_of(m$sim, m$yield) else stats::setNames(rep(NA_real_, 8), c("R2", "r", "d", "MAE", "RMSE", "nRMSE", "NSE", "PBIAS"))
  dc <- if (nrow(m)) vapply(split(m, m$GridID), function(q) if (nrow(q) >= 8) metrics_of(q$sim, q$yield)[["d"]] else NA_real_, 0) else NA
  auto <- z$version[1] != "fixed_date"
  data.frame(seasons = nrow(z),
    pct_by_condition = round(100 * mean(z$how == "by_condition"), 1), pct_forced = round(100 * mean(z$how == "forced"), 1),
    pct_sown_day0 = if (auto) round(100 * mean(z$how == "by_condition" & z$day_in_window == 0, na.rm = TRUE), 1) else NA,
    mean_days_vs_calibrated = round(mean(z$PDOY - z$cal_doy, na.rm = TRUE), 1), pct_failed = round(100 * mean(z$failed), 1),
    mean_sim_all = round(mean(z$sim[!z$failed])), pairs = nrow(m), mean_sim_matched = round(mean(m$sim)), mean_obs = round(mean(m$yield)),
    R2 = round(mt[["R2"]], 3), r = round(mt[["r"]], 3), d = round(mt[["d"]], 3), NSE = round(mt[["NSE"]], 3),
    nRMSE = round(mt[["nRMSE"]], 1), PBIAS = round(mt[["PBIAS"]], 1), d_median_cell = round(stats::median(dc, na.rm = TRUE), 3))
}
by <- function(keys) {
  k <- interaction(S[, c("version", keys)], drop = TRUE, sep = "|")
  out <- do.call(rbind, lapply(split(S, k), function(z) cbind(z[1, c("version", keys), drop = FALSE], stat(z))))
  rownames(out) <- NULL
  if (length(keys)) out[order(out[[keys[1]]], match(out$version, VERSIONS)), ] else out[order(match(out$version, VERSIONS)), ]
}
ov <- by(character(0)); ov <- ov[match(VERSIONS, ov$version), ]; ov <- ov[!is.na(ov$version), ]
zn <- by("zone"); ct <- by("country"); pv <- by("region_cell")
pv_d <- stats::reshape(pv[, c("region_cell", "version", "d", "r", "pairs")], idvar = "region_cell", timevar = "version", direction = "wide")
utils::write.csv(ov, file.path(ROOT, "validation_overall.csv"), row.names = FALSE)
utils::write.csv(zn, file.path(ROOT, "validation_by_zone.csv"), row.names = FALSE)
utils::write.csv(ct, file.path(ROOT, "validation_by_country.csv"), row.names = FALSE)
utils::write.csv(pv_d, file.path(ROOT, "validation_by_province.csv"), row.names = FALSE)
gz <- gzfile(file.path(ROOT, "validation_seasons.csv.gz"), "w")
utils::write.csv(S[, c("version", "GridID", "Year", "region_cell", "country", "zone", "filled", "cal_doy", "PDOY", "how", "sim", "yield")], gz, row.names = FALSE); close(gz)

tx <- file.path(ROOT, "VALIDATION_SUMMARY.txt"); sink(tx)
cat(sprintf("Automatic sowing with the calibrated best combinations, %s, W5E5 1979-2017, all %d cells (%d filled from the nearest province) (Ponraj, %s)\n",
            CROP, nrow(cells), sum(cells$filled), format(Sys.Date())))
cat(sprintf("Window = calibrated sowing date +/- %d days, forced on its last day; soil water >= 20 %% of available water in the top 5 or 10 cm.\n", HALF))
cat(sprintf("Observed yield: %s. Failed seasons (yield 0) are left out of the accuracy, as in the calibration.\n\n", Sys.getenv("OBS_FILE", "observations_dedup.csv")))
cat("Sowing:\n"); print(ov[, c("version", "seasons", "pct_by_condition", "pct_forced", "pct_sown_day0", "mean_days_vs_calibrated", "pct_failed", "mean_sim_all")], row.names = FALSE)
cat("\nAccuracy against reported yield:\n"); print(ov[, c("version", "pairs", "mean_sim_matched", "mean_obs", "R2", "r", "d", "NSE", "nRMSE", "PBIAS", "d_median_cell")], row.names = FALSE)
pd <- pv_d[is.finite(pv_d$d.fixed_date), ]
for (a in intersect(c("auto_5cm", "auto_10cm"), VERSIONS)) if (paste0("d.", a) %in% names(pd))
  cat(sprintf("\n%s: d per province higher than the fixed date in %d of %d provinces (median d %.3f against %.3f)", a,
              sum(pd[[paste0("d.", a)]] > pd$d.fixed_date, na.rm = TRUE), sum(is.finite(pd[[paste0("d.", a)]])),
              stats::median(pd[[paste0("d.", a)]], na.rm = TRUE), stats::median(pd$d.fixed_date)))
cat("\n\nBy zone:\n"); print(zn[, c("zone", "version", "pct_forced", "pct_sown_day0", "mean_days_vs_calibrated", "pct_failed", "mean_sim_all", "pairs", "d", "r", "PBIAS")], row.names = FALSE)
cat("\nBy country: validation_by_country.csv; by province: validation_by_province.csv; every season: validation_seasons.csv.gz\n")
sink(); cat(readLines(tx), sep = "\n")
