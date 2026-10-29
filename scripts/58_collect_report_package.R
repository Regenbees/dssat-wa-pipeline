# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/58_collect_report_package.R
# =============================================================================
# COLLECT EVERYTHING NEEDED FOR REPORTING INTO ONE PACKAGE (2026-10-06 request:
# "assemble all the required outcomes for reporting to the local computer
# from the cluster - rasters, final outcomes, best parameters, accuracy
# metrics etc"). Runs ON THE CLUSTER after 51, 55, 56 and
# hpc_rasterize_best.R --by=final; plain R, no sf/terra needed.
#
# Builds report_package/ as a MINI-PACKAGE with the same relative layout as the
# cluster (shp/, results/, results_round2_only/, results_final/,
# calibration_db/), so the map scripts (52, 57) can be run on it unchanged
# locally - the cluster has no sf, your PC does. Only the small things are
# copied: validation tables, each province's WINNING run's grid file (not the
# tens of thousands of per-iteration files), rasters, final tables.
#
#   Rscript scripts/58_collect_report_package.R [PKG_ROOT] [--out=<PKG_ROOT>/report_package] [--no-tar] [--with-designs]
#
#   --no-tar        leave the folder only, do not make report_package.tar.gz
#   --with-designs  also include calibration_db/round2/ (every province's 27-combination design)
#
# Output: <out>/ and <out>.tar.gz, plus README.txt (what every file is) and
# MANIFEST.csv (every file with its size) inside the package.

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
PKG_ROOT <- normalizePath(if (length(pos)) pos[1] else ".")
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
OUT <- getarg("out", file.path(PKG_ROOT, "report_package"))
MAKE_TAR <- !("--no-tar" %in% args)
WITH_DESIGNS <- "--with-designs" %in% args
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")

unlink(OUT, recursive = TRUE); dir.create(OUT, recursive = TRUE)
missing_items <- character(0)
# copy a file or folder (relative to PKG_ROOT) into the same relative place under OUT
cp <- function(rel, required = TRUE) {
  src <- file.path(PKG_ROOT, rel)
  if (!file.exists(src)) { if (required) missing_items <<- c(missing_items, rel); return(invisible(FALSE)) }
  dst <- file.path(OUT, rel); dir.create(dirname(dst), recursive = TRUE, showWarnings = FALSE)
  if (dir.exists(src)) { dir.create(dst, recursive = TRUE, showWarnings = FALSE); file.copy(list.files(src, full.names = TRUE, all.files = FALSE), dst, recursive = TRUE, overwrite = TRUE) }
  else file.copy(src, dst, overwrite = TRUE)
  invisible(TRUE)
}
# copy each province's WINNING run's grid file (the yield-map panels need them)
cp_winner_grids <- function(top10_rel, grid_dir_rel_fn) {
  f <- file.path(PKG_ROOT, top10_rel); if (!file.exists(f)) return(0L)
  v <- utils::read.csv(f, stringsAsFactors = FALSE); v <- v[v$rank == 1, ]
  n <- 0L
  for (rid in unique(v$run_id)) { if (isTRUE(cp(grid_dir_rel_fn(rid), required = FALSE))) n <- n + 1L }
  n
}

message("1/6 boundaries")
cp("shp")

message("2/6 round 1 (baseline) - winners, accuracy tables, maps")
for (cr in CROPS) {
  for (lv in c("region", "country")) {
    f <- sprintf("results/%s_%s_validation_top10.csv", cr, lv); cp(f, required = (lv == "region"))
  }
  n <- cp_winner_grids(sprintf("results/%s_region_validation_top10.csv", cr), function(rid) sprintf("results/%s/grid/%s.csv", cr, rid))
  message(sprintf("   %-12s %d winner grid file(s)", cr, n))
}
cp("results/maps", required = FALSE)

message("3/6 round 2 only - winners, accuracy tables")
cp("results_round2_only", required = FALSE)

message("4/6 final calibration (round 1 or 2 per province), comparison, rasters, maps")
cp("results_final")

