# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-05 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/48_second_round_refinement.R
# =============================================================================
# SECOND ROUND OF CALIBRATION (2026-08-25, simplified per explicit request
# after v3's per-grid CV-adaptive version proved too slow at scale - 500 to
# 1000+ spatial units per crop, most of them single grids):
#  v1: naive "fixed only if IDENTICAL across top 10" almost never fired for
#      continuous coefficients, defeating the point of refining.
#  v2: per-parameter SENSITIVITY score + greedy budget allocator, ranking by
#      each run's mean PER-GRID temporal agreement.
#  v3: spatially adaptive - pooled regions vs per-grid fallback by CV. Too
#      slow (500-1000+ units/crop) for the gain it gave.
#  v4: uniform REGION-LEVEL only, no per-grid fallback at all - back to ~167
#      units per crop (one per admin-1 region). Explicit 5-step method, per
#      2026-08-25 request:
#        1) outliers removed from BOTH obs and sim BEFORE any aggregation
#        2) simulated outcomes aggregated to region (admin-1)
#        3) observations aggregated to region (admin-1)
#        4) temporal validation (obs vs sim, region-pooled) per iteration
#        5) rank by agreement indices, take top 10, refine from those
#      Steps 1-4 are NOT rebuilt here - they already happen exactly this way
#      in the production pipeline: score_iteration() (hpc_common.R) calls
#      flag_outliers() on the SIMULATED side and load_obs() already dropped
#      OBSERVED outliers (both BEFORE any merge/pooling), then agg("region")
#      pools the outlier-clean grid-years within each region into region-
#      level d/RMSE/NSE/r/R2 PER ITERATION - written to
#      results/<Crop>/subnational/<run_id>.csv. This script reads THAT
#      already-correct data directly; step 5 (rank + refine) is what it adds.
#  v5 (THIS VERSION, 2026-09-30 request): TWO further changes -
#    (a) each region's round-2 combinations are written to their OWN file
#        (calibration_db/round2/<Crop>/<Region>.csv) instead of being merged
#        into one shared <Crop>_round2_calibration_db.csv - simulation and
#        scoring for a region should never be mixed with another region's,
#        and keeping the DESIGN files separate makes that explicit rather
#        than relying only on each row's target_grid_ids. The only thing
#        that ever gets merged across regions is the FINAL winning row per
#        region, done later by 55_merge_round2_best.R once every region has
#        actually been simulated and scored.
#    (b) round-2's new candidate values are explicitly checked against round
#        1's own tested combinations for that region and any exact duplicate
#        is dropped - see the "STEP 9" block inside process_region() for why
#        this is a real, not just theoretical, risk (round 2's own value
#        range comes from round 1's top window, so its own edges can
#        reconstruct a round-1 run exactly).
#
#   Rscript scripts/48_second_round_refinement.R <PKG_ROOT> [crops]
#           [--top=10] [--levels-per-param=5] [--max-params-to-refine=3] [--min-sensitivity=0.10]
#
#     PKG_ROOT   the deployed package root whose results/<Crop>/{summary_task,
#                subnational}/ this reads from - must be a copy that
#                actually has the completed results.
#     crops      comma-separated (default: every crop with results present)
#     --top=N              floor for the "good window" used to derive refined
#                          ranges (10) -- actual window is max(N, 10% of a
#                          region's own ranked runs)
#     --levels-per-param=N FIXED number of new values for EVERY parameter
#                          that clears MIN_SENSITIVITY (5) - a region's
#                          combination count (before round-1-duplicate
#                          removal) is N^(number of its own sensitive
#                          parameters), bounded by --max-params-to-refine.
#     --max-params-to-refine=N  safety cap on how many parameters can be
#                          simultaneously refined in ONE region (3) - if
#                          more than N clear MIN_SENSITIVITY there, only the
#                          N MOST sensitive are refined; the rest fall back
#                          to fixed.
#     --min-sensitivity=X  |Spearman r| a parameter must clear to be refined
#                          AT ALL (0.10) - below this, always fixed
#     --cap-to-round1=TRUE|FALSE  (2026-09-28 request) keep each crop's TOTAL
#                          round-2 combination count (summed across every
#                          region's own file) at or below THAT SAME CROP's
#                          round-1 iteration count (read from
#                          calibration_db/<Crop>_calibration_db.csv - default
#                          TRUE). Enforced by first shrinking
#                          --levels-per-param uniformly (re-running the
#                          region loop at N=4,3,2 until it fits, or the floor
#                          of 2 is reached), then, if still over budget,
#                          proportionally subsampling rows WITHIN each
#                          region's own table (never dropping a whole
#                          region).
#
# Output layout (2026-09-30):
#   calibration_db/round2/<Crop>/<Region>.csv   one file per region - the
#                                               ONLY thing simulated later,
#                                               never combined with another
#                                               region's file.
#   calibration_db/<Crop>_round2_region_summary.csv        (unchanged) one
#                                               row per region: best run,
#                                               scores, sensitivity counts,
#                                               round-1-duplicates dropped.
#   calibration_db/<Crop>_round2_parameter_sensitivity.csv (unchanged)
#                                               parameter-level rollup across
#                                               all regions.

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/48_second_round_refinement.R <PKG_ROOT> [crops] [--top=10] [--levels-per-param=5] [--max-params-to-refine=3] [--min-sensitivity=0.10]")
PKG_ROOT <- normalizePath(pos[1])
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
getopt_n <- function(k, default) {
  m <- grep(sprintf("^--%s=", k), args, value = TRUE)
  if (!length(m)) default else as.integer(sub(sprintf("^--%s=", k), "", m[1]))
}
getopt_num <- function(k, default) {
  m <- grep(sprintf("^--%s=", k), args, value = TRUE)
  if (!length(m)) default else as.numeric(sub(sprintf("^--%s=", k), "", m[1]))
}
getopt_bool <- function(k, default) {
  m <- grep(sprintf("^--%s=", k), args, value = TRUE)
  if (!length(m)) default else toupper(sub(sprintf("^--%s=", k), "", m[1])) %in% c("TRUE", "T", "1", "YES")
}
TOP_N                <- getopt_n("top", 10L)
N_LEVELS_PER_PARAM   <- getopt_n("levels-per-param", 5L)
MAX_PARAMS_TO_REFINE <- getopt_n("max-params-to-refine", 3L)
MIN_SENSITIVITY      <- getopt_num("min-sensitivity", 0.10)
CAP_TO_ROUND1        <- getopt_bool("cap-to-round1", TRUE)   # 2026-09-28 request
DUP_PAD              <- 3L   # extra oversampled candidate values per refined param, see STEP 9
MIN_RUNS_TO_RANK     <- 3L   # a region needs at least this many distinct eligible runs to rank/screen sensitivity at all

