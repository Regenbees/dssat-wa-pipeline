# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-08 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/78_collect_final_package.R
# =============================================================================
# FINAL PRODUCTION RUN, STEP 4: compile everything into ONE folder for the local computer
# and write the detailed report (2026-10-08). Run on the CLUSTER after the final run,
# the rasters (hpc_rasterize_best.R --by=final with FINAL_TABLE=finalrun) and
# 77_final_validation.R. Plain R, no sf / terra needed.
#
#   Rscript scripts/78_collect_final_package.R <PKG_ROOT> [crops] [--out=<PKG_ROOT>/final_package] [--no-tar]
#                                              [--no-summary-out] [--no-obs]
#
#   --no-summary-out   leave out the per-province Summary.OUT copies (the largest part)
#   --no-obs           leave out the observation files
#
# Layout of <out>/ (also written as <out>.tar.gz):
#   README.txt, FINAL_REPORT.md, MANIFEST.csv, run_summary.csv
#   calibration/    final coefficient sets per province and crop, the run database, literature ranges, round log
#   simulation/<Crop>/Summary_OUT/<run_id>.OUT   DSSAT Summary.OUT of each province's final run
#   simulation/<Crop>/<Crop>_grid_year_sim_obs.csv   every grid-year: simulated and observed yield, phenology
#   rasters/<Crop>/   GeoTIFFs (yield per year, stack, mean) and the grid-year / province / country tables
#   validation/       metrics at grid, province, country and domain level, against detrended and actual observations
#   results_finalrun/ map inputs (rank-1 tables and the per-run grid files) so 52_plot_regional_maps.R runs on it locally
#   inputs/, shp/, scripts/   what the local map and analysis scripts need

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/78_collect_final_package.R <PKG_ROOT> [crops] [--out=...] [--no-tar] [--no-summary-out] [--no-obs]")
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
PKG_ROOT <- normalizePath(pos[1])
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
OUT <- getarg("out", file.path(PKG_ROOT, "final_package"))
MAKE_TAR <- !("--no-tar" %in% args); WITH_SUMOUT <- !("--no-summary-out" %in% args); WITH_OBS <- !("--no-obs" %in% args)
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum"); if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
RD <- "results_finalrun"; VAL <- file.path(PKG_ROOT, RD, "validation")
unlink(OUT, recursive = TRUE); dir.create(OUT, recursive = TRUE)
missing_items <- character(0)
rd <- function(f) if (file.exists(f)) utils::read.csv(f, stringsAsFactors = FALSE) else NULL
cp <- function(rel, dest = rel, required = TRUE) {
  src <- file.path(PKG_ROOT, rel)
  if (!file.exists(src)) { if (required) missing_items <<- c(missing_items, rel); return(invisible(FALSE)) }
  dst <- file.path(OUT, dest); dir.create(dirname(dst), recursive = TRUE, showWarnings = FALSE)
  if (dir.exists(src)) { dir.create(dst, recursive = TRUE, showWarnings = FALSE); file.copy(list.files(src, full.names = TRUE), dst, recursive = TRUE, overwrite = TRUE) }
  else file.copy(src, dst, overwrite = TRUE)
  invisible(TRUE)
}
read_dir <- function(d, pat) { f <- list.files(d, pattern = pat, full.names = TRUE); if (!length(f)) return(NULL)
  x <- lapply(f, function(p) tryCatch(utils::read.csv(p, stringsAsFactors = FALSE), error = function(e) NULL)); x <- x[!vapply(x, is.null, NA)]
  if (!length(x)) return(NULL); cols <- unique(unlist(lapply(x, names))); do.call(rbind, lapply(x, function(z) { for (m in setdiff(cols, names(z))) z[[m]] <- NA; z[cols] })) }
md_table <- function(df) {
  if (is.null(df) || !nrow(df)) return("(no data)")
  df[] <- lapply(df, function(x) ifelse(is.na(x), "", as.character(x)))
  c(paste0("| ", paste(names(df), collapse = " | "), " |"), paste0("|", paste(rep("---", ncol(df)), collapse = "|"), "|"),
    vapply(seq_len(nrow(df)), function(i) paste0("| ", paste(df[i, ], collapse = " | "), " |"), ""))
}
q3 <- function(x) { x <- x[is.finite(x)]; if (!length(x)) return(rep(NA_real_, 5)); c(min(x), stats::quantile(x, c(.25, .5, .75), names = FALSE), max(x)) }

