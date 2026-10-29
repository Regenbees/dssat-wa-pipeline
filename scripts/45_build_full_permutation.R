# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-08-23 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/45_build_full_permutation.R
# =============================================================================
# Build a FULL PERMUTATION (cartesian product) calibration_db per crop across
# EXACTLY 8 parameters (2026-07-28 request), each with EXACTLY 3 values:
# genetic coefficients get c(min, mid, max) from their revised interval
# bounds (config/revised_coefficient_intervals.csv); management parameters
# (density_pct, fert_abs_kg, rue_pct/harvest_dap, sow_offset) get fixed,
# agronomically-round 3-value sets rather than a derived min/mid/max.
#
# Cassava originally had 12 parameters (8 genetic coefficients + 4
# management), reduced to 8 like every other crop by keeping only its top-4
# most sensitive genetic coefficients (LLIFA, NODWT, LAXS, BR1FX). Per PDF-
# comment review (2026-07-29): B01ND/B12ND (the 2 most sensitive of the 4
# previously-dropped coefficients) were added back, and harvest_dap was
# briefly dropped then RESTORED per a later request the same day -- Cassava
# is now the one approved exception at 10 parameters instead of 8 (see
# GENCOEF_KEEP/EXPECTED_PARAMS below). The same review also widened
# sow_offset from 3 to 5 values for every crop, and overrode 3 specific
# (crop, param) minimums that looked disproportionately small next to their
# own mid/max (see PARAM_VALUE_OVERRIDE).
#
# PearlMillet is now the second exception, at 9 parameters instead of 8
# (2026-08-19): production runs showed EVERY PearlMillet row failing to
# match any observed yield, traced to P2R (photoperiod sensitivity) being
# left fixed at its base cultivar's un-calibrated default, which combined
# with the sow_offset sweep pushed some combinations into >200-day
# simulated cycles under DSSAT's own harvest-at-maturity logic (see
# GENCOEF_KEEP). P2R is now calibrated like every other genetic coefficient.
#
# A downstream Mahalanobis-distance biophysical-plausibility filter
# (scripts/47_biophysical_filter.R) is applied AFTER this script, on the
# genetic-coefficient columns only, before merging with the base cultivar
# rows -- see that script for details.
#
# ADDED alongside the existing real+literature-cultivar rows built by
# 36_build_calibration_db.R (this script only replaces what the earlier
# sensitivity-weighted-levels design produced, not the base cultivar rows).
#
#   Rscript scripts/45_build_full_permutation.R

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
repo <- normalizePath(file.path(root, ".."))
OUT_DIR <- file.path(repo, "Outputs", "calibration")

crops <- c("Maize", "Rice", "Sorghum", "PearlMillet", "Cassava")
REVISED <- read.csv(file.path(root, "config", "revised_coefficient_intervals.csv"), stringsAsFactors = FALSE)
MODEL <- c(Maize = "MZCER048", Rice = "RICER048", Sorghum = "SGCER048",
          PearlMillet = "MLCER048", Cassava = "CSYCA048")
YIELD_COL <- c(Maize = "HWAM", Rice = "HWAM", Sorghum = "HWAM",
              PearlMillet = "HWAM", Cassava = "HWAHF")

