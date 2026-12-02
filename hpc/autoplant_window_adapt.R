# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-01
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_window_adapt.R
# =============================================================================
# ADAPTATION CHOICE of the automatic-sowing window (no new simulation; reads the window-tuning runs): for every province,
# the candidate (check depth x soil water x window shift) with the HIGHEST MEAN SIMULATED YIELD, W5E5 1979-2017, over all
# its cells and seasons; failed seasons count as zero yield, so a window that often fails is penalised. No observations are
# needed, so every province gets its own choice. (The calibration choice - highest R2 against reported yield - is made by
# autoplant_window_best.R; this one is for the adaptation scenario.)
#   Rscript scripts/autoplant_window_adapt.R <package root> [--crop=Maize] [--cores=8] [--calib=R2]
# Writes results_autoplant/window/<Crop>/: ADAPT_AUTOSOW_<Crop>.csv (setting of every province), ADAPT_WINDOW_SUMMARY.txt,
#   adapt_candidates.csv (mean yield of every candidate)
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CROP <- opt("crop", "Maize"); CORES <- as.integer(opt("cores", Sys.getenv("SLURM_CPUS_PER_TASK", "4"))); CAL <- opt("calib", "R2")
source(file.path(PKG, "scripts", "hpc_common.R"))
RD <- file.path(PKG, "results_autoplant", "window", CROP); VD <- file.path(PKG, "results_autoplant", "validation", "fixed_date", CROP)
od <- file.path(PKG, "calibration_db", "autoplant")
v <- utils::read.csv(file.path(od, sprintf("%s_validation_db.csv", CROP)), stringsAsFactors = FALSE)
w <- utils::read.csv(file.path(od, sprintf("%s_window_db.csv", CROP)), stringsAsFactors = FALSE)
pars <- names(v)[(which(names(v) == "cultivar_name") + 1):(which(names(v) == "fert_level") - 1)]
zone_of <- function(g) { lat <- adm$lat[match(g, adm$GridID)]
  as.character(cut(lat, c(-Inf, 8, 11, 14, Inf), labels = c("Humid coast (<8N)", "Guinea savanna (8-11N)", "Sudan savanna (11-14N)", "Sahel (>14N)"))) }

yields <- function(dir, rid) {
  s <- tryCatch(collect_rows(file.path(dir, "summary_out", rid), "HWAM"), error = function(e) NULL)
  if (is.null(s) || !nrow(s)) return(NULL)
  y <- ifelse(is.finite(s$sim) & s$sim > 0, s$sim, 0)                                # failed season = 0
  data.frame(run_id = rid, GridID = s$GridID, Year = s$Year, y = y, stringsAsFactors = FALSE)
}
message(sprintf("reading %d candidate runs and %d fixed-date runs on %d cores ...", nrow(w), nrow(v), CORES))
C <- do.call(rbind, parallel::mclapply(w$run_id, function(r) yields(RD, r), mc.cores = CORES))
Fx <- do.call(rbind, parallel::mclapply(v$run_id, function(r) yields(VD, r), mc.cores = CORES))

agg <- function(z) data.frame(mean_yield = mean(z$y), pct_failed = 100 * mean(z$y <= 0), cv_pct = 100 * stats::sd(z$y) / mean(z$y), seasons = nrow(z))
cand <- do.call(rbind, lapply(split(C, C$run_id), function(z) cbind(run_id = z$run_id[1], agg(z))))
cand <- merge(w[, c("run_id", "base_run", "region", "auto_ph2od", "auto_ph2ol", "win_shift")], cand, by = "run_id")
utils::write.csv(cand, file.path(RD, "adapt_candidates.csv"), row.names = FALSE)
win <- do.call(rbind, lapply(split(cand, cand$base_run), function(z) z[which.max(z$mean_yield), ]))
fxm <- do.call(rbind, lapply(split(Fx, Fx$run_id), function(z) cbind(base_run = z$run_id[1], agg(z))))
names(fxm)[-1] <- paste0(names(fxm)[-1], "_fixed")

