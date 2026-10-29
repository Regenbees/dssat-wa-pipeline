# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-08-26 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/hpc_ranking.R
# =============================================================================
# Shared ranking/eligibility logic - used by BOTH hpc_collect.R (picks one
# best run for the WHOLE domain) and hpc_rasterize_best.R (picks the best run
# PER GRID, since a single global parameter set does not fit every grid
# equally well - different iterations can win at different grids). Kept in
# one small, dependency-free file (no CROP/PKG-specific setup, unlike
# hpc_common.R) so both scripts source it directly and never drift apart.

# Combines a list of data.frames by the UNION of their columns (missing ones
# filled with NA), not a raw rbind() - which throws "numbers of columns of
# arguments do not match" the moment any file's schema differs from the
# rest (2026-08-25 fix: hit in practice when some iterations were scored
# with COMPARE_OBS_FILE set, adding "_compare" columns, and others weren't -
# a completely legitimate, expected difference across a long calibration
# campaign, not something that should crash a downstream report).
rbind_union <- function(dfs) {
  dfs <- dfs[!vapply(dfs, is.null, logical(1))]
  if (!length(dfs)) return(NULL)
  all_cols <- unique(unlist(lapply(dfs, names)))
  do.call(rbind, lapply(dfs, function(z) {
    missing <- setdiff(all_cols, names(z))
    for (m in missing) z[[m]] <- NA
    z[all_cols]
  }))
}

# 2026-08-25: read + combine via data.table when available (fread() is
# typically 5-20x faster than read.csv for parsing, and rbindlist(fill=TRUE)
# is far faster than iterative rbind() for combining thousands of small
# per-iteration files - a real bottleneck once a crop has thousands of
# completed runs, each with its own results/<Crop>/grid/<run_id>.csv).
# Falls back to the plain base-R path (read.csv + rbind_union above) if
# data.table isn't installed wherever this runs, so nothing breaks on an
# environment that doesn't have it - just slower there.
read_all <- function(dir, pat) {
  f <- list.files(dir, pattern = pat, full.names = TRUE)
  if (!length(f)) return(NULL)
  if (requireNamespace("data.table", quietly = TRUE)) {
    dfs <- lapply(f, function(p) tryCatch(
      data.table::fread(p, data.table = FALSE, showProgress = FALSE), error = function(e) NULL))
    dfs <- dfs[!vapply(dfs, is.null, logical(1))]
    if (!length(dfs)) return(NULL)
    return(as.data.frame(data.table::rbindlist(dfs, fill = TRUE)))
  }
  rbind_union(lapply(f, function(p)
    tryCatch(utils::read.csv(p, stringsAsFactors = FALSE), error = function(e) NULL)))
}

HIGHER_BETTER <- c(d = TRUE, R2 = TRUE, NSE = TRUE, r = TRUE, RMSE = FALSE, nRMSE = FALSE, MAE = FALSE)
# 2026-08-26 request: drop NSE from the composite (RMSE/R2 already weren't
# used to break ties beyond what d/r cover), add nRMSE back in as a
# normalized-error counterpart to MAE - d and r (fit shape/correlation)
# weighted higher than the two error-magnitude metrics.
COMPOSITE_WEIGHTS <- c(d = 0.3, r = 0.3, MAE = 0.2, nRMSE = 0.2)
stopifnot(abs(sum(COMPOSITE_WEIGHTS) - 1) < 1e-9)

# Weighted composite score across all 7 metrics: each metric is first
# converted to a NORMALISED RANK in [0,1] (0 = best performer on that metric
# AMONG THE CANDIDATES PASSED IN, 1 = worst), then combined with its weight.
# Ranking first, rather than combining raw values directly, means metrics on
# wildly different scales (d in [0,1] vs RMSE in the hundreds) can be
# weighted meaningfully. Lower = better. The caller controls what "among the
# candidates" means: pass every eligible run for one crop (domain-wide best)
# or just the eligible runs that cover one grid (per-grid best) - same
# function, different candidate pools. Assumes the caller already dropped
# rows with a non-finite value in any of the 7 metrics.
composite_score <- function(s) {
  n <- nrow(s)
  if (n <= 1) return(rep(0, n))
  M <- vapply(names(COMPOSITE_WEIGHTS), function(m) {
    v <- s[[m]]
    rk <- rank(if (HIGHER_BETTER[[m]]) -v else v, ties.method = "average")
    (rk - 1) / (n - 1)                       # 0 = best, 1 = worst
  }, numeric(n))
  as.numeric(M %*% COMPOSITE_WEIGHTS[colnames(M)])
}