# Cassava's kept genetic coefficients: originally top-4 by West-Africa
# sensitivity rank (LLIFA/NODWT/LAXS/BR1FX); per PDF-comment review (2026-07-
# 29), B01ND/B12ND (the 2 most sensitive of the 4 previously-dropped
# coefficients, ranks 9 and 10) were added back in their place. harvest_dap
# was briefly dropped, then RESTORED per a later request (2026-07-29) --
# Cassava is now the one crop with 10 parameters instead of 8 (6 genetic
# coefficients + 4 management), confirmed with the user. Every other crop
# keeps all of its genetic coefficients unchanged.
GENCOEF_KEEP <- list(Cassava = c("LLIFA", "NODWT", "LAXS", "BR1FX", "B01ND", "B12ND"),
                     # PearlMillet: P2R (photoperiod sensitivity) added 2026-08-19 after
                     # production runs showed EVERY PearlMillet row failing to match any
                     # observed yield - traced to P2R being left fixed at whatever the base
                     # cultivar's un-calibrated default was (e.g. 125.0 for "NORTH VARIETY"),
                     # which combined with the sow_offset sweep (-30..30d) pushed some
                     # cultivar/offset combinations into >200-day simulated cycles (DSSAT's
                     # own harvest-at-maturity logic, not a code bug - see MLCER048.CUL).
                     # Range (10-766.3, config/revised_coefficient_intervals.csv) is the real
                     # empirical spread across MLCER048.CUL's ~30 cultivars, EXCLUDING the
                     # two IB0015/IB0016 "SaniobaB" duplicate entries at exactly 999.9 (a
                     # suspiciously round repeated value - almost certainly a DSSAT sentinel
                     # for "photoperiod insensitive", not a real measurement).
                     PearlMillet = c("P1", "P5", "G1", "G4", "P2R"))
# management parameters explicitly dropped from calibration per crop (none
# currently -- harvest_dap was dropped then restored, see above).
MGMT_DROP <- list()

# fixed management grids -- agronomically round sets, not derived from a
# continuous min/mid/max. sow_offset widened from 3 to 5 values (2026-07-29
# PDF comment, the later/more-frequent of two conflicting edits, confirmed
# with the user) -- the one management parameter that does NOT hold to the
# "exactly 3 values" rule.
MGMT_FIXED <- list(
  fert_abs_kg = c(0, 40, 80),
  density_pct = c(-50, 0, 50),
  rue_pct     = c(-10, 0, 10),
  sow_offset  = c(-30, -15, 0, 15, 30),
  harvest_dap = c(300, 360, 420)
)
# per-crop management overrides, replacing the shared MGMT_FIXED set above --
# 2026-07-29 PDF comments on Cassava specifically asked to remove one value
# from each of fert_abs_kg/harvest_dap (its top end) and narrow sow_offset
# back to 3 values (a tighter -20/0/20 instead of the 5-value -30..30 every
# other crop uses), further reducing Cassava's combination count.
# harvest_dap raised from 300->330 (2026-08-19 request): keeps the shorter
# end of the sweep further from the 360-day option while both stay clear of
# the 420-day value already excluded above - also directly reduces
# per-iteration simulation time (see hpc_common.R Y1 comment - harvest_dap
# is the dominant driver of how long a Cassava iteration takes to run).
MGMT_OVERRIDE <- list(
  Cassava = list(
    fert_abs_kg = c(0, 40),
    harvest_dap = c(330, 360),
    sow_offset  = c(-20, 0, 20)
  )
)
HAS_RUE <- c(Maize = TRUE, Rice = FALSE, Sorghum = TRUE, PearlMillet = TRUE, Cassava = FALSE)
HAS_HARVEST <- c(Maize = FALSE, Rice = FALSE, Sorghum = FALSE, PearlMillet = FALSE, Cassava = FALSE)

# each crop's exact management-parameter set. Explicit (not derived from
# HAS_RUE/HAS_HARVEST above, which don't actually reconstruct Cassava's real
# set - it needs harvest_dap despite HAS_HARVEST[Cassava]=FALSE, confirmed by
# EXPECTED_PARAMS=10 with 6 GENCOEF_KEEP coefficients requiring 4 management
# params, and MGMT_OVERRIDE already carrying Cassava-specific harvest_dap
# values). 2026-08-19: replaces the old sensitivity_<crop>.csv-derived
# `intersect(names(MGMT_FIXED), all_pars)` logic - those files lived only in
# a session-scratch temp dir and no longer exist anywhere durable. Every
# entry here is cross-checked against EXPECTED_PARAMS (gencoef count + mgmt
# count must equal it) and the crop-specific comments throughout this file.
MGMT_KEEP <- list(
  Maize       = c("density_pct", "fert_abs_kg", "rue_pct", "sow_offset"),
  Rice        = c("density_pct", "fert_abs_kg", "sow_offset"),
  Sorghum     = c("density_pct", "fert_abs_kg", "rue_pct", "sow_offset"),
  PearlMillet = c("density_pct", "fert_abs_kg", "rue_pct", "sow_offset"),
  Cassava     = c("density_pct", "fert_abs_kg", "sow_offset", "harvest_dap")
)