# Everything is resolved relative to the PASSED-IN PKG_ROOT, not to where
# this script itself happens to sit - it needs to work identically whether
# run from the local source tree against a locally-pulled results/ copy, or
# copied into a deployed package (scripts/48_second_round_refinement.R,
# flat alongside scripts/hpc_ranking.R) and run directly on the cluster.
source(file.path(PKG_ROOT, "scripts", "hpc_ranking.R"))
REVISED <- read.csv(file.path(PKG_ROOT, "config", "revised_coefficient_intervals.csv"), stringsAsFactors = FALSE)
adm <- read.csv(file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
region_grid_ids <- lapply(split(adm$GridID, adm$region), paste, collapse = ",")

CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)

# same rounding convention as 45_build_full_permutation.R - kept identical
# so round-2 rows aren't distinguishable in precision from round-1 ones, and
# so the round-1-duplicate signature match (STEP 9) compares like with like.
WHOLE_NUMBER_PARS <- c("P1", "G2", "G4", "P5")
WHOLE_NUMBER_EXCEPTIONS <- list(Rice = "G2", PearlMillet = "G4")
round_val <- function(x, param, crop) {
  is_exception <- crop %in% names(WHOLE_NUMBER_EXCEPTIONS) && param %in% WHOLE_NUMBER_EXCEPTIONS[[crop]]
  if (is_exception) return(round(x, 4))
  round(x, if (param %in% WHOLE_NUMBER_PARS) 0 else 1)
}

