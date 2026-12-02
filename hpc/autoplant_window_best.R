# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_window_best.R
# =============================================================================
# After the window tuning (autoplant_window_build.R): the best check depth and window shift of every province, and the
# validation of the assembled result (every province with its best automatic-sowing setting) against the fixed calibrated
# sowing date of the validation run.
#   Choice (--criterion): R2 (default, 2026-11-01) = the candidate with the highest R2 against the reported yield, among
#   those whose |PBIAS| is at most --max-bias-increase (default 10) percentage points above the fixed date's; or
#   composite = within each province (at least 8 matched years) the candidates are ranked by the composite score of the
#   calibration (d 0.3, r 0.3, MAE 0.2, nRMSE 0.2). Provinces without enough observations take the most frequent winner.
#   Validation: all cells, reported yield of OBS_FILE, failed seasons (yield 0) left out (as VALIDATION_SUMMARY.txt).
#   Rscript scripts/autoplant_window_best.R <package root> [--crop=Maize] [--criterion=R2|composite] [--max-bias-increase=10]
#   Output names carry _R2 for the R2 choice (none for composite, as in the first run).
# Writes results_autoplant/window/<Crop>/: BEST_WINDOW_SUMMARY.txt, best_window_by_province.csv (winner, its accuracy and
#   the fixed date's), BEST_AUTOSOW_<Crop>.csv (the final setting of every province: coefficients, nitrogen, density,
#   calibrated sowing offset, check depth, soil water threshold, window shift), candidates_by_province.csv, assembled_by_zone.csv,
#   assembled_seasons.csv.gz
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CROP <- opt("crop", "Maize"); HALF <- 15
CRIT <- opt("criterion", "R2"); MAXB <- as.numeric(opt("max-bias-increase", "10"))
if (!CRIT %in% c("R2", "composite")) stop("--criterion must be R2 or composite")
SUF <- if (CRIT == "composite") "" else paste0("_", CRIT)
fn <- function(base, ext) sprintf("%s%s.%s", base, SUF, ext)
source(file.path(PKG, "scripts", "hpc_common.R")); source(file.path(PKG, "scripts", "hpc_ranking.R"))
RD <- file.path(PKG, "results_autoplant", "window", CROP); VD <- file.path(PKG, "results_autoplant", "validation", "fixed_date", CROP)
od <- file.path(PKG, "calibration_db", "autoplant")
v <- utils::read.csv(file.path(od, sprintf("%s_validation_db.csv", CROP)), stringsAsFactors = FALSE)
w <- utils::read.csv(file.path(od, sprintf("%s_window_db.csv", CROP)), stringsAsFactors = FALSE)
pars <- names(v)[(which(names(v) == "cultivar_name") + 1):(which(names(v) == "fert_level") - 1)]

# ---- candidates and winners ---------------------------------------------------------------------------------------
cand <- read_all(file.path(RD, "subnational"), "\\.csv$"); names(cand)[names(cand) == "unit"] <- "region"
cand <- merge(cand, w[, c("run_id", "base_run", "auto_ph2od", "auto_ph2ol", "win_shift")], by = "run_id")
cand <- cand[cand$region == v$region[match(cand$base_run, v$run_id)] & is.finite(cand$d) & is.finite(cand$n_years) & cand$n_years >= 8, ]
utils::write.csv(cand, file.path(RD, "candidates_by_province.csv"), row.names = FALSE)
fx <- read_all(file.path(VD, "subnational"), "\\.csv$"); names(fx)[names(fx) == "unit"] <- "region"
fx <- fx[fx$region == v$region[match(fx$run_id, v$run_id)], c("region", "R2", "d", "r", "nRMSE", "PBIAS", "sim_mean")]
names(fx)[-1] <- paste0(names(fx)[-1], "_fixed")
pick <- function(z) {
  if (CRIT == "composite") { z$score <- composite_score(z); return(z[which.min(z$score), ]) }
  pf <- fx$PBIAS_fixed[match(z$region[1], fx$region)]
  ok <- if (is.finite(pf)) is.finite(z$PBIAS) & abs(z$PBIAS) <= abs(pf) + MAXB else rep(TRUE, nrow(z))
  if (!any(ok)) ok <- rep(TRUE, nrow(z))                   # no candidate within the bias limit: the bias limit is dropped
  z <- z[ok & is.finite(z$R2), ]; z[which.max(z$R2), ]
}
win <- do.call(rbind, lapply(split(cand, cand$region), pick))
best <- merge(win[, c("region", "base_run", "run_id", "auto_ph2od", "auto_ph2ol", "win_shift", "n_years", "obs_mean", "sim_mean", "R2", "d", "r", "nRMSE", "PBIAS")], fx, by = "region", all.x = TRUE)
best$d_gain <- best$d - best$d_fixed
utils::write.csv(best, file.path(RD, fn("best_window_by_province", "csv")), row.names = FALSE)