message("1/5 calibration tables")
fin_all <- list(); run_summ <- list()
for (cr in CROPS) {
  cp(sprintf("calibration_db/%s_finalrun_best_per_region.csv", cr), sprintf("calibration/%s_final_parameters_per_province.csv", cr), required = TRUE)
  cp(sprintf("calibration_db/%s_final_run_db.csv", cr), sprintf("calibration/%s_final_run_database.csv", cr), required = FALSE)
  fin_all[[cr]] <- rd(file.path(PKG_ROOT, "calibration_db", sprintf("%s_finalrun_best_per_region.csv", cr)))
}
cp("calibration_db/lit/lit_round_log.csv", "calibration/literature_round_log.csv", required = FALSE)
cp("calibration_db/literature_screen/literature_envelope.csv", "calibration/literature_envelope.csv", required = FALSE)
envelope <- rd(file.path(PKG_ROOT, "calibration_db", "literature_screen", "literature_envelope.csv")); rlog <- rd(file.path(PKG_ROOT, "calibration_db", "lit", "lit_round_log.csv"))

message("2/5 simulation outputs (Summary.OUT, grid-year tables, run summaries)")
for (cr in CROPS) {
  fin <- fin_all[[cr]]; if (is.null(fin)) next
  if (WITH_SUMOUT) for (i in seq_len(nrow(fin))) {
    src <- file.path(PKG_ROOT, fin$summary_out_dir[i], fin$final_run_id[i], "Summary.OUT")
    if (file.exists(src)) { dst <- file.path(OUT, "simulation", cr, "Summary_OUT", sprintf("%s.OUT", fin$final_run_id[i])); dir.create(dirname(dst), recursive = TRUE, showWarnings = FALSE); if (!file.exists(dst)) file.copy(src, dst) }
    else missing_items <- c(missing_items, file.path(fin$summary_out_dir[i], fin$final_run_id[i], "Summary.OUT"))
  }
  cp(file.path(RD, "validation", sprintf("%s_grid_year_sim_obs.csv", cr)), sprintf("simulation/%s/%s_grid_year_sim_obs.csv", cr, cr), required = FALSE)
  st <- read_dir(file.path(PKG_ROOT, RD, cr, "summary_task"), "^summary_task[0-9]+_core[0-9]+[.]csv$")
  if (!is.null(st)) { dir.create(file.path(OUT, "simulation", cr), recursive = TRUE, showWarnings = FALSE); utils::write.csv(st, file.path(OUT, "simulation", cr, sprintf("%s_run_summary.csv", cr)), row.names = FALSE) }
  run_summ[[cr]] <- data.frame(crop = cr, provinces = nrow(fin), runs_scored = if (is.null(st)) NA else nrow(st),
                               core_minutes_total = if (is.null(st) || !"minutes" %in% names(st)) NA else round(sum(st$minutes, na.rm = TRUE), 1), stringsAsFactors = FALSE)
}
rs <- do.call(rbind, run_summ); utils::write.csv(rs, file.path(OUT, "run_summary.csv"), row.names = FALSE)

message("3/5 rasters, validation tables, map inputs, local-analysis inputs")
for (cr in CROPS) {
  cp(file.path(RD, "rasters_final", cr), file.path("rasters", cr), required = FALSE)
  cp(file.path(RD, sprintf("%s_region_validation_top10.csv", cr)), file.path("results_finalrun", sprintf("%s_region_validation_top10.csv", cr)), required = FALSE)
  cp(file.path(RD, cr, "grid"), file.path("results_finalrun", cr, "grid"), required = FALSE)
  cp(file.path(RD, sprintf("%s_best_per_final.xlsx", cr)), file.path("rasters", cr, sprintf("%s_sim_vs_obs_per_grid_year.xlsx", cr)), required = FALSE)
}
cp(file.path(RD, "validation"), "validation", required = FALSE)
cp("shp", "shp", required = FALSE); cp("inputs/lookup/grid_admin_lookup.csv", required = FALSE); cp("inputs/sowing/sowing_window_fao_2026.csv", required = FALSE)
if (WITH_OBS) for (f in c("observations_dedup_detrended.csv", "observations_dedup.csv")) cp(file.path("inputs", "obs", f), required = FALSE)
for (s in c("52_plot_regional_maps.R")) cp(file.path("scripts", s), required = FALSE)

