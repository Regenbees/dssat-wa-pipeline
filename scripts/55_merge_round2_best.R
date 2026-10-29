# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-09-30 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/55_merge_round2_best.R
# =============================================================================
# MERGE ROUND-2 WINNERS (2026-09-30 request: "merge the best parameters
# table for all regions at the end"). The ONLY merge step in the whole
# round-2 pipeline - everything before this (calibration_db/round2/<Crop>/
# <Region>.csv, the simulations, extract_region_best.R's scoring) stayed
# strictly separate per region. This just stacks every region's own single
# winning row (calibration_db/round2_best/<Crop>/<Region>.csv, written by
# extract_region_best.R once that region's array task finishes) into one
# final table per crop.
#
#   Rscript scripts/55_merge_round2_best.R <PKG_ROOT> [crops]
#
#     PKG_ROOT   the deployed package root.
#     crops      comma-separated (default: every crop with a round2_best/
#                folder present).
#
#   Output: calibration_db/<Crop>_round2_best_per_region.csv - one row per
#           region, its winning round-2 combination and scores. This is
#           what 51_regional_validation_report.R / 53_compare_rounds.R /
#           hpc_rasterize_best.R --by=region should be pointed at for
#           round 2's results (RESULTS_DIR=results2, since that env var
#           still governs which results/ tree the DSSAT-output-derived
#           reports themselves read from region-by-region).

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/55_merge_round2_best.R <PKG_ROOT> [crops]")
PKG_ROOT <- normalizePath(pos[1])
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL

CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)

OUT_DIR <- file.path(PKG_ROOT, "calibration_db")
summary_rows <- list()

for (crop in CROPS) {
  best_dir <- file.path(OUT_DIR, "round2_best", crop)
  design_dir <- file.path(OUT_DIR, "round2", crop)
  n_designed <- if (dir.exists(design_dir)) length(list.files(design_dir, pattern = "[.]csv$")) else 0L
  if (!dir.exists(best_dir)) { message(sprintf("%-12s no round2_best/ folder yet (0/%d regions scored) - skipping", crop, n_designed)); next }
  files <- list.files(best_dir, pattern = "[.]csv$", full.names = TRUE)
  if (!length(files)) { message(sprintf("%-12s round2_best/ exists but is empty (0/%d regions scored) - skipping", crop, n_designed)); next }

  rows <- lapply(files, function(f) tryCatch(utils::read.csv(f, stringsAsFactors = FALSE), error = function(e) NULL))
  rows <- rows[!vapply(rows, is.null, logical(1))]
  all_names <- unique(unlist(lapply(rows, names)))
  merged <- do.call(rbind, lapply(rows, function(z) {
    for (n in setdiff(all_names, names(z))) z[[n]] <- NA
    z[all_names]
  }))
  merged <- merged[order(merged$region), ]

  out_f <- file.path(OUT_DIR, sprintf("%s_round2_best_per_region.csv", crop))
  utils::write.csv(merged, out_f, row.names = FALSE)
  cat(sprintf("%-12s %d/%d region(s) scored and merged -> %s\n", crop, nrow(merged), n_designed, out_f))
  if (nrow(merged) < n_designed)
    message(sprintf("  %-12s %d region(s) still missing a scored winner - their round-2 array task may not have finished/run yet", crop, n_designed - nrow(merged)))
  summary_rows[[crop]] <- data.frame(crop = crop, regions_designed = n_designed, regions_scored = nrow(merged),
    median_composite_score = round(stats::median(merged$composite_score, na.rm = TRUE), 4), stringsAsFactors = FALSE)
}

if (length(summary_rows)) {
  cat("\n=== round-2 merge summary ===\n")
  print(do.call(rbind, summary_rows), row.names = FALSE)
} else {
  cat("\nNo crop had any scored round-2 regions yet - nothing merged.\n")
}