# ---- eligibility gate - a run cannot win (domain-wide OR at any grid) no
# matter how good its accuracy metrics are unless it also clears these
# biophysical/data checks:
MIN_OBS_YEARS <- 15   # must be scored against MORE than this many distinct
                      # observed years (n_years) - a run that only ever got
                      # compared against a handful of years can look
                      # deceptively good/bad by chance

# Anthesis-to-maturity (grain-filling) duration = MDAP - ADAP, and
# emergence-to-anthesis (vegetative + panicle/tassel initiation period) =
# ADAP - EDAP (all already days-after-planting means tracked per run,
# hpc_common.R::score_iteration()). A run whose simulated phenology falls
# outside what is agronomically possible for that crop is calibrated to an
# implausible biology even if its yield accuracy metrics happen to look
# fine, so it is excluded before ranking. Cassava has NO anthesis stage
# (root crop, harvested by age, not a reproductive maturity event - ADAP is
# NA for it already, see R/phenology.R) so these two checks do not apply
# there; CASSAVA_EDAP_RANGE below is used instead.
# Ranges (days), from literature:
#  - Maize A2M: grain-filling ~30-35 d by local/tropical field experience,
#    but physiological maturity commonly ~50-60 d after pollination in
#    temperate trials, with kernel desiccation extending to ~70 DAP -
#    PMC8546300 (tropical water-deficit study) and Purdue Agronomy "Grain
#    Fill Stages in Corn". Range: 25-70 d.
#  - Maize E2A: silking timing tracks hybrid maturity group and accumulated
#    thermal time after emergence - Radcliffe's IPM World Textbook "Maize
#    Growth & Development"; early tropical hybrids at the low end, full-
#    season hybrids at the high end. Range: 35-95 d.
#  - Rice A2M: starch accumulation peaks/physiological maturity ~20-25 d
#    after flowering, full grain fill within ~3 weeks to 50 d after heading -
#    ICL "Heading, Flowering, and Grain Filling in Paddy Rice"; LSU AgCenter
#    rice growth-stage guides. Range: 15-45 d.
#  - Rice E2A: vegetative phase alone is 4-8 weeks (28-56 d) depending on
#    variety (IR64: 45 d vegetative for a 110 d variety; IR8: 65 d vegetative
#    for a 130 d variety), flowering reported at 70-100 d after PLANTING.
#    Range (from emergence): 45-100 d.
#  - Sorghum A2M: flowering to physiological maturity (black-layer formation)
#    consistently ~40-45 d across sources - Sorghum Checkoff / UAEX MP297
#    "Growth and Development". Range: 25-55 d.
#  - Sorghum E2A: growing-point differentiation (earlier than flowering)
#    occurs 30-40 d after emergence - Sorghum Checkoff "The Sorghum Plant:
#    Emergence to Boot"; flowering follows GPD by a further interval. Range:
#    40-90 d.
#  - Pearl millet A2M: dark-layer physiological maturity ~20-25 d after
#    flowering for most cultivars - AICPMIP Pearl Millet Biology manual.
#    Range: 15-35 d.
#  - Pearl millet E2A: flowering begins 40-50 d after emergence typically,
#    but West African landraces span early(45-70d)/semi-late(70-100d)/
#    late(100-150d) maturity classes measured from sowing - AICPMIP Pearl
#    Millet Biology manual; CAES/Purdue pearl millet guides. Range: 35-150 d.
A2M_RANGE <- list(Maize = c(25, 70), Rice = c(15, 45), Sorghum = c(25, 55), PearlMillet = c(15, 35))
E2A_RANGE <- list(Maize = c(35, 95), Rice = c(45, 100), Sorghum = c(40, 90), PearlMillet = c(35, 150))

# Cassava has neither anthesis nor a reliable physiological-maturity signal
# (root crop, harvested by imposed calendar age via HDATE - R/filex.R - not a
# simulated maturity event), so A2M_RANGE/E2A_RANGE do not apply. The one
# phenological stage DSSAT still simulates - and genetic-coefficient
# calibration can still push to an implausible value - is EMERGENCE ITSELF:
# planting-to-sprouting duration (EDAP). Literature: stem cuttings sprout
# 5-15 days after planting (PMC "Cut, Root, and Grow: Simplifying Cassava
# Propagation to Scale"), commonly cited as 7-10 d, with reports of up to 2-3
# weeks under cooler conditions (PlantVillage cassava guide) and sprouting
# further delayed below 16C. Range widened for that documented temperature
# sensitivity: 5-25 d.
CASSAVA_EDAP_RANGE <- c(5, 25)