# ---- the best iteration (final coefficient set) per province, all crops in one table, plus an Excel workbook
if (length(fin_all)) {
  cols <- unique(unlist(lapply(fin_all, names))); lead <- c("crop", "region", "final_round", "final_run_id", "origin_run_id", "d", "r", "MAE", "nRMSE", "summary_out_dir")
  best_all <- do.call(rbind, lapply(fin_all, function(z) { for (m in setdiff(cols, names(z))) z[[m]] <- NA; z[cols] }))
  best_all <- best_all[, c(intersect(lead, names(best_all)), setdiff(names(best_all), lead))]
  names(best_all)[names(best_all) == "d"] <- "d_calibration"; names(best_all)[names(best_all) == "r"] <- "r_calibration"
  names(best_all)[names(best_all) == "MAE"] <- "MAE_calibration"; names(best_all)[names(best_all) == "nRMSE"] <- "nRMSE_calibration"
  dir.create(file.path(OUT, "calibration"), showWarnings = FALSE, recursive = TRUE)
  utils::write.csv(best_all, file.path(OUT, "calibration", "best_iteration_parameters_all_crops.csv"), row.names = FALSE)
  if (requireNamespace("writexl", quietly = TRUE)) {
    sheets <- c(list(all_crops = best_all), lapply(fin_all, function(z) z[, colSums(!is.na(z)) > 0, drop = FALSE]))
    if (!is.null(envelope)) sheets$literature_range <- envelope
    if (!is.null(rlog)) sheets$literature_rounds <- rlog
    writexl::write_xlsx(sheets, file.path(OUT, "calibration", "final_parameters.xlsx"))
  } else message("  writexl not installed - final_parameters.xlsx skipped (the CSV files have the same content)")
}

# ---- the code: every script of the package, the job files, the model library and the configuration
message("   code")
cp("scripts", "code/scripts", required = FALSE); cp("R", "code/R", required = FALSE); cp("config", "code/config", required = FALSE)
for (f in list.files(file.path(PKG_ROOT, "slurm"), pattern = "[.](sbatch|sh)$")) cp(file.path("slurm", f), file.path("code", "slurm", f), required = FALSE)
if (dir.exists(file.path(OUT, "code", "config"))) unlink(file.path(OUT, "code", "config", c("config.example.yaml")), force = TRUE)
have <- function(f) file.exists(file.path(OUT, "code", "scripts", f))
desc <- c("hpc_common.R" = "shared machinery: builds and runs one DSSAT iteration, scores it against observations (metrics, outlier cleaning)",
  "hpc_ranking.R" = "composite score and eligibility rules used to rank runs", "hpc_run_iterations.R" = "runs a block of calibration database rows on one node and writes the per-run tables and Summary.OUT archive",
  "hpc_collect.R" = "ranks the finished round-1 results", "hpc_rasterize_best.R" = "builds the yield rasters and province/country tables from the archived Summary.OUT of the winning runs",
  "48_second_round_refinement.R" = "round 2 design: sensitivity screening and refined coefficient values per province", "49_build_round2_slurm.R" = "builds the SLURM arrays for round 2 and the later refinement rounds",
  "51_regional_validation_report.R" = "per-province accuracy ranking of all runs", "52_plot_regional_maps.R" = "accuracy maps (needs R with sf, ggplot2, patchwork)",
  "56_finalize_round2.R" = "round 1 versus round 2 head-to-head and the unconstrained final table", "75_literature_refine.R" = "literature-constrained refinement rounds (init, design, collect, check, export)",
  "76_round2_within_range.R" = "which round-2 runs lie inside the literature range and whether they improved on round 1", "77_build_final_run.R" = "builds the one-run-per-province database of the final run",
  "77_final_validation.R" = "validation metrics of the final run at grid, province, country and domain level", "78_collect_final_package.R" = "assembles this package and writes FINAL_REPORT.md",
  "79_inspect_rasters.R" = "coverage and value ranges of the yield rasters")
