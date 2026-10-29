# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-04 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/extract_region_best.R
# =============================================================================
# EXTRACT ONE REGION'S ROUND-2 WINNER (2026-09-30 request: "do simulation and
# validation for regions separately... merge the best parameters table for
# all regions at the end"). Called once per region, right after that
# region's OWN round-2 iterations have finished (see slurm/round2_manifest/
# and the per-region loop inside each job_<Crop>_round2.sbatch, built by
# 49_build_round2_slurm.R) - reads ONLY that region's own results (never
# touches another region's), ranks them the SAME way 48_second_round_
# refinement.R ranked round 1 (composite_score() over d/r/MAE/nRMSE), and
# writes exactly ONE row: that region's single best round-2 combination.
#
# Every round-2 iteration for a given region only ever simulates THAT
# region's own grids (target_grid_ids, set by 48_second_round_refinement.R),
# and is run with RESULTS_DIR pointed at a region-dedicated folder
# (results2/<Crop>/<Region>/) - so the domain-wide score hpc_common.R's
# score_iteration() already computes for each iteration in that folder IS
# already this region's own score; no separate region-pooling step is
# needed here the way 48_second_round_refinement.R needed it for round 1
# (which mixed every region into one shared results/<Crop>/ folder).
#
#   Rscript scripts/extract_region_best.R <PKG_ROOT> <Crop> <Region>
#           [--results-dir=results2/<Crop>/<Region>]
#
#     PKG_ROOT   the deployed package root.
#     Crop       e.g. Maize.
#     Region     must match the file stem used by 48_second_round_
#                refinement.R (calibration_db/round2/<Crop>/<Region>.csv) -
#                the ORIGINAL region name is read back out of that file's
#                own "region" column, not re-derived from the stem.
#     --results-dir  where THIS region's round-2 output landed (default:
#                results2/<Crop>/<Region>, matching what job_<Crop>_
#                round2.sbatch's per-region loop sets RESULTS_DIR to).
#
#   Output: calibration_db/round2_best/<Crop>/<Region>.csv - one row, every
#           column from the winning calibration_db row plus its scores.
#           55_merge_round2_best.R later stacks every region's one-row file
#           into the final <Crop>_round2_best_per_region.csv - the ONLY
#           merge in the whole round-2 pipeline.

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (length(pos) < 3) stop("usage: Rscript scripts/extract_region_best.R <PKG_ROOT> <Crop> <Region> [--results-dir=results2/<Crop>/<Region>]")
PKG_ROOT <- normalizePath(pos[1])
CROP <- pos[2]
REGION_STEM <- pos[3]
rd_arg <- grep("^--results-dir=", args, value = TRUE)
RESULTS_DIR2 <- if (length(rd_arg)) sub("^--results-dir=", "", rd_arg[1]) else file.path("results2", CROP, REGION_STEM)

source(file.path(PKG_ROOT, "scripts", "hpc_ranking.R"))

db_f <- file.path(PKG_ROOT, "calibration_db", "round2", CROP, sprintf("%s.csv", REGION_STEM))
if (!file.exists(db_f)) stop("no such region calibration_db: ", db_f)
db <- utils::read.csv(db_f, stringsAsFactors = FALSE)
if (!nrow(db)) stop("region calibration_db is empty: ", db_f)
region <- db$region[1]   # the ORIGINAL (unsanitised) region name

sd <- file.path(PKG_ROOT, RESULTS_DIR2)
# hpc_run_iterations.R writes to <RESULTS_DIR>/<Crop>/summary_task/ - so with
# RESULTS_DIR=results2/<Crop>/<Region> the REAL folder is
# results2/<Crop>/<Region>/<Crop>/summary_task/ (2026-10-04 fix: this script
# used to look one level too high, in <RESULTS_DIR>/summary_task/, which never
# exists - the first synthetic test put the files there by hand and hid it).
# The flat location is still tried second, in case a caller really did point
# RESULTS_DIR2 straight at a <Crop>-level folder.
if (dir.exists(file.path(sd, CROP, "summary_task"))) sd <- file.path(sd, CROP)
dom <- read_all(file.path(sd, "summary_task"), "^summary_task[0-9]+_core[0-9]+[.]csv$")
if (is.null(dom)) {
  message(sprintf("%-12s %-20s no results yet under %s - has this region's round-2 array task run?", CROP, region, sd))
  quit(save = "no", status = 0)
}
dom <- dom[dom$run_id %in% db$run_id, ]
dom <- eligible_runs(dom, CROP)
if (!nrow(dom)) {
  message(sprintf("%-12s %-20s 0 eligible round-2 iterations (all failed the n_years/phenology gate) - no winner to record", CROP, region))
  quit(save = "no", status = 0)
}
keep0 <- Reduce(`&`, lapply(names(COMPOSITE_WEIGHTS), function(m) is.finite(dom[[m]])))
dom <- dom[keep0, ]
if (!nrow(dom)) {
  message(sprintf("%-12s %-20s no round-2 iteration passed the metric-eligibility filter - no winner to record", CROP, region))
  quit(save = "no", status = 0)
}

dom$composite_score <- round(composite_score(dom[, names(COMPOSITE_WEIGHTS), drop = FALSE]), 4)
dom <- dom[order(dom$composite_score), ]
best_run_id <- dom$run_id[1]

best_full <- db[db$run_id == best_run_id, , drop = FALSE]
if (!nrow(best_full)) stop("winning run_id ", best_run_id, " not found back in ", db_f, " - this should not happen")
best_full$composite_score <- dom$composite_score[1]
for (m in names(COMPOSITE_WEIGHTS)) best_full[[paste0("round2_", m)]] <- dom[[m]][1]
best_full$n_round2_combinations_tried <- nrow(db)
best_full$n_round2_eligible <- nrow(dom)

out_dir <- file.path(PKG_ROOT, "calibration_db", "round2_best", CROP)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
out_f <- file.path(out_dir, sprintf("%s.csv", REGION_STEM))
utils::write.csv(best_full, out_f, row.names = FALSE)

cat(sprintf("%-12s %-20s winner: %s | composite_score=%.4f | d=%.3f r=%.3f (of %d/%d eligible combinations) -> %s\n",
           CROP, region, best_run_id, dom$composite_score[1], dom$d[1], dom$r[1], nrow(dom), nrow(db), out_f))
