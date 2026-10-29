# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-13 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/84_compare_swap_subset.R
# =============================================================================
# CO2 SWAP TEST, SUBSET (2026-10-12): the swap run covers only a few provinces. Compares, on exactly those grid-years,
# the share of valid (yield > 0) seasons and the yields of
#   A  hist-nat as delivered (CO2 284.7 ppm)               results_scen/hist-nat/<real>/<crop>
#   S  hist-nat weather with the historical CO2 column     <swap_dir>/hist-nat/<real>/<crop>
#   B  historicalssp245                                    results_scen/historicalssp245/<real>/<crop>
# Reading: S valid share close to B and far above A  => CO2 is the cause;  S close to A => the weather files are.
#
#   Rscript scripts/84_compare_swap_subset.R <PKG_ROOT> [swap_dir=results_co2test] [crop=Maize] [realization=r1i1p1f1]

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("usage: Rscript scripts/84_compare_swap_subset.R <PKG_ROOT> [swap_dir] [crop] [realization]")
g <- function(i, d) if (length(args) >= i && nzchar(args[i])) args[i] else d
PKG <- normalizePath(args[1]); SW <- g(2, "results_co2test"); CROP <- g(3, "Maize"); REAL <- g(4, "r1i1p1f1")
rd <- function(root, scen) {
  f <- file.path(PKG, root, scen, REAL, CROP, sprintf("%s_simulated_grid_year.csv.gz", CROP))
  if (!file.exists(f)) stop("missing ", f)
  utils::read.csv(gzfile(f), stringsAsFactors = FALSE)
}
S <- rd(SW, "hist-nat"); A <- rd("results_scen", "hist-nat"); B <- rd("results_scen", "historicalssp245")
key <- function(d) paste(d$GridID, d$Year)
k <- key(S); A <- A[key(A) %in% k, ]; B <- B[key(B) %in% k, ]
m <- merge(merge(S[, c("GridID", "Year", "region", "sim")], A[, c("GridID", "Year", "sim")], by = c("GridID", "Year"), suffixes = c("_S", "_A")),
           stats::setNames(B[, c("GridID", "Year", "sim")], c("GridID", "Year", "sim_B")), by = c("GridID", "Year"))
ok <- function(x) is.finite(x) & x > 0
cat(sprintf("%s %s: %d provinces, %d cells, %d grid-years in common\n\n", CROP, REAL, length(unique(m$region)), length(unique(m$GridID)), nrow(m)))
for (nm in c("A", "S", "B")) {
  v <- m[[paste0("sim_", nm)]]
  lab <- c(A = "A  hist-nat as delivered (CO2 284.7)", S = "S  hist-nat + historical CO2", B = "B  historicalssp245")[nm]
  cat(sprintf("%-38s valid %5.1f%% | valid mean %6.0f kg/ha\n", lab, 100 * mean(ok(v)), mean(v[ok(v)])))
}
bs <- ok(m$sim_S) & ok(m$sim_B)
if (any(bs)) cat(sprintf("\nwhere S and B are both valid (%d grid-years): S mean %.0f vs B mean %.0f kg/ha (ratio %.2f)\n", sum(bs), mean(m$sim_S[bs]), mean(m$sim_B[bs]), mean(m$sim_S[bs]) / mean(m$sim_B[bs])))
ra <- ok(m$sim_S) & !ok(m$sim_A)
cat(sprintf("failed in A but valid in S: %d of %d failed A grid-years (%.1f%%)\n", sum(ra), sum(!ok(m$sim_A)), 100 * sum(ra) / max(1, sum(!ok(m$sim_A)))))
cat("\nvalid share by province (A, S, B):\n")
pr <- do.call(rbind, lapply(split(m, m$region), function(z) data.frame(region = z$region[1], n = nrow(z), A = round(100 * mean(ok(z$sim_A))), S = round(100 * mean(ok(z$sim_S))), B = round(100 * mean(ok(z$sim_B))))))
print(pr, row.names = FALSE)