dl <- vapply(names(desc)[vapply(names(desc), have, NA)], function(f) sprintf("  scripts/%-34s %s", f, desc[[f]]), "")
if (dir.exists(file.path(OUT, "code"))) writeLines(c("CODE OF THE CALIBRATION AND FINAL-RUN PIPELINE", "",
  "Order in which the stages ran:", "  1. round 1: wide sweep of coefficient and management combinations over the whole domain (slurm/job_<Crop>.sbatch ->", "     hpc_run_iterations.R), ranked per province (hpc_collect.R, 51)",
  "  2. round 2: refinement around each province's best (48, 49), head-to-head with round 1 (56)",
  "  3. literature-constrained selection and refinement rounds (75, 76): every genetic coefficient kept inside the published range",
  "  4. final run: one simulation per province with its final coefficients (77_build_final_run.R, slurm/job_final_run.sbatch),", "     then rasters, validation and this package (slurm/job_final_post.sbatch, 77_final_validation.R, 78, 79)", "",
  "Main scripts present in code/scripts/:", dl, "",
  "Other folders: R/ (the DSSAT interface library: reading/writing cultivar and experiment files), config/ (crop registry and coefficient intervals),",
  "slurm/ (the job files; adjust the account, partition and paths to your cluster in config.env before reuse; that file is not included).",
  "Needs DSSAT 4.8, R 4.3 or later; terra for the rasters; sf, ggplot2 and patchwork for the maps."), file.path(OUT, "code", "README_CODE.txt"))

message("4/5 detailed report")
vf <- function(lvl, os) rd(file.path(VAL, sprintf("validation_%s_%s.csv", lvl, os)))
dom_d <- vf("domain", "detrended"); dom_a <- vf("domain", "actual"); prov_d <- vf("province", "detrended"); ctry_d <- vf("country", "detrended"); grid_d <- vf("grid", "detrended")
ver <- rd(file.path(VAL, "verification_vs_calibration.csv")); phen <- rd(file.path(VAL, "phenology_province.csv"))
now <- format(Sys.time(), "%Y-%m-%d %H:%M")
refined <- if (is.null(rlog)) character(0) else intersect(CROPS, unique(rlog$crop)); unrefined <- setdiff(CROPS, refined)
R <- c("# Final calibration and validation report", "",
  sprintf("Generated %s on the cluster from %s.", now, PKG_ROOT), "",
  "## 1. What was done", "",
  "West African maize, rice, pearl millet, sorghum and cassava were simulated with DSSAT 4.8 on a 0.5 degree grid (2,359 cells). Calibration works per province (admin level 1): one set of genetic coefficients and management settings per province and crop, applied to every grid cell inside it, and scored against the observed yields of that province.", "",
  "The calibration proceeded in stages. Round 1 was a wide sweep of coefficient combinations over the whole domain. Round 2 refined the most sensitive coefficients around each province's best. The final sets were then selected so that every genetic coefficient lies inside the range published for West African cultivars (the literature range, see section 2), and these sets were refined in further rounds, restricted to that range, until no province improved.", "",
  if (length(unrefined)) sprintf("Not refined beyond rounds 1 and 2: %s. For these crops the final set is the best in-range set of those two rounds.", paste(unrefined, collapse = ", ")),
  if (length(unrefined)) "",
  "For this report every province was simulated again in one clean final run, using only its final coefficients. All tables and rasters below come from that final run. The accuracy metrics were computed exactly as in the calibration: simulated yields were cleaned of outliers (non-positive values and a per-cell interquartile-range fence), matched to observed yield by grid cell and year, and pooled within each unit.", "")
if (!is.null(rlog)) {
  last <- do.call(rbind, lapply(split(rlog, rlog$crop), function(z) z[which.max(z$round), ]))
  R <- c(R, "### Literature-constrained rounds", "",
         md_table(data.frame(crop = rlog$crop, round = rlog$round, provinces_refined = rlog$provinces_designed, runs_simulated = rlog$runs_scored, provinces_improved = rlog$provinces_improved,
                             provinces_converged = rlog$provinces_converged, median_d = rlog$median_d, median_r = rlog$median_r)), "",
         sprintf("The refinement stopped for %s because no province improved in the last round.", paste(unique(last$crop[last$provinces_improved == 0]), collapse = ", ")), "")
}
R <- c(R, "## 2. Final genetic coefficients", "",
  "Each table lists, per coefficient, the published range, the spread of the final values across provinces, the number of distinct values, and how many provinces lie inside the range. Coefficients without a published range are shown as 'none' and were kept within the range round 1 explored.", "")