# every crop must land on exactly this many parameters (Cassava is the
# approved exception at 10; PearlMillet is now 9, +1 for P2R - see
# GENCOEF_KEEP/MGMT_DROP above).
EXPECTED_PARAMS <- c(Maize = 8L, Rice = 8L, Sorghum = 8L, PearlMillet = 9L, Cassava = 10L)

# whole-number coefficients: P1/G2/G4/P5 round to 0 decimals; every other
# parameter rounds to at most 1 decimal. EXCEPT Rice's G2 -- same letter name
# as Maize/Sorghum's G2, but a completely different physical quantity at a
# completely different scale (single grain weight in grams, ~0.015-0.03, vs
# kernel number in the hundreds) -- rounding it to a whole number collapses
# every value to 0, destroying the dimension entirely (confirmed in an
# earlier pass). Kept at its native fine precision instead.
# SAME bug, PearlMillet's G4 (2026-08-19): range is 0.5-20
# (revised_coefficient_intervals.csv) - "scaler for partitioning of
# assimilates to the panicle". Rounding its min (0.5) to 0 decimals produced
# G4=0 (round-half-to-even), i.e. a cultivar with ZERO grain partitioning -
# guaranteed near-total crop failure (HWAM~0), which then never satisfies
# DSSAT's maturity criteria and keeps running the season indefinitely
# (worsening year over year: 183 -> 246 -> 347 days, crossing further into
# each subsequent year) - this, not photoperiod/P1/P5/P2R, was the actual
# cause of the "no matching GridID/Year rows" failures traced to full-
# permutation rows drawing G4 at its minimum.
WHOLE_NUMBER_PARS <- c("P1", "G2", "G4", "P5")
WHOLE_NUMBER_EXCEPTIONS <- list(Rice = "G2", PearlMillet = "G4")
round_val <- function(x, param, crop) {
  is_exception <- crop %in% names(WHOLE_NUMBER_EXCEPTIONS) && param %in% WHOLE_NUMBER_EXCEPTIONS[[crop]]
  if (is_exception) return(round(x, 4))
  round(x, if (param %in% WHOLE_NUMBER_PARS) 0 else 1)
}

# Explicit 3-value overrides for specific (crop, param) pairs, replacing the
# plain min/mid/max derivation -- 2026-07-29 PDF comments flagged these
# minimums as unrealistically small next to their own mid/max:
#  - Maize P1 (5, 228, 450): min replaced with the range's 25th percentile
#    (5 + 0.25*(450-5) = 116.25 -> 116, whole number) instead of the true
#    floor; mid/max unchanged.
#  - Rice P2R (5, 152.5, 300): same fix, 25th percentile of 5-300 = 78.75 ->
#    78.8 (1 decimal, P2R is not a whole-number-rounded parameter).
#  - Sorghum G1 (0, 11, 22): literal substitution per the comment ("replace 0
#    with 5") -- mid/max left as they were, not recomputed from a new range.
#  - Cassava B01ND (231, 715.5, 1200): top value (1200) removed per PDF
#    comment ("remove 1200"), leaving 2 values instead of 3.
PARAM_VALUE_OVERRIDE <- list(
  Maize   = list(P1 = c(116, 228, 450)),
  Rice    = list(P2R = c(78.8, 152.5, 300)),
  Sorghum = list(G1 = c(5, 11, 22)),
  Cassava = list(B01ND = c(231, 715.5))
)

