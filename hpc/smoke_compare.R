# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-02
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/smoke_compare.R
# =============================================================================
# REPRODUCTION CHECK of slurm/smoke_test.sh: compares the yields just simulated for one province per crop (W5E5, 1979-2017,
# final parameters) with the yields of the project's own final run on the PIK cluster (tests/reference/smoke_reference_w5e5.csv,
# taken from results_finalrun/validation). Pass = at least 99 % of the grid-years within 1 kg/ha for every crop.
#
#   Rscript scripts/smoke_compare.R <PKG_ROOT> [--results=results_smoke] [--reference=tests/reference/smoke_reference_w5e5.csv] [--crops=Maize,Rice]
# Writes <results>/SMOKE_RESULT.csv and exits with 1 if a crop fails or is missing.
args <- commandArgs(trailingOnly = TRUE); pos <- args[!startsWith(args, "--")]
getarg <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
PKG <- normalizePath(if (length(pos)) pos[1] else ".")
RES <- file.path(PKG, getarg("results", "results_smoke")); REF <- getarg("reference", file.path(PKG, "tests", "reference", "smoke_reference_w5e5.csv"))
ref <- utils::read.csv(REF, stringsAsFactors = FALSE); out <- list()
crops <- getarg("crops", "")   # only the crops that were simulated (smoke_test.sh --crops=...); default all of the reference
if (nzchar(crops)) ref <- ref[ref$crop %in% strsplit(crops, ",")[[1]], ]
for (cr in unique(ref$crop)) {
  r <- ref[ref$crop == cr, ]; f <- file.path(RES, cr, sprintf("%s_simulated_grid_year.csv.gz", cr))
  s <- if (file.exists(f)) utils::read.csv(gzfile(f), stringsAsFactors = FALSE) else NULL
  m <- if (is.null(s)) data.frame() else merge(r, s[, c("GridID", "Year", "sim")], by = c("GridID", "Year"), suffixes = c("_reference", "_here"))
  ok <- if (nrow(m)) 100 * mean(abs(m$sim_here - m$sim_reference) <= 1, na.rm = TRUE) else NA
  out[[cr]] <- data.frame(crop = cr, run_id = r$run_id[1], reference_grid_years = nrow(r), matched_grid_years = nrow(m), within_1kg_pct = round(ok, 2),
                          mean_reference = round(mean(r$sim)), mean_here = if (nrow(m)) round(mean(m$sim_here)) else NA,
                          max_abs_difference = if (nrow(m)) round(max(abs(m$sim_here - m$sim_reference), na.rm = TRUE), 1) else NA,
                          result = if (is.finite(ok) && ok >= 99 && nrow(m) >= 0.99 * nrow(r)) "PASS" else "FAIL", stringsAsFactors = FALSE)
}
o <- do.call(rbind, out); dir.create(RES, showWarnings = FALSE, recursive = TRUE); utils::write.csv(o, file.path(RES, "SMOKE_RESULT.csv"), row.names = FALSE)
print(o, row.names = FALSE)
cat(if (all(o$result == "PASS")) "\nREPRODUCED: every tested crop gives the project's yields on this cluster\n" else "\nNOT REPRODUCED for the crops marked FAIL (see docs/PORTING.md, 'If the smoke test fails')\n")
quit(save = "no", status = if (all(o$result == "PASS")) 0L else 1L)
