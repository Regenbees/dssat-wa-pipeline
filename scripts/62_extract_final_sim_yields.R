# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-08 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/62_extract_final_sim_yields.R
# =============================================================================
# SIMULATED GRID-YEAR YIELDS OF THE FINAL WINNERS (2026-10-06). Run on the
# CLUSTER after 56_finalize_round2.R. For every province, takes the run that
# 56 chose as its final winner (round 1 or round 2) and pulls that run's
# archived Summary.OUT, keeping only the grids that belong to the province.
# The result is the simulated counterpart of the observation file, one row per
# grid and harvest year, which 63_regional_climate_regression.R regresses on
# climate exactly as it does the observed yield.
#
# Needs no terra / sf (unlike hpc_rasterize_best.R --by=final): it only reads
# Summary.OUT through hpc_common.R's collect_rows(), so the Year is the same
# harvest year (HYEAR) the calibration itself scored against.
#
#   Rscript scripts/62_extract_final_sim_yields.R [crops] [--out=<PKG>/results_final/sim_yields] [--table=final|litfinal]
#
# Output per crop: <out>/<Crop>_final_sim_grid_year.csv
#   GridID, Year, sim (kg/ha), region, country, run_id, final_round

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
PKG <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."))
CROPS <- if (length(pos)) strsplit(pos[1], ",")[[1]] else c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
TABLE <- getarg("table", "final")   # "litfinal" = literature-constrained final sets (75_literature_refine.R)
OUT <- getarg("out", file.path(PKG, if (identical(TABLE, "final")) "results_final" else paste0("results_", TABLE), "sim_yields"))
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)

adm <- utils::read.csv(file.path(PKG, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)

for (crop in CROPS) {
  ff <- file.path(PKG, "calibration_db", sprintf("%s_%s_best_per_region.csv", crop, TABLE))
  if (!file.exists(ff)) ff <- file.path(PKG, "calibration_db", "lit", sprintf("%s_%s_best_per_region.csv", crop, TABLE))   # literature-loop tables live in calibration_db/lit/
  if (!file.exists(ff)) { message(sprintf("%-12s no %s - run 56_finalize_round2.R first - skipping", crop, basename(ff))); next }
  fin <- utils::read.csv(ff, stringsAsFactors = FALSE)
  CROP <- crop
  source(file.path(PKG, "scripts", "hpc_common.R"), local = FALSE)
  db <- utils::read.csv(file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", crop)), stringsAsFactors = FALSE)
  yc <- db$yield_col[1]

  w <- merge(adm[, c("GridID", "region", "country_shp")], fin[, c("region", "final_run_id", "final_round", "summary_out_dir")], by = "region")
  key <- paste(w$final_run_id, w$summary_out_dir, sep = "@@")
  by_key <- split(seq_len(nrow(w)), key)
  message(sprintf("\n%s: %d grids in %d provinces, %d distinct winning runs", crop, nrow(w), length(unique(w$region)), length(by_key)))
  parts <- lapply(names(by_key), function(k) {
    p <- strsplit(k, "@@", fixed = TRUE)[[1]]
    sdir <- file.path(PKG, p[2], p[1])
    if (!file.exists(file.path(sdir, "Summary.OUT"))) { message("  WARNING: missing ", sdir, "/Summary.OUT"); return(NULL) }
    s <- collect_rows(sdir, yc)
    ii <- by_key[[k]]
    s <- s[s$GridID %in% w$GridID[ii], c("GridID", "Year", "sim")]
    if (!nrow(s)) return(NULL)
    m <- w[ii, ][match(s$GridID, w$GridID[ii]), ]
    data.frame(GridID = s$GridID, Year = s$Year, sim = s$sim, region = m$region, country = m$country_shp,
               run_id = p[1], final_round = m$final_round, stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, parts)
  if (is.null(out) || !nrow(out)) { message("  no simulated rows for ", crop); next }
  out <- out[is.finite(out$sim) & out$sim >= 0, ]
  of <- file.path(OUT, sprintf("%s_final_sim_grid_year.csv", crop))
  utils::write.csv(out, of, row.names = FALSE)
  message(sprintf("  %d grid-years (%d grids, years %d-%d) -> %s", nrow(out), length(unique(out$GridID)), min(out$Year), max(out$Year), of))
}