for (cr in CROPS) {
  fin <- fin_all[[cr]]; if (is.null(fin)) next
  meta <- c("crop", "region", "final_round", "final_run_id", "origin_run_id", "round1_run_id", "round2_run_id", "d", "r", "MAE", "nRMSE", "summary_out_dir")
  pc <- setdiff(names(fin), meta); pc <- pc[vapply(pc, function(p) any(is.finite(fin[[p]])), NA)]
  e <- if (is.null(envelope)) NULL else envelope[envelope$crop == cr, ]
  tb <- do.call(rbind, lapply(pc, function(p) { v <- fin[[p]]; ee <- if (is.null(e)) NULL else e[e$param == p, ]
    has <- !is.null(ee) && nrow(ee) > 0
    data.frame(coefficient = p, published_range = if (has) sprintf("%s to %s", signif(ee$min, 5), signif(ee$max, 5)) else "none", provinces = sum(is.finite(v)),
               final_min = signif(min(v, na.rm = TRUE), 5), final_median = signif(stats::median(v, na.rm = TRUE), 5), final_max = signif(max(v, na.rm = TRUE), 5),
               distinct_values = length(unique(v[is.finite(v)])),
               inside_range = if (has) sprintf("%d of %d", sum(v >= ee$min - 1e-9 & v <= ee$max + 1e-9, na.rm = TRUE), sum(is.finite(v))) else "", stringsAsFactors = FALSE) }))
  org <- table(fin$final_round)
  R <- c(R, sprintf("### %s (%d provinces)", cr, nrow(fin)), "", md_table(tb), "",
         sprintf("Origin of the final sets: %s.", paste(sprintf("%s %d", names(org), as.integer(org)), collapse = ", ")),
         sprintf("Number of distinct complete coefficient sets across provinces: %d.", nrow(unique(fin[, pc, drop = FALSE]))), "")
}
R <- c(R, "## 3. Validation of the final simulation against observations", "",
  "The 'detrended' observations are the series the calibration was scored against (technology trend removed). The 'actual' observations are the raw reported yields. Metrics: d is Willmott's index of agreement (0 to 1, higher is better), r the Pearson correlation, MAE the mean absolute error (kg/ha), nRMSE the root-mean-square error as a percentage of the observed mean, PBIAS the percent bias (positive means the simulation is too high), and 'within 30%' the share of grid-years whose simulated yield is within 30% of the observed.", "",
  "### 3.1 Whole domain", "")
dd <- function(x, lab) { if (is.null(x)) return(NULL)
  x <- x[, intersect(c("crop", "n", "n_grids", "n_years", "sim_mean", "obs_mean", "d", "r", "R2", "MAE", "RMSE", "nRMSE", "NSE", "PBIAS", "pct_within_30"), names(x))]
  for (cn in intersect(c("sim_mean", "obs_mean", "MAE", "RMSE"), names(x))) x[[cn]] <- round(x[[cn]])
  for (cn in intersect(c("d", "r", "R2", "NSE"), names(x))) x[[cn]] <- round(x[[cn]], 3)
  for (cn in intersect(c("nRMSE", "PBIAS"), names(x))) x[[cn]] <- round(x[[cn]], 1)
  cbind(observations = lab, x) }
R <- c(R, md_table(rbind(dd(dom_d, "detrended"), dd(dom_a, "actual"))), "",
  "### 3.2 Spread across provinces (detrended observations)", "")
