# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_round_best.R
# =============================================================================
# After a round of the automatic-planting recalibration: accuracy database of every run, best run of every province, and
# the comparison with the current calibration (fixed sowing date, results_finalrun).
# Ranking as in the earlier calibration (hpc_ranking.R): a run must pass the phenology check and have more than
# MIN_OBS_YEARS observed years over the domain; within a province (at least 8 matched years) the runs are ranked by the
# composite score of d (0.3), r (0.3), MAE (0.2) and nRMSE (0.2).
#   Rscript scripts/autoplant_round_best.R <package root> [--crop=Maize] [--round=R1]
# Writes into results_autoplant/<round>/<Crop>/:
#   accuracy_overall.csv            every run: coefficients, N, window shift, domain metrics (R2, r, d, NSE, MAE, RMSE, nRMSE, PBIAS), phenology, eligible
#   accuracy_by_province.csv.gz     every run x province: the same metrics
#   best_per_province.csv           winner of every province, with the current calibration's d, r, nRMSE beside it
#   ROUND_SUMMARY.txt               medians and the decision test against the current calibration
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CROP <- opt("crop", "Maize"); ROUND <- opt("round", "R1")
source(file.path(PKG, "scripts", "hpc_ranking.R"))
RD <- file.path(PKG, "results_autoplant", ROUND, CROP)
db <- utils::read.csv(file.path(PKG, "calibration_db", "autoplant", sprintf("%s_%s_db.csv", CROP, ROUND)), stringsAsFactors = FALSE)
pars <- names(db)[(which(names(db) == "cultivar_name") + 1):(which(names(db) == "fert_level") - 1)]

s <- read_all(file.path(RD, "summary_task"), "\\.csv$")
if (is.null(s) || !nrow(s)) stop("no run summaries in ", file.path(RD, "summary_task"))
s <- s[!duplicated(s$run_id, fromLast = TRUE), ]
el <- eligible_runs(s, CROP)
s$eligible <- s$run_id %in% el$run_id
s <- merge(s, db[, c("run_id", "fert_abs_kg", "win_shift")], by = "run_id", all.x = TRUE)
utils::write.csv(s, file.path(RD, "accuracy_overall.csv"), row.names = FALSE)

pr <- read_all(file.path(RD, "subnational"), "\\.csv$")
names(pr)[names(pr) == "unit"] <- "region"
pr <- merge(pr, s[, c("run_id", "source", "cultivar_code", pars, "fert_abs_kg", "win_shift", "eligible")], by = "run_id")
gz <- gzfile(file.path(RD, "accuracy_by_province.csv.gz"), "w"); utils::write.csv(pr, gz, row.names = FALSE); close(gz)

cand <- pr[pr$eligible & is.finite(pr$n_years) & pr$n_years >= 8 & is.finite(pr$d) & is.finite(pr$r), ]
best <- do.call(rbind, lapply(split(cand, cand$region), function(z) { z$score <- composite_score(z); z[which.min(z$score), ] }))
best <- best[, c("region", "run_id", "source", "cultivar_code", pars, "fert_abs_kg", "win_shift", "n", "n_years", "sim_mean", "obs_mean",
                 "R2", "r", "d", "NSE", "MAE", "RMSE", "nRMSE", "PBIAS")]

# current calibration (fixed sowing date): the province rows of the final run
cur <- read_all(file.path(PKG, "results_finalrun", CROP, "subnational"), "\\.csv$")
if (!is.null(cur) && nrow(cur)) {
  names(cur)[names(cur) == "unit"] <- "region"
  cur <- cur[order(-cur$n), ]; cur <- cur[!duplicated(cur$region), c("region", "n", "sim_mean", "d", "r", "nRMSE")]
  names(cur)[-1] <- paste0(names(cur)[-1], "_current")
  best <- merge(best, cur, by = "region", all.x = TRUE)
}
utils::write.csv(best, file.path(RD, "best_per_province.csv"), row.names = FALSE)

med <- function(x) round(stats::median(x, na.rm = TRUE), 3)
tx <- c(sprintf("Automatic-planting recalibration, %s %s (Ponraj, %s)", CROP, ROUND, format(Sys.Date())),
        sprintf("Runs scored: %d of %d in the database; eligible (phenology, years): %d", nrow(s), nrow(db), sum(s$eligible)),
        sprintf("Provinces with a winner: %d", nrow(best)),
        sprintf("Winners by source: %s", paste(sprintf("%s %d", names(table(best$source)), table(best$source)), collapse = ", ")),
        sprintf("Winners by N (kg/ha): %s", paste(sprintf("%s: %d", names(table(best$fert_abs_kg)), table(best$fert_abs_kg)), collapse = ", ")),
        sprintf("Winners by window shift (days): %s", paste(sprintf("%s: %d", names(table(best$win_shift)), table(best$win_shift)), collapse = ", ")),
        "", "Median over provinces            new (auto planting)   current (fixed date)",
        sprintf("  d                              %8.3f              %8.3f", med(best$d), med(best$d_current)),
        sprintf("  r                              %8.3f              %8.3f", med(best$r), med(best$r_current)),
        sprintf("  nRMSE                          %8.1f              %8.1f", med(best$nRMSE), med(best$nRMSE_current)),
        sprintf("  sim mean / obs mean (kg/ha)    %5.0f / %5.0f", med(best$sim_mean), med(best$obs_mean)))
if ("d_current" %in% names(best)) {
  b <- best[is.finite(best$d_current), ]
  tx <- c(tx, "", sprintf("Provinces where the new d is higher: %d of %d; new r higher: %d of %d",
                          sum(b$d > b$d_current), nrow(b), sum(b$r > b$r_current), nrow(b)),
          "Decision test: round 2 is worth running if the new medians come close to the current ones (d, r).")
}
writeLines(tx, file.path(RD, "ROUND_SUMMARY.txt")); cat(tx, sep = "\n")