# final setting of every province (provinces without enough observations: most frequent winner)
key <- paste(best$auto_ph2od, best$auto_ph2ol, best$win_shift); top <- names(sort(table(key), decreasing = TRUE))[1]
dflt <- as.numeric(strsplit(top, " ")[[1]])
fin <- v[, intersect(c("region", "run_id", pars, "fert_abs_kg", "fert_factor", "density_pct", "sow_offset"), names(v))]
k <- match(fin$run_id, best$base_run)
fin$check_depth_cm <- ifelse(is.na(k), dflt[1], best$auto_ph2od[k]); fin$soil_water_pct <- ifelse(is.na(k), dflt[2], best$auto_ph2ol[k])
fin$window_shift_days <- ifelse(is.na(k), dflt[3], best$win_shift[k])
fin$chosen_by <- ifelse(is.na(k), "most frequent winner (too few observations)", "validation against reported yield")
fin$window <- "calibrated sowing date + window_shift_days, +/- 15 days; soil water >= soil_water_pct % of available water over check_depth_cm; forced on the last day"
names(fin)[names(fin) == "run_id"] <- "validation_run"
utils::write.csv(fin, file.path(RD, fn(sprintf("BEST_AUTOSOW_%s", CROP), "csv")), row.names = FALSE)

# ---- assembled validation: every province with its chosen setting, against the fixed date -------------------------
chosen <- w$run_id[match(paste(fin$validation_run, fin$check_depth_cm, fin$soil_water_pct, fin$window_shift_days), paste(w$base_run, w$auto_ph2od, w$auto_ph2ol, w$win_shift))]
rd <- function(dir, rid, shift) { s <- collect_rows(file.path(dir, "summary_out", rid), "HWAM"); if (is.null(s)) return(NULL); s$run <- rid; s }
A <- do.call(rbind, Map(function(rid, base) { s <- rd(RD, rid); if (!is.null(s)) s$base_run <- base; s }, chosen, fin$validation_run))
Fx <- do.call(rbind, lapply(fin$validation_run, function(rid) { s <- rd(VD, rid); if (!is.null(s)) s$base_run <- rid; s }))
A$version <- "auto_best"; Fx$version <- "fixed_date"
S <- rbind(A[, c("version", "base_run", "GridID", "Year", "sim", "PDOY")], Fx[, c("version", "base_run", "GridID", "Year", "sim", "PDOY")])
S$cal_doy <- pmax(1L, pmin(365L, as.integer(wv$sowing_doy[match(S$GridID, wv$GridID)] + v$sow_offset[match(S$base_run, v$run_id)])))
S$shift <- ifelse(S$version == "auto_best", fin$window_shift_days[match(S$base_run, fin$validation_run)], 0)
S$forced <- S$version == "auto_best" & is.finite(S$PDOY) & S$PDOY >= S$cal_doy + S$shift + HALF
S$failed <- !is.finite(S$sim) | S$sim <= 0
i <- match(S$GridID, adm$GridID); S$region <- adm$region[i]
S$zone <- as.character(cut(adm$lat[i], c(-Inf, 8, 11, 14, Inf), labels = c("Humid coast (<8N)", "Guinea savanna (8-11N)", "Sudan savanna (11-14N)", "Sahel (>14N)")))
obs <- load_obs(); S <- merge(S, obs[, c("GridID", "Year", "yield")], by = c("GridID", "Year"), all.x = TRUE)
stat <- function(z) {
  m <- z[is.finite(z$yield) & !z$failed, ]; mt <- metrics_of(m$sim, m$yield)
  dp <- vapply(split(m, m$region), function(q) if (nrow(q) >= 8) metrics_of(q$sim, q$yield)[["d"]] else NA_real_, 0)
  data.frame(seasons = nrow(z), pct_forced = round(100 * mean(z$forced), 1), pct_failed = round(100 * mean(z$failed), 1),
             mean_days_vs_calibrated = round(mean(z$PDOY - z$cal_doy, na.rm = TRUE), 1), mean_sim = round(mean(z$sim[!z$failed])),
             pairs = nrow(m), R2 = round(mt[["R2"]], 3), r = round(mt[["r"]], 3), d = round(mt[["d"]], 3), NSE = round(mt[["NSE"]], 3),
             nRMSE = round(mt[["nRMSE"]], 1), PBIAS = round(mt[["PBIAS"]], 1), d_median_province = round(stats::median(dp, na.rm = TRUE), 3))
}
ov <- do.call(rbind, lapply(c("fixed_date", "auto_best"), function(x) cbind(version = x, stat(S[S$version == x, ]))))
zn <- do.call(rbind, lapply(split(S, interaction(S$zone, S$version, drop = TRUE)), function(z) cbind(zone = z$zone[1], version = z$version[1], stat(z))))
zn <- zn[order(zn$zone, zn$version != "fixed_date"), ]
utils::write.csv(zn, file.path(RD, fn("assembled_by_zone", "csv")), row.names = FALSE)
gz <- gzfile(file.path(RD, fn("assembled_seasons", "csv.gz")), "w"); utils::write.csv(S, gz, row.names = FALSE); close(gz)

