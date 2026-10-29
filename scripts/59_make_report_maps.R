# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/59_make_report_maps.R
# =============================================================================
# DRAW ALL THE REPORT MAPS LOCALLY (2026-10-06). Run on your PC against the
# report package that 58_collect_report_package.R built on the cluster (needs
# R with sf, ggplot2, patchwork, RColorBrewer - the cluster lacks sf, your PC
# has it). Draws, in order:
#   1. ROUND 1 accuracy maps            -> <pkg>/results/maps/
#   2. ROUND 2 accuracy maps            -> <pkg>/results_round2_only/maps/
#      (only provinces that have a round-2 winner are coloured)
#   3. FINAL accuracy maps              -> <pkg>/results_final/maps/
#      (each province's better of round 1 / round 2)
#   4. ROUND 1 vs ROUND 2 comparison    -> <pkg>/results_final/maps/
# Each accuracy map set is the same 6-panel figure per crop (r, d, MAE, nRMSE,
# and observed vs simulated grid-scale yield).
#
#   Rscript scripts/59_make_report_maps.R <PACKAGE_DIR> [crops]

args <- commandArgs(trailingOnly = TRUE)
if (!length(args)) stop("usage: Rscript scripts/59_make_report_maps.R <PACKAGE_DIR> [crops]")
PKG <- normalizePath(args[1])
crops <- if (length(args) >= 2) args[2] else NULL
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
sdir <- if (file.exists(file.path(PKG, "scripts", "52_plot_regional_maps.R"))) file.path(PKG, "scripts") else this_dir
rs <- file.path(R.home("bin"), "Rscript")
run <- function(label, script, extra = character(0)) {
  cat(sprintf("\n##### %s\n", label))
  a <- c(shQuote(file.path(sdir, script)), shQuote(PKG), if (!is.null(crops)) crops, extra)
  rc <- system2(rs, a)
  if (rc != 0) cat(sprintf("  (exit code %d - see messages above; usually a missing input for that step)\n", rc))
}
run("1/4 round 1 accuracy maps",        "52_plot_regional_maps.R", "--level=region")
run("2/4 round 2 accuracy maps",        "52_plot_regional_maps.R", c("--level=region", "--results-dir=results_round2_only"))
run("3/4 final accuracy maps",          "52_plot_regional_maps.R", c("--level=region", "--results-dir=results_final"))
run("4/4 round 1 vs round 2 comparison", "57_plot_round_comparison_maps.R")
cat("\nmaps are under:\n")
for (d in c("results/maps", "results_round2_only/maps", "results_final/maps"))
  cat(sprintf("  %-28s %d png\n", d, length(list.files(file.path(PKG, d), pattern = "[.]png$"))))