if (!is.null(prov_d)) {
  sp <- do.call(rbind, lapply(split(prov_d, prov_d$crop), function(z) { a <- q3(z$d); b <- q3(z$r); cc <- q3(z$nRMSE)
    data.frame(crop = z$crop[1], provinces = nrow(z), d_min = round(a[1], 3), d_q1 = round(a[2], 3), d_median = round(a[3], 3), d_q3 = round(a[4], 3), d_max = round(a[5], 3),
               r_median = round(b[3], 3), nRMSE_median = round(cc[3], 1), provinces_d_above_0.5 = sum(z$d > 0.5, na.rm = TRUE), provinces_r_below_0 = sum(z$r < 0, na.rm = TRUE), stringsAsFactors = FALSE) }))
  R <- c(R, md_table(sp), "", "### 3.3 Best and weakest provinces (detrended observations, provinces with at least 30 matched grid-years)", "")
  for (cr in CROPS) { z <- prov_d[prov_d$crop == cr & prov_d$n >= 30, ]; if (nrow(z) < 6) next; z <- z[order(-z$d), ]
    R <- c(R, sprintf("**%s** best five: %s.", cr, paste(sprintf("%s (d %.2f, r %.2f)", head(z$unit, 5), head(z$d, 5), head(z$r, 5)), collapse = "; ")),
              sprintf("**%s** weakest five: %s.", cr, paste(sprintf("%s (d %.2f, r %.2f)", tail(z$unit, 5), tail(z$d, 5), tail(z$r, 5)), collapse = "; ")), "") }
}
R <- c(R, "### 3.4 By country (detrended observations)", "")
if (!is.null(ctry_d)) R <- c(R, md_table(ctry_d[order(ctry_d$crop, -ctry_d$n), intersect(c("crop", "unit", "n", "n_grids", "d", "r", "MAE", "nRMSE", "PBIAS", "pct_within_30"), names(ctry_d))]), "")
R <- c(R, "### 3.5 Grid-cell level (detrended observations)", "")
if (!is.null(grid_d)) R <- c(R, md_table(do.call(rbind, lapply(split(grid_d, grid_d$crop), function(z) { a <- q3(z$d); b <- q3(z$r)
  data.frame(crop = z$crop[1], grid_cells = nrow(z), d_q1 = round(a[2], 3), d_median = round(a[3], 3), d_q3 = round(a[4], 3), r_q1 = round(b[2], 3), r_median = round(b[3], 3), r_q3 = round(b[4], 3),
             cells_with_fewer_than_8_years = sum(z$n_years < 8, na.rm = TRUE), stringsAsFactors = FALSE) }))), "",
  "Grid-cell metrics rest on few matched years per cell, so they are noisier than province metrics.", "")
R <- c(R, "## 4. Reproducibility check against the calibration stage", "",
  "Each province's final coefficients were simulated again and scored; the metrics should equal the ones the same set earned during calibration.", "")
if (!is.null(ver)) {
  vs <- do.call(rbind, lapply(split(ver, ver$crop), function(z) data.frame(crop = z$crop[1], provinces = nrow(z), median_abs_delta_d = round(stats::median(abs(z$delta_d), na.rm = TRUE), 4),
    median_abs_delta_r = round(stats::median(abs(z$delta_r), na.rm = TRUE), 4), provinces_within_0.01_in_d = sum(abs(z$delta_d) <= 0.01, na.rm = TRUE), max_abs_delta_d = round(max(abs(z$delta_d), na.rm = TRUE), 4), stringsAsFactors = FALSE)))
  big <- ver[order(-abs(ver$delta_d)), ]; big <- head(big, 10)
  R <- c(R, md_table(vs), "", "Largest differences:", "", md_table(data.frame(crop = big$crop, province = big$region, d_calibration = round(big$d_calibration, 3), d_final = round(big$d_final, 3), delta_d = big$delta_d)), "")
} else R <- c(R, "(verification table not available)", "")
R <- c(R, "## 5. Phenology of the final simulation", "",
  "Province means of planting day of year (PDOY) and days after planting to emergence (EDAP), anthesis (ADAP) and maturity (MDAP), summarised as the median across provinces.", "")
if (!is.null(phen)) R <- c(R, md_table(do.call(rbind, lapply(split(phen, phen$crop), function(z) data.frame(crop = z$crop[1], provinces = nrow(z),
  PDOY = round(stats::median(z$PDOY, na.rm = TRUE)), EDAP = round(stats::median(z$EDAP, na.rm = TRUE), 1), ADAP = round(stats::median(z$ADAP, na.rm = TRUE), 1), MDAP = round(stats::median(z$MDAP, na.rm = TRUE), 1), stringsAsFactors = FALSE)))), "")