tx <- file.path(RD, fn("BEST_WINDOW_SUMMARY", "txt")); sink(tx)
cat(sprintf("Best automatic-sowing window per province, %s, calibrated coefficients kept (Ponraj, %s)\n", CROP, format(Sys.Date())))
cat(if (CRIT == "R2") sprintf("Choice: highest R2 against the reported yield, |PBIAS| at most %g points above the fixed date's.\n", MAXB) else "Choice: composite score (d 0.3, r 0.3, MAE 0.2, nRMSE 0.2).\n")
cat(sprintf("Candidates: check depth %s cm x soil water %s %% x window shift %s days (window = calibrated date + shift, +/- 15 days, forced on the last day).\n",
            paste(sort(unique(w$auto_ph2od)), collapse = "/"), paste(sort(unique(w$auto_ph2ol)), collapse = "/"), paste(sort(unique(w$win_shift)), collapse = "/")))
cat(sprintf("Provinces chosen by validation: %d; by the most frequent winner (%g cm, %g %%, %+d d): %d. Observed yield: %s\n\n",
            nrow(best), dflt[1], dflt[2], as.integer(dflt[3]), sum(fin$chosen_by != "validation against reported yield"), Sys.getenv("OBS_FILE", "observations_dedup.csv")))
cat("Winners (provinces): depth and soil water x window shift\n"); print(table(depth_threshold = paste0(best$auto_ph2od, " cm >= ", best$auto_ph2ol, " %"), shift_days = best$win_shift))
cat("\nWinners by depth:\n"); print(table(best$auto_ph2od)); cat("Winners by soil water threshold (%):\n"); print(table(best$auto_ph2ol))
cat(sprintf("\nPer province: R2 auto best %.3f against %.3f fixed (median)", stats::median(best$R2), stats::median(best$R2_fixed, na.rm = TRUE)))
cat(sprintf("\nPer province: best automatic d higher than the fixed date in %d of %d provinces; median d %.3f (auto best) against %.3f (fixed)\n",
            sum(best$d_gain > 0, na.rm = TRUE), sum(is.finite(best$d_gain)), stats::median(best$d), stats::median(best$d_fixed, na.rm = TRUE)))
cat("\nAssembled result, all cells:\n"); print(ov, row.names = FALSE)
cat("\nBy zone:\n"); print(zn[, c("zone", "version", "pct_forced", "pct_failed", "mean_days_vs_calibrated", "mean_sim", "pairs", "d", "r", "PBIAS")], row.names = FALSE)
cat(sprintf("\nFinal setting of every province: %s; winners with accuracy: %s\n", fn(sprintf("BEST_AUTOSOW_%s", CROP), "csv"), fn("best_window_by_province", "csv")))
sink(); cat(readLines(tx), sep = "\n")
