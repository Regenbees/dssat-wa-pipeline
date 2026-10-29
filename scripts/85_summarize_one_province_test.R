# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-16 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/85_summarize_one_province_test.R
# =============================================================================
# SUMMARY OF THE ONE-PROVINCE TEST (2026-10-13): per crop, the share of valid (yield > 0) seasons and the mean valid
# yield on the SAME grid-years under the three weather sets written by hpc/test_one_province_per_crop.sh.
#
#   Rscript scripts/85_summarize_one_province_test.R <PKG_ROOT> [out=results_test] [crops=Maize,Rice,Cassava,PearlMillet,Sorghum] [sets=hist-nat,hist-nat_co2,historical]
#
# Reading per crop: hist-nat_co2 close to historical and far above hist-nat => CO2 is the cause of the failures;
# hist-nat_co2 close to hist-nat => the weather files (or how they are read) are the cause.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("usage: Rscript scripts/85_summarize_one_province_test.R <PKG_ROOT> [out] [crops]")
g <- function(i, d) if (length(args) >= i && nzchar(args[i])) args[i] else d
PKG <- normalizePath(args[1]); OUT <- g(2, "results_test"); CROPS <- strsplit(g(3, "Maize,Rice,Cassava,PearlMillet,Sorghum"), ",")[[1]]
SETS <- strsplit(g(4, "hist-nat,hist-nat_co2,historical"), ",")[[1]]; SHORT <- list("hist-nat" = "nat", "hist-nat_co2" = "natCO2", "historical" = "hist")
rd <- function(s, c) {
  f <- file.path(PKG, OUT, s, c, sprintf("%s_simulated_grid_year.csv.gz", c))
  if (!file.exists(f)) return(NULL)
  d <- utils::read.csv(gzfile(f), stringsAsFactors = FALSE); d[, c("GridID", "Year", "sim")]
}
ok <- function(x) is.finite(x) & x > 0
res <- list()
for (c in CROPS) {
  t <- lapply(SETS, rd, c = c); names(t) <- SETS
  miss <- vapply(t, is.null, TRUE)
  if (all(miss)) { cat(sprintf("%-12s no output at all\n", c)); next }
  if (any(miss)) cat(sprintf("%-12s no output for: %s (table shows the other sets)\n", c, paste(SETS[miss], collapse = ", ")))
  have <- SETS[!miss]
  m <- Reduce(function(a, b) merge(a, b, by = c("GridID", "Year")), Map(function(d, s) stats::setNames(d, c("GridID", "Year", s)), t[have], have))
  row <- data.frame(crop = c, grid_years = nrow(m), cells = length(unique(m$GridID)), stringsAsFactors = FALSE)
  for (s in SETS) row[[paste0("valid_", SHORT[[s]])]] <- if (s %in% have) round(100 * mean(ok(m[[s]])), 1) else NA_real_
  for (s in SETS) row[[paste0("mean_", SHORT[[s]])]] <- if (s %in% have) round(mean(m[[s]][ok(m[[s]])])) else NA_real_
  res[[c]] <- row
}
if (length(res)) {
  r <- do.call(rbind, res)
  r <- r[, !vapply(r, function(x) all(is.na(x)), TRUE), drop = FALSE]   # drop a weather set that has no output for any crop
  cat("valid season share (%) and mean valid yield (kg/ha) per weather set; nat = hist-nat as delivered, natCO2 = hist-nat with historical CO2, hist = historicalssp245\n")
  print(r, row.names = FALSE)
}
tf <- file.path(PKG, OUT, "timing.csv")
if (file.exists(tf)) { tm <- utils::read.csv(tf); if (any(tm$rc != 0)) { cat("\nruns that returned a non-zero code:\n"); print(tm[tm$rc != 0, ], row.names = FALSE) } }