R <- c(R, "## 6. Contents of this folder", "",
  md_table(data.frame(path = c("calibration/", "simulation/<Crop>/Summary_OUT/", "simulation/<Crop>/", "rasters/<Crop>/", "validation/", "results_finalrun/", "inputs/, shp/", "code/", "run_summary.csv", "MANIFEST.csv"),
    contents = c("final coefficient set per province, run database, literature range, round log",
      "DSSAT Summary.OUT of each province's final run", "grid-year simulated and observed yield with phenology; run summary",
      "GeoTIFFs: yield per simulated harvest year (about 41 years), all-year stack, long-term mean; grid-year, province and country tables",
      "metrics at grid, province, country, domain level for both observation sets; phenology; reproducibility check",
      "inputs for 52_plot_regional_maps.R (rank-1 tables, grid files)", "lookup tables, boundaries, observations", "the pipeline scripts, job files, model library and configuration (see code/README_CODE.txt)", "runs and computing time per crop", "every file with its size"))), "",
  "## 7. Notes and limitations", "",
  "- The observations used for calibration are also used here, so these metrics describe goodness of fit, not independent validation.",
  "- The observed yields track growing-season climate only weakly (separate analysis: regression R-squared of a few percent at most), which limits how high agreement can be. Interpret the correlation r with that ceiling in mind.",
  "- Provinces are keyed by name in the calibration pipeline. Nine admin-1 names occur in more than one country, and same-named provinces are treated as one unit there.",
  "- The literature ranges rest on a small number of published calibrations (rice in particular: one source, Senegal); 'inside the range' means 'has published precedent', not 'correct'.",
  "- Cassava observations are sparse (about nine years per cell, partly modelled snapshot years).",
  if (length(unrefined)) sprintf("- %s: no literature-constrained refinement rounds were run; the final sets are the best in-range sets of rounds 1 and 2.", paste(unrefined, collapse = ", ")),
  "- Grid-cell metrics use few matched years per cell and should be read as indicative.", "")
writeLines(R, file.path(OUT, "FINAL_REPORT.md"))

message("5/5 README, manifest, archive")
writeLines(c("WEST AFRICA DSSAT CALIBRATION - FINAL RUN PACKAGE", sprintf("Assembled %s from %s", now, PKG_ROOT), "",
  "Start with FINAL_REPORT.md (methods, final coefficients, validation tables, reproducibility check).", "",
  "FOLDERS", "  calibration/   final coefficient set per province (<Crop>_final_parameters_per_province.csv), the run database, literature range, round log",
  "  simulation/    DSSAT Summary.OUT per province (Summary_OUT/<run_id>.OUT), grid-year simulated vs observed yield, run summaries",
  "  rasters/       GeoTIFF yield rasters (0.5 degree, WGS84): one per year, an all-year stack and the long-term mean, with tables",
  "  validation/    validation_<level>_<obsset>.csv (level: grid, province, country, domain; obsset: detrended, actual),",
  "                 phenology_province.csv, verification_vs_calibration.csv",
  "  results_finalrun/, shp/, inputs/   inputs for the map script", "  code/          the pipeline scripts, job files, model library and configuration (README_CODE.txt)", "  calibration/best_iteration_parameters_all_crops.csv and final_parameters.xlsx: the best coefficient set per province, all crops", "",
  "REDRAW THE MAPS LOCALLY (R with sf, ggplot2, patchwork):",
  "  Rscript scripts/52_plot_regional_maps.R <this folder> --level=region --results-dir=results_finalrun", "",
  "Unit of calibration: admin-1 province; simulation years 1979 to 2017 are scored. Yields in kg/ha."), file.path(OUT, "README.txt"))
fl <- list.files(OUT, recursive = TRUE)
utils::write.csv(data.frame(file = fl, size_kb = round(file.size(file.path(OUT, fl)) / 1024, 1)), file.path(OUT, "MANIFEST.csv"), row.names = FALSE)
cat(sprintf("\npackage: %s | %d files, %.1f MB\n", OUT, length(fl), sum(file.size(file.path(OUT, fl))) / 1048576))
if (length(missing_items)) { cat("\nNOT FOUND (skipped):\n"); print(utils::head(unique(missing_items), 20)) }
if (MAKE_TAR) { old <- setwd(dirname(OUT)); rc <- system2("tar", c("-czf", paste0(basename(OUT), ".tar.gz"), basename(OUT))); setwd(old)
  if (rc == 0) cat("archive:", paste0(OUT, ".tar.gz"), sprintf("(%.1f MB)\n", file.size(paste0(OUT, ".tar.gz")) / 1048576)) else cat("tar failed (rc", rc, ") - the folder itself is complete\n") }