message("5/6 parameters and design records")
for (cr in CROPS) {
  cp(sprintf("calibration_db/%s_final_best_per_region.csv", cr))
  cp(sprintf("calibration_db/%s_round2_best_per_region.csv", cr), required = FALSE)
  cp(sprintf("calibration_db/%s_round2_region_summary.csv", cr), required = FALSE)
  cp(sprintf("calibration_db/%s_round2_parameter_sensitivity.csv", cr), required = FALSE)
}
cp("calibration_db/round2_iterations_per_province.csv", required = FALSE)
cp("calibration_db/_work_plan.csv", required = FALSE)
cp("config/revised_coefficient_intervals.csv", required = FALSE)
cp("inputs/sowing/sowing_window_fao_2026.csv", required = FALSE)
cp("inputs/lookup/grid_admin_lookup.csv", required = FALSE)
if (WITH_DESIGNS) cp("calibration_db/round2", required = FALSE)
# the map scripts travel with the package so it can be redrawn without the repo
for (s in c("52_plot_regional_maps.R", "57_plot_round_comparison_maps.R", "59_make_report_maps.R",
            "60_extract_climate_indicators.R", "61_climate_yield_regression.R", "63_regional_climate_regression.R", "64_observed_climate_regression.R"))
  cp(file.path("scripts", s), required = FALSE)
# climate indicators + yield-vs-climate regression tables (60/61/63), if they were run here
cp("climate", required = FALSE)

message("6/6 run summary, README, manifest")
rs <- do.call(rbind, lapply(CROPS, function(cr) {
  db <- file.path(PKG_ROOT, "calibration_db", sprintf("%s_calibration_db.csv", cr))
  tot <- if (file.exists(db)) length(readLines(db)) - 1L else NA_integer_
  sc1 <- length(list.files(file.path(PKG_ROOT, "results", cr, "grid"), pattern = "[.]csv$"))
  fin <- file.path(PKG_ROOT, "calibration_db", sprintf("%s_final_best_per_region.csv", cr))
  fr <- if (file.exists(fin)) utils::read.csv(fin, stringsAsFactors = FALSE) else NULL
  data.frame(crop = cr, round1_iterations_designed = tot, round1_iterations_scored = sc1,
             provinces_with_final_calibration = if (is.null(fr)) NA else nrow(fr),
             provinces_final_from_round2 = if (is.null(fr)) NA else sum(fr$final_round == "round2"),
             provinces_final_from_round1 = if (is.null(fr)) NA else sum(fr$final_round == "round1"),
             median_d = if (is.null(fr)) NA else round(stats::median(fr$d, na.rm = TRUE), 3),
             median_r = if (is.null(fr)) NA else round(stats::median(fr$r, na.rm = TRUE), 3),
             median_MAE = if (is.null(fr)) NA else round(stats::median(fr$MAE, na.rm = TRUE), 1),
             median_nRMSE = if (is.null(fr)) NA else round(stats::median(fr$nRMSE, na.rm = TRUE), 3), stringsAsFactors = FALSE)
}))
utils::write.csv(rs, file.path(OUT, "run_summary.csv"), row.names = FALSE)