# calibration choice for the comparison (BEST_AUTOSOW_<Crop>_R2.csv, else the composite one)
cf <- file.path(RD, sprintf("BEST_AUTOSOW_%s%s.csv", CROP, if (CAL == "composite") "" else paste0("_", CAL)))
if (!file.exists(cf)) cf <- file.path(RD, sprintf("BEST_AUTOSOW_%s.csv", CROP))
cal <- if (file.exists(cf)) utils::read.csv(cf, stringsAsFactors = FALSE) else NULL
if (!is.null(cal)) {
  if (!"soil_water_pct" %in% names(cal)) cal$soil_water_pct <- 20
  crid <- w$run_id[match(paste(cal$validation_run, cal$check_depth_cm, cal$soil_water_pct, cal$window_shift_days), paste(w$base_run, w$auto_ph2od, w$auto_ph2ol, w$win_shift))]
  cm <- cand[match(crid, cand$run_id), c("base_run", "mean_yield", "pct_failed")]; names(cm)[-1] <- paste0(names(cm)[-1], "_calib")
}
res <- merge(win, fxm, by = "base_run", all.x = TRUE)
if (!is.null(cal)) res <- merge(res, cm, by = "base_run", all.x = TRUE)
res$gain_vs_fixed_pct <- 100 * (res$mean_yield / res$mean_yield_fixed - 1)
if (!is.null(cal)) res$gain_vs_calib_pct <- 100 * (res$mean_yield / res$mean_yield_calib - 1)

fin <- v[, intersect(c("region", "run_id", pars, "fert_abs_kg", "fert_factor", "density_pct", "sow_offset"), names(v))]
k <- match(fin$run_id, res$base_run)
fin$check_depth_cm <- res$auto_ph2od[k]; fin$soil_water_pct <- res$auto_ph2ol[k]; fin$window_shift_days <- res$win_shift[k]
fin$mean_yield <- round(res$mean_yield[k]); fin$mean_yield_fixed <- round(res$mean_yield_fixed[k]); fin$gain_vs_fixed_pct <- round(res$gain_vs_fixed_pct[k], 1)
if (!is.null(cal)) { fin$mean_yield_calib <- round(res$mean_yield_calib[k]); fin$gain_vs_calib_pct <- round(res$gain_vs_calib_pct[k], 1) }
fin$chosen_by <- "highest mean simulated yield (W5E5 1979-2017, failed seasons = 0)"
names(fin)[names(fin) == "run_id"] <- "validation_run"
utils::write.csv(fin, file.path(RD, sprintf("ADAPT_AUTOSOW_%s.csv", CROP)), row.names = FALSE)

# yield over all cells: fixed date, calibration choice, adaptation choice
tot <- function(rids) { z <- C[C$run_id %in% rids, ]; z$zone <- zone_of(z$GridID); z }
A <- tot(win$run_id); Fx$zone <- zone_of(Fx$GridID)
Z <- data.frame(zone = c("All cells", sort(unique(A$zone))))
Z$fixed_date <- round(c(mean(Fx$y), tapply(Fx$y, Fx$zone, mean)[Z$zone[-1]]))
if (!is.null(cal)) { B <- tot(crid); Z$auto_calibration <- round(c(mean(B$y), tapply(B$y, B$zone, mean)[Z$zone[-1]])) }
Z$auto_adaptation <- round(c(mean(A$y), tapply(A$y, A$zone, mean)[Z$zone[-1]]))
Z$adaptation_vs_fixed_pct <- round(100 * (Z$auto_adaptation / Z$fixed_date - 1), 1)
if (!is.null(cal)) Z$adaptation_vs_calibration_pct <- round(100 * (Z$auto_adaptation / Z$auto_calibration - 1), 1)

tx <- file.path(RD, "ADAPT_WINDOW_SUMMARY.txt"); sink(tx)
cat(sprintf("Adaptation choice of the automatic-sowing window: highest mean simulated yield per province, %s, W5E5 1979-2017 (Ponraj, %s)\n", CROP, format(Sys.Date())))
cat(sprintf("%d provinces; failed seasons count as 0. Calibration choice compared: %s\n\n", nrow(res), if (is.null(cal)) "none found" else basename(cf)))
cat("Chosen (provinces): depth and soil water x window shift\n")
print(table(depth_threshold = paste0(res$auto_ph2od, " cm >= ", res$auto_ph2ol, " %"), shift_days = res$win_shift))
cat("\nMean yield (kg/ha):\n"); print(Z, row.names = FALSE)
cat(sprintf("\nFailed seasons: fixed date %.1f %%, adaptation choice %.1f %%\n", 100 * mean(Fx$y <= 0), 100 * mean(A$y <= 0)))
cat(sprintf("Per province: yield gain over the fixed date median %+.1f %% (10th to 90th percentile %+.1f to %+.1f %%)\n",
            stats::median(res$gain_vs_fixed_pct, na.rm = TRUE), stats::quantile(res$gain_vs_fixed_pct, .1, na.rm = TRUE), stats::quantile(res$gain_vs_fixed_pct, .9, na.rm = TRUE)))
cat(sprintf("\nSetting of every province: ADAPT_AUTOSOW_%s.csv; mean yield of every candidate: adapt_candidates.csv\n", CROP))
sink(); cat(readLines(tx), sep = "\n")
