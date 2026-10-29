# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-24 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/95_compare_calibrations.R
# =============================================================================
# COMPARE TWO ALLOCATED CALIBRATIONS PROVINCE BY PROVINCE (2026-10-24). Both must have been finalized (92_irrigation_recalibration.R finalize --variant=NAME), which writes
#   calibration_db/<Crop>_allocated_calibration_summary_<variant>.csv   and   calibration_db/lit/<Crop>_litirr_best_per_region_<variant>.csv
# Per province the weighted improvement index of B over A is computed (0.3 dD + 0.3 dR - 0.2 dMAE/MAE - 0.2 dnRMSE/nRMSE, same as the calibration loop); B wins if the
# index is >= --tol, A wins if it is <= -tol, otherwise the province keeps A (the first variant). With --write-hybrid the winners' rows are written as the default
# litirr table (calibration_db/lit/<Crop>_litirr_best_per_region.csv) so that 77_build_final_run.R --table=litirr builds a final database that mixes both calibrations.
#
#   Rscript scripts/95_compare_calibrations.R <PKG_ROOT> --a=alloc --b=allbundsupp [--crop=Rice] [--tol=0.002] [--write-hybrid]
args <- commandArgs(trailingOnly = TRUE); pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/95_compare_calibrations.R <PKG_ROOT> --a=<variant> --b=<variant> [--crop=Rice] [--tol=0.002] [--write-hybrid]")
PKG <- normalizePath(pos[1]); getarg <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CROP <- getarg("crop", "Rice"); A <- getarg("a", ""); B <- getarg("b", ""); TOL <- as.numeric(getarg("tol", "0.002")); HYB <- "--write-hybrid" %in% args
if (!nzchar(A) || !nzchar(B)) stop("give --a=<variant> and --b=<variant>")
rd <- function(f) { if (!file.exists(f)) stop("missing ", f, " (run: Rscript scripts/92_irrigation_recalibration.R finalize . --variant=<name>)"); utils::read.csv(f, stringsAsFactors = FALSE) }
db <- file.path(PKG, "calibration_db"); sa <- rd(file.path(db, sprintf("%s_allocated_calibration_summary_%s.csv", CROP, A))); sb <- rd(file.path(db, sprintf("%s_allocated_calibration_summary_%s.csv", CROP, B)))
fa <- rd(file.path(db, "lit", sprintf("%s_litirr_best_per_region_%s.csv", CROP, A))); fb <- rd(file.path(db, "lit", sprintf("%s_litirr_best_per_region_%s.csv", CROP, B)))
m <- merge(sa[, c("region", "irr_mode", "d_final", "r_final", "MAE_final", "nRMSE_final", "d_rain", "r_rain", "MAE_rain", "nRMSE_rain")],
           sb[, c("region", "irr_mode", "d_final", "r_final", "MAE_final", "nRMSE_final")], by = "region", suffixes = c("_A", "_B"))
m$idx_B_vs_A <- 0.3 * (m$d_final_B - m$d_final_A) + 0.3 * (m$r_final_B - m$r_final_A) - 0.2 * (m$MAE_final_B - m$MAE_final_A) / abs(m$MAE_final_A) - 0.2 * (m$nRMSE_final_B - m$nRMSE_final_A) / abs(m$nRMSE_final_A)
m$winner <- ifelse(m$idx_B_vs_A >= TOL, "B", ifelse(m$idx_B_vs_A <= -TOL, "A", "A(tie)")); m$use_B <- m$winner == "B"
pick <- function(col) ifelse(m$use_B, m[[paste0(col, "_B")]], m[[paste0(col, "_A")]])
line <- function(lab, d, r, mae, nr) cat(sprintf("  %-22s median d %.3f | r %.3f | MAE %4.0f | nRMSE %4.1f\n", lab, median(d), median(r), median(mae), median(nr)))
cat(sprintf("%d provinces | A = %s (practices: %s) | B = %s (practices: %s)\n", nrow(m), A, paste(sprintf("%s=%d", names(table(m$irr_mode_A)), as.integer(table(m$irr_mode_A))), collapse = " "), B, paste(sprintf("%s=%d", names(table(m$irr_mode_B)), as.integer(table(m$irr_mode_B))), collapse = " ")))
line("rainfed incumbent", m$d_rain, m$r_rain, m$MAE_rain, m$nRMSE_rain); line(paste("A", A), m$d_final_A, m$r_final_A, m$MAE_final_A, m$nRMSE_final_A); line(paste("B", B), m$d_final_B, m$r_final_B, m$MAE_final_B, m$nRMSE_final_B)
line("best of both (hybrid)", pick("d_final"), pick("r_final"), pick("MAE_final"), pick("nRMSE_final"))
cat(sprintf("\nB better in %d provinces, A better in %d, no clear difference in %d (tol %.3f)\n", sum(m$winner == "B"), sum(m$winner == "A"), sum(m$winner == "A(tie)"), TOL))
cat("\nby the practice allocated in A: provinces | B better | A better | median MAE A -> B\n")
for (p in sort(unique(m$irr_mode_A))) { z <- m[m$irr_mode_A == p, ]; cat(sprintf("  %-12s %3d | %3d | %3d | %5.0f -> %5.0f\n", p, nrow(z), sum(z$winner == "B"), sum(z$winner == "A"), median(z$MAE_final_A), median(z$MAE_final_B))) }
utils::write.csv(m[order(m$idx_B_vs_A), ], file.path(db, sprintf("%s_calibration_comparison_%s_vs_%s.csv", CROP, A, B)), row.names = FALSE)
cat(sprintf("\n-> calibration_db/%s_calibration_comparison_%s_vs_%s.csv\n", CROP, A, B))
if (HYB) {
  fa <- fa[match(m$region, fa$region), ]; fb <- fb[match(m$region, fb$region), ]; cn <- intersect(names(fa), names(fb)); hyb <- fa[, cn]; hyb[m$use_B, ] <- fb[m$use_B, cn]
  utils::write.csv(hyb[order(hyb$region), ], file.path(db, "lit", sprintf("%s_litirr_best_per_region.csv", CROP)), row.names = FALSE)
  cat(sprintf("hybrid written to calibration_db/lit/%s_litirr_best_per_region.csv: practices %s\nnext: Rscript scripts/77_build_final_run.R . %s --table=litirr\n", CROP, paste(sprintf("%s=%d", names(table(hyb$irr_mode)), as.integer(table(hyb$irr_mode))), collapse = " "), CROP))
}
