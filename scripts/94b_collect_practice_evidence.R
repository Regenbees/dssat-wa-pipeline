# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-24 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/94b_collect_practice_evidence.R
# =============================================================================
# PRACTICE EVIDENCE (2026-10-23). Turns the single-scenario pilots (the same coefficient sets simulated under several water practices in each province,
# scored against the observations) into ONE long table: for every province and practice, the set with the lowest MAE and its observed / simulated yield and metrics.
# 94_allocate_practice.R reads this table. Run it where the pilot results are (the local test package of the pilots).
#
#   Rscript scripts/94b_collect_practice_evidence.R <PKG_ROOT> [--out=calibration_db/Rice_practice_evidence.csv]
# Pilot result folders looked for under <PKG_ROOT>/pilot/ (a folder is used only if it holds the marker file .done in each design folder):
#   results2/R###__rainfed, __supp250, __flood30    results3/R###__bund    results7/R###__supp350, __flood50    results6/R###__rainfed (WATER=N, diagnostic only, not allocated)
# Columns of the output: region, practice, runs, run_id, sim_mean, obs_mean, MAE, d, r, nRMSE, PBIAS, composite  (all of the lowest-MAE set; kg/ha)

args <- commandArgs(trailingOnly = TRUE); pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/94b_collect_practice_evidence.R <PKG_ROOT> [--out=...]")
PKG <- normalizePath(pos[1]); o <- grep("^--out=", args, value = TRUE); OUT <- if (length(o)) sub("^--out=", "", o[1]) else file.path(PKG, "calibration_db", "Rice_practice_evidence.csv")
source(file.path(PKG, "scripts", "hpc_ranking.R")); MET <- names(COMPOSITE_WEIGHTS); P <- file.path(PKG, "pilot")
sources <- list(list(dir = "results2", practices = c("rainfed", "supp250", "flood30")), list(dir = "results3", practices = "bund"), list(dir = "results7", practices = c("supp350", "flood50")), list(dir = "results8", practices = c("bundsupp250", "bundsupp350")))
rows <- list()
for (s in sources) {
  dd <- list.dirs(file.path(P, s$dir), recursive = FALSE); dd <- dd[file.exists(file.path(dd, ".done"))]
  for (d in dd) {
    pr <- sub("^.*__", "", basename(d)); if (!pr %in% s$practices) next
    sb <- read_all(file.path(d, "Rice", "subnational"), "[.]csv$"); if (is.null(sb)) next
    names(sb)[names(sb) == "unit"] <- "region"; sb <- sb[is.finite(sb$MAE), ]; if (!nrow(sb)) next
    sb$composite <- composite_score(sb[, MET, drop = FALSE]); b <- sb[which.min(sb$MAE), ]
    rows[[length(rows) + 1L]] <- data.frame(region = b$region, practice = pr, runs = nrow(sb), run_id = b$run_id, sim_mean = round(b$sim_mean), obs_mean = round(b$obs_mean), MAE = round(b$MAE, 1),
      d = round(b$d, 3), r = round(b$r, 3), nRMSE = round(b$nRMSE, 1), PBIAS = if ("PBIAS" %in% names(b)) round(b$PBIAS, 1) else NA_real_, composite = b$composite, stringsAsFactors = FALSE)
  }
}
ev <- do.call(rbind, rows); ev <- ev[order(ev$region, ev$practice), ]; dir.create(dirname(OUT), recursive = TRUE, showWarnings = FALSE); utils::write.csv(ev, OUT, row.names = FALSE)
cat(sprintf("%d rows: %d provinces x practices (%s) -> %s\n", nrow(ev), length(unique(ev$region)), paste(sort(unique(ev$practice)), collapse = ", "), OUT))
print(table(ev$practice))