summary_rows <- list()
for (crop in crops) {
  # gencoef_pars: GENCOEF_KEEP overrides (Cassava, PearlMillet) when a crop
  # only keeps a subset of its genotype file's coefficients; otherwise every
  # coefficient REVISED has an interval for (already the final, decided set -
  # see revised_coefficient_intervals.csv).
  gencoef_pars <- if (crop %in% names(GENCOEF_KEEP)) GENCOEF_KEEP[[crop]] else
    unique(REVISED$param[REVISED$crop == crop])
  mgmt_pars <- MGMT_KEEP[[crop]]
  if (crop %in% names(MGMT_DROP)) mgmt_pars <- setdiff(mgmt_pars, MGMT_DROP[[crop]])
  pars <- c(gencoef_pars, mgmt_pars)
  stopifnot(length(pars) == EXPECTED_PARAMS[[crop]])

  grids <- lapply(pars, function(p) {
    if (crop %in% names(MGMT_OVERRIDE) && p %in% names(MGMT_OVERRIDE[[crop]]))
      return(MGMT_OVERRIDE[[crop]][[p]])
    if (p %in% names(MGMT_FIXED)) return(MGMT_FIXED[[p]])
    if (crop %in% names(PARAM_VALUE_OVERRIDE) && p %in% names(PARAM_VALUE_OVERRIDE[[crop]]))
      return(PARAM_VALUE_OVERRIDE[[crop]][[p]])
    r <- REVISED[REVISED$crop == crop & REVISED$param == p, ]
    lo <- r$min[1]; hi <- r$max[1]
    unique(round_val(c(lo, (lo + hi) / 2, hi), p, crop))   # rounding can collapse levels
  })
  names(grids) <- pars

  full <- do.call(expand.grid, c(grids, list(KEEP.OUT.ATTRS = FALSE, stringsAsFactors = FALSE)))
  n <- nrow(full)

  df <- data.frame(source = "full_permutation",
                   cultivar_code = sprintf("PERM%05d", seq_len(n)),
                   cultivar_name = sprintf("full-permutation combination %d", seq_len(n)),
                   stringsAsFactors = FALSE)
  df <- cbind(df, full)
  # neutral values for columns this crop doesn't have a dimension for
  for (p in c("rue_pct", "harvest_dap")) if (!(p %in% names(df))) df[[p]] <- NA_real_
  df$fert_level <- "base"; df$fert_factor <- 1; df$fert_scale_pct <- 0
  df$sow_label <- ifelse(df$sow_offset == 0, "nominal", sprintf("nominal %+dd", round(df$sow_offset)))

  df <- cbind(data.frame(run_id = sprintf("%s_PERM%05d", substr(crop, 1, 2), seq_len(n)),
                         crop = crop, model = MODEL[[crop]], yield_col = YIELD_COL[[crop]],
                         stringsAsFactors = FALSE), df)

  out_f <- file.path(OUT_DIR, sprintf("%s_full_permutation.csv", crop))
  write.csv(df, out_f, row.names = FALSE)

  message(sprintf("%-12s params: %s", crop, paste(pars, collapse = ", ")))
  message(sprintf("             levels: %s", paste(sprintf("%s=%d", pars, lengths(grids)), collapse = ", ")))
  message(sprintf("             %d combinations -> %s", n, out_f))
  summary_rows[[crop]] <- data.frame(crop = crop, n_params = length(pars),
    combinations = n, stringsAsFactors = FALSE)
}
s <- do.call(rbind, summary_rows)
cat("\n=== full-permutation design (8 params x 3 values each) ===\n")
print(s, row.names = FALSE)
cat("\nGrand total (full-permutation rows only, all 5 crops):", sum(s$combinations), "\n")