# Filter a summary-shaped data.frame (run_id, crop, n_years, EDAP, ADAP, MDAP,
# ...) down to the rows eligible to be ranked/win, per the gate above. Returns
# the filtered data.frame; prints nothing (caller reports counts, since the
# right message differs between "ranking the whole crop" and "picking one
# grid's winner").
eligible_runs <- function(s, crop) {
  s <- s[is.finite(s$n_years) & s$n_years > MIN_OBS_YEARS, ]
  if (crop %in% names(A2M_RANGE)) {
    a2m_rng <- A2M_RANGE[[crop]]; e2a_rng <- E2A_RANGE[[crop]]
    a2m <- s$MDAP - s$ADAP; e2a <- s$ADAP - s$EDAP
    s[is.finite(a2m) & a2m >= a2m_rng[1] & a2m <= a2m_rng[2] &
      is.finite(e2a) & e2a >= e2a_rng[1] & e2a <= e2a_rng[2], ]
  } else if (identical(crop, "Cassava")) {
    rng <- CASSAVA_EDAP_RANGE
    s[is.finite(s$EDAP) & s$EDAP >= rng[1] & s$EDAP <= rng[2], ]
  } else {
    s
  }
}

# 2026-08-14: pick the best run PER SPATIAL UNIT (grid, or subnational
# region - anything identified by `id_col` with a lon/lat), among ELIGIBLE
# run_ids, using metrics from columns named "<metric><suffix>" (suffix=""
# for the primary/detrended validation, "_compare" for the alternate
# observed-yield one - see hpc_common.R's score_iteration()). A unit with NO
# eligible-run coverage at all (never scored, e.g. no observations fell in
# it) falls back to its NEAREST unit's winner (by lon/lat distance among
# units that DO have one) - same nearest-neighbour idiom already used for
# grid -> admin-region assignment in 40_build_validation_lookups.R. Used by
# hpc_rasterize_best.R (id_col="GridID", per-grid mosaicking for rasters) and
# hpc_collect.R (id_col="region", per-subnational-region reporting).
# `umet` must have one row per (run_id, <id_col>) with the metric columns and
# an `n` (or n_obs) count; `all_units_ll` must have <id_col>, lon, lat for
# EVERY unit in the domain (not just the ones with observations), so units
# with no direct coverage still get filled in rather than silently dropped.
pick_unit_winners <- function(umet, id_col, elig_ids, all_units_ll, suffix = "") {
  mcol <- function(m) paste0(m, suffix)
  umet <- umet[umet$run_id %in% elig_ids, ]
  keep <- Reduce(`&`, lapply(names(COMPOSITE_WEIGHTS), function(m) is.finite(umet[[mcol(m)]])))
  umet <- umet[keep, ]
  if (!nrow(umet)) return(NULL)

  tmp_cols <- mcol(names(COMPOSITE_WEIGHTS))
  winners <- do.call(rbind, lapply(split(umet, umet[[id_col]]), function(z) {
    tmp <- z[, tmp_cols, drop = FALSE]; names(tmp) <- names(COMPOSITE_WEIGHTS)
    z$.score <- composite_score(tmp)
    z[which.min(z$.score), ]
  }))
  winners$.score <- NULL
  winners$best_run_filled <- FALSE

  have <- winners[[id_col]]
  miss <- setdiff(all_units_ll[[id_col]], have)
  if (length(miss)) {
    hi <- match(have, all_units_ll[[id_col]])
    mi <- match(miss, all_units_ll[[id_col]])
    filled <- do.call(rbind, lapply(seq_along(miss), function(k) {
      d <- (all_units_ll$lon[hi] - all_units_ll$lon[mi[k]])^2 +
           (all_units_ll$lat[hi] - all_units_ll$lat[mi[k]])^2
      nearest <- winners[which.min(d), ]
      nearest[[id_col]] <- miss[k]
      nearest$best_run_filled <- TRUE
      nearest
    }))
    winners <- rbind(winners, filled)
    message(sprintf("    %d/%d %s unit(s) had no direct observation coverage - filled from nearest scored unit",
                    length(miss), nrow(all_units_ll), id_col))
  }
  winners
}