MODEL <- c(Maize = "MZCER048", Rice = "RICER048", Sorghum = "SGCER048",
          PearlMillet = "MLCER048", Cassava = "CSYCA048")
YIELD_COL <- c(Maize = "HWAM", Rice = "HWAM", Sorghum = "HWAM",
              PearlMillet = "HWAM", Cassava = "HWAHF")
known_mgmt <- c("fert_abs_kg", "density_pct", "rue_pct", "sow_offset", "harvest_dap")

OUT_DIR <- file.path(PKG_ROOT, "calibration_db")
dir.create(OUT_DIR, recursive = TRUE, showWarnings = FALSE)

GOOD_SCORE_D <- 0.6; GOOD_SCORE_R <- 0.6; GOOD_SCORE_WINDOW <- 2L

# a region name -> a filesystem-safe file stem. The ORIGINAL name is always
# kept as data (the "region" column inside the file), so this sanitising
# only affects the file NAME, never what's recorded.
region_file_stem <- function(region) gsub("[^A-Za-z0-9_-]+", "_", region)

# ---- rank + sensitivity-screen + refine ONE region ------------------------
# sub_region: this region's rows from the subnational table (already
# outlier-clean, already region-pooled PER ITERATION by score_iteration()'s
# agg("region") - steps 1-3 of the request are already done by the time this
# function ever sees the data). Returns NULL if fewer than MIN_RUNS_TO_RANK
# distinct eligible runs have data for this region.
process_region <- function(region, sub_region, dom, pars_known, crop,
                           n_levels_per_param = N_LEVELS_PER_PARAM,
                           max_params_to_refine = MAX_PARAMS_TO_REFINE) {
  if (nrow(sub_region) < MIN_RUNS_TO_RANK) return(NULL)

  metric_cols <- c(names(COMPOSITE_WEIGHTS), "pct_within_30")
  s0 <- merge(sub_region, dom[, setdiff(names(dom), intersect(metric_cols, names(dom)))], by = "run_id")
  s0$composite_score <- round(composite_score(s0[, names(COMPOSITE_WEIGHTS), drop = FALSE]), 4)
  s0 <- s0[order(s0$composite_score), ]

  # lightweight raw-vs-detrended agreement check - full tables aren't
  # printed per region at this scale; just records whether the raw-yield
  # ranking would pick the SAME top-1 run, in the diag log. The round-2
  # DESIGN itself still comes from the primary (detrended) ranking above.
  compare_cols <- paste0(names(COMPOSITE_WEIGHTS), "_compare")
  best_run_compare <- NA_character_
  if (all(compare_cols %in% names(sub_region))) {
    keepc <- Reduce(`&`, lapply(compare_cols, function(m) is.finite(sub_region[[m]])))
    src <- sub_region[keepc, ]
    if (nrow(src) >= MIN_RUNS_TO_RANK) {
      tmpc <- src[, compare_cols, drop = FALSE]; names(tmpc) <- names(COMPOSITE_WEIGHTS)
      src$composite_score_compare <- composite_score(tmpc)
      best_run_compare <- src$run_id[which.min(src$composite_score_compare)]
    }
  }

  pars <- pars_known[pars_known %in% names(s0)]
  pars <- pars[vapply(s0[pars], is.numeric, logical(1))]
  if (!length(pars)) return(NULL)

  # STEP 5a: sensitivity - |Spearman r| between each parameter's value and
  # this region's OWN composite score, across every eligible run for THIS
  # region (not just its top 10) - a parameter can matter even if it looks
  # uniform in a small top-N sample, and vice versa.
  sens <- vapply(pars, function(p) {
    v <- s0[[p]]; ok <- is.finite(v) & is.finite(s0$composite_score)
    if (sum(ok) < 3 || length(unique(v[ok])) < 2) return(0)
    suppressWarnings(abs(stats::cor(v[ok], s0$composite_score[ok], method = "spearman")))
  }, numeric(1))
  sens[is.na(sens)] <- 0

  # STEP 5b: FIXED levels per sensitive parameter (2026-08-25, replaces the
  # earlier greedy shared-budget allocator) - every parameter clearing
  # MIN_SENSITIVITY gets EXACTLY N_LEVELS_PER_PARAM new values, independent
  # of how many other parameters are also sensitive here. If more than
  # MAX_PARAMS_TO_REFINE clear the threshold, only the MOST sensitive
  # MAX_PARAMS_TO_REFINE are refined; the rest fall back to fixed.
  refine_pars <- pars[sens >= MIN_SENSITIVITY]
  if (length(refine_pars) > max_params_to_refine)
    refine_pars <- names(sort(sens[refine_pars], decreasing = TRUE))[seq_len(max_params_to_refine)]
  levels_n <- setNames(rep(1L, length(pars)), pars)
  levels_n[refine_pars] <- n_levels_per_param

  # STEP 5c: refined range from the TOP 10 (or top 10% if larger) - or just
  # the top 2 if this region is ALREADY performing well (d and r both > 0.6),
  # since that calls for tight polishing, not a wide re-search.
  already_good <- is.finite(s0$d[1]) && is.finite(s0$r[1]) && s0$d[1] > GOOD_SCORE_D && s0$r[1] > GOOD_SCORE_R
  n_window <- if (already_good) GOOD_SCORE_WINDOW else max(TOP_N, ceiling(0.10 * nrow(s0)))
  n_window <- min(n_window, nrow(s0))
  window <- s0[seq_len(n_window), ]
  best <- s0[1, ]

  # STEP 9 prep (2026-09-30 request: "make sure round 1 iterations are not
  # repeated in round 2"): every refined parameter's candidate values are
  # OVERSAMPLED by DUP_PAD extra points beyond the intended level count, so
  # that after filtering out exact round-1 duplicates below, enough
  # genuinely NEW combinations still remain. This matters because the
  # refined range's own edges (lo/hi) come directly from round 1's top
  # window - i.e. from values round 1 ALREADY tested - so the combination
  # that reconstructs round 1's own best run exactly is a realistic
  # collision, not just a theoretical one.
  grids <- list()
  range_rows <- list()
  n_widened <- 0L
  for (p in pars) {
    ov <- s0[[p]]; ov <- ov[is.finite(ov)]
    old_lo <- round_val(min(ov), p, crop); old_hi <- round_val(max(ov), p, crop)
    old_range <- if (isTRUE(all.equal(old_lo, old_hi))) sprintf("%s", old_lo) else sprintf("[%s..%s]", old_lo, old_hi)
    if (levels_n[[p]] <= 1L) {
      val <- round_val(best[[p]], p, crop)
      grids[[p]] <- val
      range_rows[[p]] <- data.frame(param = p, status = "fixed", sensitivity = round(sens[[p]], 3),
        old_round1_range = old_range, new_round2_range = sprintf("%s", val), n_levels = 1L, stringsAsFactors = FALSE)
    } else {
      v <- window[[p]]; v <- v[is.finite(v)]
      lo <- min(v); hi <- max(v)
      # 2026-10-05 fix: if the window's values for this parameter are all the
      # same (typical for an already-good region, whose window is just its
      # top 2 runs, or when the top runs share one of round 1's 3 levels),
      # [lo, hi] is a single point and there is nothing to refine - the grid
      # collapsed to ONE combination, which is exactly round 1's best run,
      # i.e. a duplicate, leaving ZERO new combinations (this crashed the
      # real run on its first region, "Akwa Ibom"). Widen to half a round-1
      # level spacing either side of the best value, clamped to the range
      # round 1 actually explored for this parameter.
      if (!(hi > lo)) {
        ov_all <- s0[[p]]; ov_all <- ov_all[is.finite(ov_all)]
        u <- sort(unique(ov_all))
        sp <- if (length(u) > 1) min(diff(u)) else abs(best[[p]]) * 0.1
        lo <- max(min(ov_all), best[[p]] - sp / 2); hi <- min(max(ov_all), best[[p]] + sp / 2)
        n_widened <- n_widened + 1L
      }
      cand_vals <- unique(round_val(seq(lo, hi, length.out = levels_n[[p]] + DUP_PAD), p, crop))
      grids[[p]] <- cand_vals
      new_range <- sprintf("[%s..%s]", round_val(lo, p, crop), round_val(hi, p, crop))
      range_rows[[p]] <- data.frame(param = p, status = "refined", sensitivity = round(sens[[p]], 3),
        old_round1_range = old_range, new_round2_range = new_range, n_levels = levels_n[[p]], stringsAsFactors = FALSE)
    }
  }
  full <- do.call(expand.grid, c(grids, list(KEEP.OUT.ATTRS = FALSE, stringsAsFactors = FALSE)))

  # STEP 9 (2026-09-30 request): drop any round-2 candidate that EXACTLY
  # matches a combination round 1 already tested. Round 1 tested the SAME
  # combination grid domain-wide, so s0[,pars] (every round-1 run eligible
  # for this region, already loaded above) IS round 1's own tested design.
  round1_vals <- as.data.frame(setNames(lapply(pars, function(p) round_val(s0[[p]], p, crop)), pars), stringsAsFactors = FALSE)
  ok1 <- stats::complete.cases(round1_vals)
  round1_sig <- unique(apply(round1_vals[ok1, , drop = FALSE], 1, paste, collapse = "|"))
  full_sig <- apply(as.data.frame(lapply(pars, function(p) full[[p]])), 1, paste, collapse = "|")
  n_dropped_dup <- sum(full_sig %in% round1_sig)
  full <- full[!(full_sig %in% round1_sig), , drop = FALSE]

  # trim the (oversampled, now duplicate-free) grid back down to the
  # INTENDED count, spread evenly across the surviving candidates rather
  # than just taking the first N - keeps the range's coverage intact.
  target_n <- n_levels_per_param ^ length(refine_pars)
  if (nrow(full) > target_n) {
    keep_idx <- unique(round(seq(1, nrow(full), length.out = target_n)))
    full <- full[keep_idx, , drop = FALSE]
  } else if (nrow(full) < target_n) {
    message(sprintf("  %s: only %d/%d non-duplicate combination(s) available after dropping %d round-1 duplicate(s)",
                    region, nrow(full), target_n, n_dropped_dup))
  }
  n <- nrow(full)
  # nothing genuinely new left to test for this region (every candidate was a
  # round-1 duplicate, even after widening collapsed ranges): skip it - it
  # simply keeps its round-1 winner, same as a region with too little data.
  if (n == 0L) {
    message(sprintf("  %s: no new (non-round-1) combinations possible - keeps its round-1 winner", region))
    return(NULL)
  }
  stopifnot(n <= n_levels_per_param ^ max_params_to_refine)

  list(combos = full, range_tbl = do.call(rbind, range_rows), diag = data.frame(
    region = region, n_runs_ranked = nrow(s0), best_run_id = s0$run_id[1], best_composite_score = s0$composite_score[1],
    best_d = round(s0$d[1], 3), best_r = round(s0$r[1], 3), already_good = already_good,
    best_run_id_compare = best_run_compare,
    agrees_with_raw_yield = if (is.na(best_run_compare)) NA else identical(s0$run_id[1], best_run_compare),
    n_sensitive = sum(levels_n > 1), n_fixed = sum(levels_n == 1),
    n_round1_duplicates_dropped = n_dropped_dup, n_ranges_widened = n_widened, combinations = n, stringsAsFactors = FALSE))
}