readme <- c(
"WEST AFRICA DSSAT CALIBRATION - REPORTING PACKAGE",
sprintf("Assembled %s from %s", format(Sys.time(), "%Y-%m-%d %H:%M"), PKG_ROOT),
"",
"Crops: Maize, Rice, Cassava, PearlMillet, Sorghum.  Domain: 2,359 grid cells (0.5 degree), West Africa.",
"Simulation years 1979-2017 scored against detrended observed yield.  Calibration unit: admin-1 province",
"(one parameter set per province, applied to every grid cell in it).",
"",
"TWO ROUNDS",
"  Round 1: a wide sweep of cultivar/management parameter combinations over the whole domain; each province",
"           takes the combination that scored best against its own observations.",
"  Round 2: per province, the parameters that mattered most are re-searched in a narrow neighbourhood of",
"           round 1's best (27 new combinations, none repeating round 1), simulated only on that province.",
"  Final:   per province, round 2's best replaces round 1's only if it scores better head-to-head, so no",
"           province is worse than round 1.",
"",
"ACCURACY METRICS (province level, all grid-years pooled)",
"  d      Willmott index of agreement, 0-1, higher is better",
"  r      Pearson correlation, higher is better",
"  MAE    mean absolute error, kg/ha, lower is better",
"  nRMSE  normalised root-mean-square error, lower is better",
"  Ranking weights: d 0.3, r 0.3, MAE 0.2, nRMSE 0.2.",
"",
"FOLDERS AND FILES",
"  run_summary.csv                          one row per crop: iterations designed/scored, provinces won by each",
"                                           round, median final d / r / MAE / nRMSE",
"  calibration_db/",
"    <Crop>_final_best_per_region.csv       THE FINAL ANSWER: per province - final_round (round1|round2),",
"                                           final_run_id, accuracy (d, r, MAE, nRMSE) and the calibrated",
"                                           parameter values (genetic coefficients and sow_offset etc)",
"    <Crop>_round2_best_per_region.csv      round-2 winner per province, with its parameters and scores",
"    <Crop>_round2_region_summary.csv       per province: round-1 best, which parameters were refined, number of",
"                                           combinations, round-1 duplicates removed",
"    <Crop>_round2_parameter_sensitivity.csv  which parameters mattered, in how many provinces",
"    round2_iterations_per_province.csv     iterations designed and scored per province, per crop",
"    _work_plan.csv                         round-1 sizing (iterations, node plan)",
"  results/                                 ROUND 1: <Crop>_region_validation_top10.csv (rank 1 = round-1 winner),",
"                                           country-level equivalents, winners' grid files, maps/",
"  results_round2_only/                     ROUND 2: same layout, only provinces that have a round-2 winner",
"  results_final/                           FINAL:",
"    <Crop>_round1_best_per_region.csv      round-1 winner per province with its parameters",
"    <Crop>_region_round1_vs_round2.csv     per province: both winners' metrics, the change, and who won",
"    all_crops_round1_vs_round2.csv         the same for all crops",
"    round_comparison_summary.csv           one row per crop: medians before/after, provinces improved",
"    <Crop>_region_validation_top10.csv     final winners, in map-input format",
"    rasters_final/<Crop>/                  GeoTIFF rasters of simulated yield for each year (0.5 degree, WGS84),",
"                                           built from each province's FINAL calibration, plus per-grid-year",
"                                           and per-region/country summary tables",
"    <Crop>_best_per_final.xlsx             grid-year simulated vs observed yield (if writexl was installed)",
"    maps/                                  round 1 vs round 2 comparison maps and final-round maps",
"  config/revised_coefficient_intervals.csv  the parameter ranges searched in round 1",
"  inputs/sowing/sowing_window_fao_2026.csv  the FAO-derived sowing calendar used",
"  inputs/lookup/grid_admin_lookup.csv      grid cell -> province -> country",
"  shp/                                     boundary shapefiles used by the map scripts",
"",
"REDRAWING THE MAPS LOCALLY (needs R with sf, ggplot2, patchwork): Rscript 59_make_report_maps.R <this folder>",
"",
"CAVEATS",
"  - Cassava: round 1 scored only about 7% of its iterations (about 90% fail by design - extreme parameter",
"    combinations - and its observations are sparse: about 9 years per grid, from 1984, partly modelled",
"    MAPSPAM snapshot years). Cassava province results are less reliable than the cereals'.",
"  - Provinces without a round-2 winner keep their round-1 calibration (final_round = round1).",
"  - Observed yield barely follows growing-season climate in any crop (yield-vs-climate R2 under about 4%),",
"    so accuracy against these observations has a low ceiling. See the separate climate regression outputs.")
writeLines(readme, file.path(OUT, "README.txt"))

fl <- list.files(OUT, recursive = TRUE, full.names = FALSE)
man <- data.frame(file = fl, size_kb = round(file.size(file.path(OUT, fl)) / 1024, 1), stringsAsFactors = FALSE)
utils::write.csv(man, file.path(OUT, "MANIFEST.csv"), row.names = FALSE)

cat(sprintf("\n=== report package: %d files, %.1f MB -> %s ===\n", nrow(man), sum(man$size_kb) / 1024, OUT))
print(rs, row.names = FALSE)
top <- sort(tapply(man$size_kb, sub("/.*", "", man$file), sum), decreasing = TRUE)
cat("\nsize by folder (MB):\n"); print(round(top / 1024, 2))
if (length(missing_items)) {
  cat("\nNOT FOUND (a step has not been run yet, or produced nothing):\n"); cat(paste0("  - ", unique(missing_items)), sep = "\n")
}
if (MAKE_TAR) {
  tarf <- paste0(OUT, ".tar.gz")
  rc <- system2("tar", c("-czf", shQuote(tarf), "-C", shQuote(dirname(OUT)), shQuote(basename(OUT))))
  if (rc == 0) cat(sprintf("\npacked: %s (%.1f MB)\n", tarf, file.size(tarf) / 1024^2)) else cat("\ntar failed - copy the folder instead\n")
}
cat("\ncopy to your PC (run in WSL):\n  rsync -av ponraj@hpc.pik-potsdam.de:", paste0(OUT, ".tar.gz"), " /mnt/c/ClusterSync/\n", sep = "")
