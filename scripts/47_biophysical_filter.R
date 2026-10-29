# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-28 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/47_biophysical_filter.R
# =============================================================================
# Biophysical PLAUSIBILITY filter for the full-permutation design (2026-07-29
# request): the full-permutation grid crosses every genetic coefficient
# independently, which produces internally-inconsistent genotypes no real
# breeding program would combine (e.g. shortest-possible vegetative duration
# AND shortest-possible grain-fill duration AND smallest-possible kernel
# number, all at once). A hand-derived thermal-time-to-calendar-days
# conversion was tried and found unreliable (tested against a real Maize
# cultivar: P1=259 GDD predicted ~13 days emergence-to-silking, versus the
# literature range of 35-95 days already used in hpc/hpc_ranking.R --
# CERES-Maize has intermediate phenology stages P1 alone doesn't capture).
#
# Used instead: a MAHALANOBIS DISTANCE test, a standard multivariate-outlier
# statistic. Every crop's real (DSSAT-native) + literature-reviewed cultivars
# are actual, field-validated genotypes, so their joint coefficient
# distribution already encodes what "biophysically real" combinations look
# like. This fits a mean vector + covariance matrix to those real cultivars'
# KEPT genetic coefficients (management parameters like fert_abs_kg are
# deliberate sensitivity levers, not cultivar traits, and are left untouched,
# fully crossed), then measures how far each full-permutation combination
# sits from that empirical cloud. Rows beyond a chi-square cutoff are
# dropped. Threshold is 95% for Maize/Rice/Sorghum/PearlMillet (62-175 real
# cultivars each) and a looser 99% for Cassava specifically, since its 23
# real+literature cultivars against 6 kept dimensions is a much thinner
# sample for covariance estimation (flagged as a real statistical caveat,
# not treated as equally reliable as the other 4 crops).
#
# The EXISTING post-simulation phenology checks in hpc_ranking.R
# (eligible_runs(), A2M_RANGE/E2A_RANGE/CASSAVA_EDAP_RANGE) are UNCHANGED and
# remain a second, independent validation layer once runs actually execute
# against real DSSAT output -- this filter runs BEFORE any simulation, on
# the coefficient combinations themselves.
#
#   Rscript scripts/47_biophysical_filter.R

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
repo <- normalizePath(file.path(root, ".."))
OUT_DIR <- file.path(repo, "Outputs", "calibration")

crops <- c("Maize", "Rice", "Sorghum", "PearlMillet", "Cassava")
# Cassava tightened from 99% -> 95% (2026-07-29 request: "reduce a bit more
# combinations in cassava") -- now matches the same threshold as every other
# crop, no longer treated as a special looser case despite its thinner
# 23-cultivar sample (still flagged as less statistically robust in the PDF).
CHISQ_PCT <- c(Maize = 0.95, Rice = 0.95, Sorghum = 0.95, PearlMillet = 0.95, Cassava = 0.95)
REVISED <- read.csv(file.path(root, "config", "revised_coefficient_intervals.csv"), stringsAsFactors = FALSE)

summary_rows <- list()
for (crop in crops) {
  # kept genetic coefficients = every gencoef this crop has an interval for
  # (config/revised_coefficient_intervals.csv lists ALL of a crop's original
  # coefficients, kept or dropped) that ALSO survived into the full-
  # permutation file's own columns (scripts/45's GENCOEF_KEEP already dropped
  # the rest) -- derived from the actual files, not hardcoded, so this can't
  # silently drift out of sync if scripts/45's kept-coefficient list changes.
  perm_f <- file.path(OUT_DIR, sprintf("%s_full_permutation.csv", crop))
  perm_cols <- names(read.csv(perm_f, nrows = 1, stringsAsFactors = FALSE))
  pars <- intersect(REVISED$param[REVISED$crop == crop], perm_cols)

  db <- read.csv(file.path(OUT_DIR, sprintf("%s_calibration_db.csv", crop)), stringsAsFactors = FALSE)
  real <- db[db$source %in% c("existing_cultivar", "literature_cultivar") &
             db$fert_level == "base" & db$sow_offset == 0, ]
  X <- as.matrix(real[, pars, drop = FALSE])
  X <- X[stats::complete.cases(X), , drop = FALSE]
  mu <- colMeans(X); S <- stats::cov(X)

  perm <- read.csv(perm_f, stringsAsFactors = FALSE)
  Y <- as.matrix(perm[, pars, drop = FALSE])
  d2 <- stats::mahalanobis(Y, mu, S)
  thresh <- stats::qchisq(CHISQ_PCT[[crop]], df = length(pars))
  keep <- is.finite(d2) & d2 <= thresh

  n_before <- nrow(perm)
  perm_filtered <- perm[keep, , drop = FALSE]
  n_after <- nrow(perm_filtered)

  write.csv(perm_filtered, perm_f, row.names = FALSE)

  message(sprintf("%-12s real cultivars n=%3d, dims=%d, chi2 @ %.0f%% = %.1f",
                  crop, nrow(X), length(pars), CHISQ_PCT[[crop]] * 100, thresh))
  message(sprintf("             %6d -> %6d combinations (%.1f%% pass) -> %s",
                  n_before, n_after, 100 * n_after / n_before, perm_f))
  summary_rows[[crop]] <- data.frame(crop = crop, n_real = nrow(X), dims = length(pars),
    chisq_pct = CHISQ_PCT[[crop]], before = n_before, after = n_after,
    pct_pass = round(100 * n_after / n_before, 1), stringsAsFactors = FALSE)
}
s <- do.call(rbind, summary_rows)
cat("\n=== biophysical plausibility filter (Mahalanobis distance) ===\n")
print(s, row.names = FALSE)
cat("\nGrand total after filter (full-permutation rows only, all 5 crops):", sum(s$after), "\n")