crop_summary <- list()
for (crop in CROPS) {
  d <- file.path(PKG_ROOT, "results", crop)
  dom <- read_all(file.path(d, "summary_task"), "^summary_task[0-9]+_core[0-9]+[.]csv$")
  if (is.null(dom)) { message(sprintf("%-12s no results yet - skipping", crop)); next }
  n0 <- nrow(dom)
  dom <- eligible_runs(dom, crop)   # domain-wide n_years + phenology gate (unchanged)
  if (!nrow(dom)) { message(sprintf("%-12s 0/%d runs eligible - skipping", crop, n0)); next }

  # STEPS 1-4 are ALREADY DONE by the time this file exists: score_iteration()
  # (hpc_common.R) drops sim outliers (flag_outliers) and obs outliers
  # (load_obs()) BEFORE merging, then pools the outlier-clean grid-years
  # WITHIN each region (agg("region")) into region-level d/RMSE/NSE/r/R2 -
  # this IS the per-iteration temporal validation against obs, at region
  # (admin-1) resolution. Reading it directly rather than recomputing it.
  sub <- read_all(file.path(d, "subnational"), "[.]csv$")
  if (is.null(sub)) { message(sprintf("%-12s no results/%s/subnational/ files yet - skipping", crop, crop)); next }
  names(sub)[names(sub) == "unit"] <- "region"
  sub <- sub[sub$run_id %in% dom$run_id, ]
  keep0 <- Reduce(`&`, lapply(names(COMPOSITE_WEIGHTS), function(m) is.finite(sub[[m]])))
  sub <- sub[keep0, ]
  if (!nrow(sub)) { message(sprintf("%-12s no region-run passes the eligibility/metric filters - skipping", crop)); next }

  known_gencoef <- unique(REVISED$param[REVISED$crop == crop])
  pars_known <- c(known_gencoef, known_mgmt)

  regions <- sort(unique(sub$region))

  # round-1's OWN iteration count for this crop - the cap round-2's TOTAL
  # (summed across every region's own file) must not exceed (2026-09-28
  # request). Read directly from that crop's round-1 calibration_db rather
  # than hardcoding, so this stays correct even if 45_build_full_
  # permutation.R's per-crop totals ever change.
  round1_f <- file.path(PKG_ROOT, "calibration_db", sprintf("%s_calibration_db.csv", crop))
  round1_n <- if (file.exists(round1_f)) length(readLines(round1_f)) - 1L else NA_integer_
  if (CAP_TO_ROUND1 && is.na(round1_n))
    message(sprintf("%-12s WARNING: round-1 calibration_db not found (%s) - cannot cap round-2 combinations to round-1's count", crop, round1_f))

  # builds a NAMED list (one data.frame per region, keyed by region name) for
  # THIS crop at a given levels-per-param - a function (not inline) so it
  # can be re-run at a smaller value if the total comes back over the
  # round-1 cap. Returns list(by_region=<named list>, diag_all=, sens_all=,
  # n_ok=, n_skip=) or NULL if no region had enough data.
  build_round2 <- function(n_levels_per_param) {
    by_region <- list(); diag_list <- vector("list", length(regions))
    sens_list <- vector("list", length(regions))
    n_ok <- 0L; n_skip <- 0L
    for (i in seq_along(regions)) {
      region <- regions[i]
      res <- process_region(region, sub[sub$region == region, ], dom, pars_known, crop,
                            n_levels_per_param, MAX_PARAMS_TO_REFINE)
      if (is.null(res)) { n_skip <- n_skip + 1L; next }
      n_ok <- n_ok + 1L
      n <- nrow(res$combos)
      rid_clean <- substr(gsub("[^A-Za-z0-9]", "", region), 1, 12)
      df <- data.frame(source = "round2_refinement",
                       cultivar_code = sprintf("R2%05d", seq_len(n)),
                       cultivar_name = sprintf("round-2 %s combination %d", region, seq_len(n)),
                       stringsAsFactors = FALSE)
      df <- cbind(df, res$combos)
      for (p in known_mgmt) if (!(p %in% names(df))) df[[p]] <- NA_real_
      df$fert_level <- "base"; df$fert_factor <- 1; df$fert_scale_pct <- 0
      df$sow_label <- ifelse(df$sow_offset == 0, "nominal", sprintf("nominal %+dd", round(df$sow_offset)))
      df$region <- region
      df$target_grid_ids <- region_grid_ids[[region]]
      df <- cbind(data.frame(run_id = sprintf("%s_R2_%s_%05d", substr(crop, 1, 2), rid_clean, seq_len(n)),
                             crop = crop, model = MODEL[[crop]], yield_col = YIELD_COL[[crop]],
                             stringsAsFactors = FALSE), df)
      by_region[[region]] <- df
      diag_list[[i]] <- res$diag
      rt <- res$range_tbl; rt$region <- region
      sens_list[[i]] <- rt
      if (i %% 25 == 0) message(sprintf("  %-12s ...%d/%d regions processed (%d ok, %d skipped so far)", crop, i, length(regions), n_ok, n_skip))
    }
    diag_list <- diag_list[!vapply(diag_list, is.null, logical(1))]
    sens_list <- sens_list[!vapply(sens_list, is.null, logical(1))]
    if (!length(by_region)) return(NULL)
    list(by_region = by_region, diag_all = do.call(rbind, diag_list),
        sens_all = do.call(rbind, sens_list), n_ok = n_ok, n_skip = n_skip)
  }

  n_levels_used <- N_LEVELS_PER_PARAM
  result <- build_round2(n_levels_used)
  total_n <- function(r) sum(vapply(r$by_region, nrow, integer(1)))

  if (!is.null(result) && CAP_TO_ROUND1 && !is.na(round1_n) && total_n(result) > round1_n) {
    message(sprintf("%-12s round-2 combinations (%d, summed across all regions' own files) exceed round-1's %d iterations - shrinking levels-per-param to fit",
                    crop, total_n(result), round1_n))
    while (n_levels_used > 2L && total_n(result) > round1_n) {
      n_levels_used <- n_levels_used - 1L
      result <- build_round2(n_levels_used)
    }
    if (!is.null(result) && total_n(result) > round1_n) {
      # floor reached (levels-per-param=2) and STILL over budget - rare.
      # Last resort: proportionally subsample rows WITHIN each region's OWN
      # table down to the cap (never dropping a whole region), seeded for
      # reproducibility.
      set.seed(42)
      tn <- total_n(result)
      result$by_region <- lapply(result$by_region, function(df) {
        target <- max(1L, round(nrow(df) * round1_n / tn))
        if (target >= nrow(df)) return(df)
        df[sort(sample(seq_len(nrow(df)), target)), , drop = FALSE]
      })
      message(sprintf("%-12s still over cap at levels-per-param=2 floor - proportionally subsampled to %d rows total", crop, total_n(result)))
    }
    if (!is.null(result))
      message(sprintf("%-12s final round-2 total: %d (round-1 was %d), levels-per-param=%d", crop, total_n(result), round1_n, n_levels_used))
  }

  if (is.null(result)) {
    message(sprintf("%-12s no region had enough qualifying data to refine - nothing generated", crop))
    next
  }
  diag_all <- result$diag_all; sens_all_crop <- result$sens_all
  n_ok <- result$n_ok; n_skip <- result$n_skip

  # ---- write EACH region's own file - the only output of this script that
  # a later step actually simulates. Never combined into one shared file
  # (2026-09-30 request: "do not merge the calibration database").
  region_dir <- file.path(OUT_DIR, "round2", crop)
  unlink(region_dir, recursive = TRUE)   # clean slate - a re-run must not leave a STALE file from a region that no longer qualifies
  dir.create(region_dir, recursive = TRUE, showWarnings = FALSE)
  for (region in names(result$by_region)) {
    f <- file.path(region_dir, sprintf("%s.csv", region_file_stem(region)))
    write.csv(result$by_region[[region]], f, row.names = FALSE)
  }
  message(sprintf("%-12s wrote %d region file(s) under %s", crop, length(result$by_region), region_dir))

  diag_f <- file.path(OUT_DIR, sprintf("%s_round2_region_summary.csv", crop))
  write.csv(diag_all, diag_f, row.names = FALSE)

  # ---- PARAMETER-LEVEL sensitivity summary, across ALL regions (2026-08-25
  # request, prompted by round-2 combination totals coming back much higher
  # than expected) - answers "which specific parameters are driving the
  # inflation" rather than just the per-region sensitive/fixed COUNT already
  # in diag_all. For each parameter: how many regions flagged it sensitive
  # (>= MIN_SENSITIVITY) and refined it, vs how many held it fixed, plus its
  # mean |Spearman r| across every region it was evaluated in (whether
  # refined there or not) - a parameter sensitive almost everywhere is a
  # structural driver worth keeping; one sensitive in only a few regions is
  # more likely noise and a candidate for a stricter MIN_SENSITIVITY.
  param_summary <- do.call(rbind, lapply(split(sens_all_crop, sens_all_crop$param), function(z) data.frame(
    param = z$param[1], n_regions_evaluated = nrow(z),
    n_regions_refined = sum(z$status == "refined"),
    pct_regions_refined = round(100 * mean(z$status == "refined"), 1),
    mean_sensitivity = round(mean(z$sensitivity, na.rm = TRUE), 3),
    mean_n_levels_when_refined = round(mean(z$n_levels[z$status == "refined"]), 1),
    stringsAsFactors = FALSE)))
  param_summary <- param_summary[order(-param_summary$pct_regions_refined), ]
  param_f <- file.path(OUT_DIR, sprintf("%s_round2_parameter_sensitivity.csv", crop))
  write.csv(param_summary, param_f, row.names = FALSE)
  cat(sprintf("\n--- %s: parameter sensitivity across all %d regions ---\n", crop, length(regions)))
  print(param_summary, row.names = FALSE)
  cat("  ->", param_f, "\n")

  n_total <- total_n(result)
  n_dup_total <- sum(diag_all$n_round1_duplicates_dropped, na.rm = TRUE)
  cat(sprintf("\n=== %s: %d/%d regions refined (%d skipped - insufficient data), %d total round-2 combinations across %d region file(s) ===\n",
              crop, n_ok, length(regions), n_skip, n_total, length(result$by_region)))
  cat(sprintf("  %d round-1 duplicate combination(s) detected and replaced across all regions\n", n_dup_total))
  cat(sprintf("  median best composite_score: %.4f | median best d: %.3f | median best r: %.3f\n",
              stats::median(diag_all$best_composite_score, na.rm = TRUE),
              stats::median(diag_all$best_d, na.rm = TRUE), stats::median(diag_all$best_r, na.rm = TRUE)))
  cat("  ->", region_dir, "(one calibration_db file per region)\n  ->", diag_f, "(per-region top-1 detail: run, scores, sensitivity counts)\n")

  crop_summary[[crop]] <- data.frame(crop = crop, n_regions = length(regions), n_refined = n_ok, n_skipped = n_skip,
    combinations = n_total, round1_duplicates_dropped = n_dup_total, stringsAsFactors = FALSE)
}

if (length(crop_summary)) {
  s <- do.call(rbind, crop_summary)
  cat(sprintf("\n=== second-round refinement design (region-level, fixed %d levels/sensitive param, max %d simultaneous) ===\n",
              N_LEVELS_PER_PARAM, MAX_PARAMS_TO_REFINE))
  print(s, row.names = FALSE)
  cat("\nGrand total (round-2 combinations, all crops, all regions):", sum(s$combinations), "\n")
} else {
  cat("\nNo crop had eligible results to refine from -- nothing generated.\n")
}
