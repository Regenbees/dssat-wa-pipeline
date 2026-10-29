# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-12 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/83_diagnose_scenario_failures.R
# =============================================================================
# WHY DO SOME SCENARIO RUNS FAIL? (2026-10-11) Compares the grid-year yield tables of two scenarios for the same
# realization and crop: what the failed values are (-99 or 0), how failures vary by decade and latitude, which
# provinces fail most, and on grid-years valid in BOTH scenarios how much the yield differs.
#
#   Rscript scripts/83_diagnose_scenario_failures.R <PKG_ROOT> [results_root=results_scen] [crop=Maize] [realization=r1i1p1f1]
#                                                   [a=hist-nat] [b=historicalssp245]

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("usage: Rscript scripts/83_diagnose_scenario_failures.R <PKG_ROOT> [results_root] [crop] [realization] [scenario_a] [scenario_b]")
g <- function(i, d) if (length(args) >= i && nzchar(args[i])) args[i] else d
PKG <- normalizePath(args[1]); ROOT <- file.path(PKG, g(2, "results_scen")); CROP <- g(3, "Maize"); REAL <- g(4, "r1i1p1f1"); A <- g(5, "hist-nat"); B <- g(6, "historicalssp245")
rd <- function(s) utils::read.csv(gzfile(file.path(ROOT, s, REAL, CROP, sprintf("%s_simulated_grid_year.csv.gz", CROP))), stringsAsFactors = FALSE)
a <- rd(A); b <- rd(B); lk <- utils::read.csv(file.path(PKG, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
cat(sprintf("%s %s %s: %d grid-years in %s, %d in %s\n\n", CROP, REAL, "tables", nrow(a), A, nrow(b), B))
for (nm in c(A, B)) { d <- if (nm == A) a else b; bad <- d$sim[!is.finite(d$sim) | d$sim <= 0]
  cat(sprintf("%-18s valid (>0): %5.1f%% | failed %d: values %s | valid mean %.0f, median %.0f, p90 %.0f kg/ha\n", nm, 100 * mean(is.finite(d$sim) & d$sim > 0), length(bad),
              paste(sprintf("%s x%d", names(table(bad)), as.integer(table(bad))), collapse = ", "), mean(d$sim[d$sim > 0]), stats::median(d$sim[d$sim > 0]), stats::quantile(d$sim[d$sim > 0], .9))) }
m <- merge(a[, c("GridID", "Year", "sim", "region")], b[, c("GridID", "Year", "sim")], by = c("GridID", "Year"), suffixes = c("_a", "_b"))
oka <- is.finite(m$sim_a) & m$sim_a > 0; okb <- is.finite(m$sim_b) & m$sim_b > 0
cat(sprintf("\npaired grid-years: %d | valid in both %.1f%% | valid only in %s %.1f%% | valid only in %s %.1f%% | failed in both %.1f%%\n", nrow(m),
            100 * mean(oka & okb), B, 100 * mean(!oka & okb), A, 100 * mean(oka & !okb), 100 * mean(!oka & !okb)))
if (any(oka & okb)) cat(sprintf("where both are valid: %s mean %.0f vs %s mean %.0f kg/ha (ratio %.2f); median grid-year ratio %.2f\n", A, mean(m$sim_a[oka & okb]), B, mean(m$sim_b[oka & okb]),
    mean(m$sim_a[oka & okb]) / mean(m$sim_b[oka & okb]), stats::median(m$sim_a[oka & okb] / m$sim_b[oka & okb])))
m$decade <- 10 * (m$Year %/% 10); m$lat <- lk$lat[match(m$GridID, lk$GridID)]; m$latband <- cut(m$lat, c(0, 8, 10, 12, 14, 16, 30))
cat("\nshare of grid-years FAILED, by decade:\n"); print(round(100 * tapply(!oka, m$decade, mean), 1)); cat("   same for", B, "\n"); print(round(100 * tapply(!okb, m$decade, mean), 1))
cat("\nshare FAILED in", A, "by latitude band (degrees N):\n"); print(round(100 * tapply(!oka, m$latband, mean), 1))
cat("\nshare FAILED in", A, "- ten provinces with the most failures (grid-years):\n")
pr <- sort(tapply(!oka, m$region, sum), decreasing = TRUE); print(head(pr, 10))
cat("\nshare FAILED per grid cell in", A, "- distribution (share of the 59 years failed):\n")
sh <- tapply(!oka, m$GridID, mean); print(round(stats::quantile(sh, c(0, .1, .25, .5, .75, .9, 1)), 2))
cat("cells that fail in EVERY year:", sum(sh == 1), "of", length(sh), "| cells that never fail:", sum(sh == 0), "\n")

# ---- what do the failed seasons look like? (crop development columns of the yield table) ----
ph_cols <- intersect(c("PDOY", "EDAP", "ADAP", "MDAP", "EM2MAT"), names(a))
if (length(ph_cols)) {
  cat("\ncrop development of valid and failed seasons (share with a positive value; mean of the positive values):\n")
  for (nm in c(A, B)) { d <- if (nm == A) a else b; ok <- is.finite(d$sim) & d$sim > 0
    for (grp in c("valid", "failed")) { z <- d[if (grp == "valid") ok else !ok, ph_cols, drop = FALSE]
      if (!nrow(z)) next
      cat(sprintf("  %-18s %-6s n=%-7d ", nm, grp, nrow(z)))
      cat(paste(vapply(ph_cols, function(cn) { v <- suppressWarnings(as.numeric(z[[cn]])); sprintf("%s %3.0f%% (%s)", cn, 100 * mean(is.finite(v) & v > 0), if (any(is.finite(v) & v > 0)) sprintf("%.0f", mean(v[is.finite(v) & v > 0])) else "-") }, ""), collapse = " | "), "\n") } }
  cat("  (EDAP/ADAP/MDAP = days after planting to emergence/anthesis/maturity; a failed season with ADAP present flowered but set no grain)\n")
} else cat("\n(no crop-development columns in the table)\n")
