# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-08-25 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/hpc_collect.R
# =============================================================================
# Merge the per-worker result files into one ranked table per crop, and report
# the best SINGLE parameter set for the whole domain. Safe to run at any
# point, not just at the end - each worker appends its own file as iterations
# finish, so this reflects whatever has completed so far.
#
# NOTE: this picks one domain-wide winner per crop, useful as a simple report
# and for hpc_export_yields_xlsx.R-style spot checks. The actual RASTERS come
# from hpc_rasterize_best.R, which picks the best run PER GRID (a single
# global parameter set does not fit every grid equally well) - see the
# eligibility/scoring logic shared between both in hpc_ranking.R.
#
#   Rscript scripts/hpc_collect.R [crops] [objective]
#     objective: composite (default, see below) | d | r | NSE | RMSE | MAE | R2 | nRMSE
#
# "composite" is a WEIGHTED multi-criteria score - see hpc_ranking.R for the
# weights and the eligibility gate (min observed years + biophysically
# plausible phenology) applied before ranking.
#
# 2026-08-14: TWO rankings, not one, whenever a run was scored with
# COMPARE_OBS_FILE set (score_iteration()'s "<metric>_compare" columns - see
# hpc_common.R). Both rankings share the SAME eligibility gate (years +
# phenology are properties of the SIMULATED run, independent of which
# observed-yield file it's compared against) but rank by DIFFERENT metrics -
# primary (e.g. against detrended yields) and "_compare" (e.g. against raw
# yields) - so the two can legitimately pick DIFFERENT winning run_ids.
# Writes <Crop>_ranked.csv (primary, as before) AND <Crop>_ranked_compare.csv
# (only if the _compare columns are present in the data).

args <- commandArgs(trailingOnly = TRUE)
ONLY <- if (length(args) >= 1 && nzchar(args[1])) strsplit(args[1], ",")[[1]] else NULL
OBJ  <- if (length(args) >= 2) args[2] else "composite"

PKG <- normalizePath(file.path(dirname(sub("^--file=", "",
        grep("^--file=", commandArgs(FALSE), value = TRUE)[1])), ".."))
source(file.path(PKG, "scripts", "hpc_ranking.R"))
# RESULTS_DIR override (2026-08-24): lets this collect/rank a second
# calibration round's output (e.g. "results2") without touching round 1's -
# same env var hpc_common.R/hpc_run_iterations.R already respect.
RESULTS_DIR <- Sys.getenv("RESULTS_DIR", "results")
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)

# Region CENTROIDS (mean lon/lat of every grid mapped to that region), for
# picking the best run PER SUBNATIONAL REGION below - read directly from the
# shared admin lookup rather than sourcing the full crop-specific
# hpc_common.R (region/country boundaries do not depend on crop).
adm_lookup_f <- file.path(PKG, "inputs", "lookup", "grid_admin_lookup.csv")
region_centroids <- if (file.exists(adm_lookup_f)) {
  adm0 <- utils::read.csv(adm_lookup_f, stringsAsFactors = FALSE)
  do.call(rbind, lapply(split(adm0, adm0$region), function(z)
    data.frame(region = z$region[1], lon = mean(z$lon, na.rm = TRUE),
               lat = mean(z$lat, na.rm = TRUE), stringsAsFactors = FALSE)))
} else NULL

# self-documenting message labels - show the ACTUAL file names being
# compared against rather than generic "primary"/"comparison" wording, so
# console output never needs cross-checking against config.env to know
# which validation a given line refers to.
OBS_LABEL <- sprintf("vs %s", Sys.getenv("OBS_FILE", "observations_dedup.csv"))
COMPARE_LABEL <- sprintf("vs %s", Sys.getenv("COMPARE_OBS_FILE", "COMPARE_OBS_FILE"))

# Rank an (already eligibility-filtered) data.frame by objective `obj`, using
# metrics from columns named "<metric><suffix>" - suffix="" for the primary
# validation, "_compare" for the alternate observed-yield one. Isolates the
# suffix indirection in one place so the primary path behaves EXACTLY as
# before (suffix="") while the compare path (suffix="_compare") reuses the
# identical composite_score()/HIGHER_BETTER logic from hpc_ranking.R.
rank_by <- function(s, obj, suffix = "") {
  mcol <- function(m) paste0(m, suffix)
  if (identical(obj, "composite")) {
    keep <- Reduce(`&`, lapply(names(COMPOSITE_WEIGHTS), function(m) is.finite(s[[mcol(m)]])))
    n_dropped <- sum(!keep)
    s <- s[keep, ]
    score_col <- paste0("composite_score", suffix)
    if (nrow(s)) {
      tmp <- s[, mcol(names(COMPOSITE_WEIGHTS)), drop = FALSE]
      names(tmp) <- names(COMPOSITE_WEIGHTS)   # composite_score() expects base metric names
      s[[score_col]] <- round(composite_score(tmp), 4)
      s <- s[order(s[[score_col]]), ]
    }
    list(s = s, n_dropped = n_dropped, score_col = score_col)
  } else {
    ocol <- mcol(obj)
    s <- s[is.finite(s[[ocol]]), ]
    s <- s[order(if (isTRUE(HIGHER_BETTER[[obj]])) -s[[ocol]] else s[[ocol]]), ]
    list(s = s, n_dropped = 0L, score_col = ocol)
  }
}

best_all <- list()
best_all_compare <- list()
for (crop in CROPS) {
  d <- file.path(PKG, RESULTS_DIR, crop)
  # ranking tables now live in their own summary_task/ subfolder (2026-08-19)
  # instead of loose in d - see hpc_run_iterations.R's summary_task_dir
  s0 <- read_all(file.path(d, "summary_task"), "^summary_task[0-9]+_core[0-9]+[.]csv$")
  if (is.null(s0)) { message("no results yet for ", crop); next }

  n0 <- nrow(s0)
  s0 <- eligible_runs(s0, crop)   # years + phenology gate - independent of which obs file, shared by both rankings
  note <- if (crop %in% names(A2M_RANGE))
    sprintf(", emergence-to-anthesis in [%d,%d] d, anthesis-to-maturity in [%d,%d] d",
            E2A_RANGE[[crop]][1], E2A_RANGE[[crop]][2], A2M_RANGE[[crop]][1], A2M_RANGE[[crop]][2])
  else if (identical(crop, "Cassava"))
    sprintf(", emergence in [%d,%d] d", CASSAVA_EDAP_RANGE[1], CASSAVA_EDAP_RANGE[2])
  else ""
  message(sprintf("  %s: %d/%d runs eligible (>%d observed years%s)",
                  crop, nrow(s0), n0, MIN_OBS_YEARS, note))
  if (!nrow(s0)) { message("  no eligible runs for ", crop, " - nothing to rank"); next }

  # ---- primary ranking (e.g. against detrended yields) - unchanged behaviour
  r1 <- rank_by(s0, OBJ, "")
  s <- r1$s
  if (r1$n_dropped > 0) message(sprintf("  %s: dropped %d/%d runs with a non-finite d/RMSE/NSE/r/nRMSE/MAE/R2",
                                        crop, r1$n_dropped, r1$n_dropped + nrow(s)))
  utils::write.csv(s, file.path(PKG, RESULTS_DIR, sprintf("%s_ranked.csv", crop)), row.names = FALSE)
  # grid/subnational/national validation tables are now ONE FILE PER
  # ITERATION (results/<Crop>/{grid,subnational,national}/<run_id>.csv, see
  # hpc_run_iterations.R) rather than appended per-worker files - merge them
  # all into one combined table per crop, same as before.
  for (lv in c("grid", "subnational", "national")) {
    x <- read_all(file.path(d, lv), "[.]csv$")
    if (!is.null(x)) utils::write.csv(x, file.path(PKG, RESULTS_DIR,
      sprintf("%s_metrics_%s.csv", crop, lv)), row.names = FALSE)
  }
  b <- s[1, ]
  best_all[[crop]] <- b
  if (identical(OBJ, "composite")) {
    message(sprintf("%-12s (%s) %6d runs scored | best composite_score=%.4f (d=%.3f RMSE=%.0f NSE=%.2f r=%.3f nRMSE=%.0f%% MAE=%.0f R2=%.3f) | %s",
                    crop, OBS_LABEL, nrow(s), b$composite_score, b$d, b$RMSE, b$NSE, b$r, b$nRMSE, b$MAE, b$R2, b$cultivar_code))
  } else {
    message(sprintf("%-12s (%s) %6d runs scored | best %s=%.3f | RMSE=%.0f nRMSE=%.0f%% PBIAS=%+.0f%% | %s",
                    crop, OBS_LABEL, nrow(s), OBJ, b[[OBJ]], b$RMSE, b$nRMSE, b$PBIAS, b$cultivar_code))
  }

  # ---- second ranking, against the "_compare" observed-yield file (e.g. raw
  # yields alongside a detrended primary) - only if those columns exist, i.e.
  # COMPARE_OBS_FILE was actually set when these iterations ran.
  compare_cols <- paste0(names(COMPOSITE_WEIGHTS), "_compare")
  if (all(compare_cols %in% names(s0))) {
    r2 <- rank_by(s0, OBJ, "_compare")
    sc <- r2$s
    if (nrow(sc)) {
      utils::write.csv(sc, file.path(PKG, RESULTS_DIR, sprintf("%s_ranked_compare.csv", crop)), row.names = FALSE)
      bc <- sc[1, ]
      best_all_compare[[crop]] <- bc
      same_winner <- identical(bc$run_id, b$run_id)
      if (identical(OBJ, "composite")) {
        message(sprintf("%-12s (%s) %6d runs scored | best composite_score_compare=%.4f (d=%.3f RMSE=%.0f NSE=%.2f r=%.3f nRMSE=%.0f%% MAE=%.0f R2=%.3f) | %s%s",
                        crop, COMPARE_LABEL, nrow(sc), bc$composite_score_compare, bc$d_compare, bc$RMSE_compare, bc$NSE_compare,
                        bc$r_compare, bc$nRMSE_compare, bc$MAE_compare, bc$R2_compare, bc$cultivar_code,
                        if (same_winner) "  [SAME winner as primary]" else "  [DIFFERENT winner from primary]"))
      } else {
        message(sprintf("%-12s (%s) %6d runs scored | best %s_compare=%.3f | %s%s",
                        crop, COMPARE_LABEL, nrow(sc), OBJ, bc[[paste0(OBJ, "_compare")]], bc$cultivar_code,
                        if (same_winner) "  [SAME winner as primary]" else "  [DIFFERENT winner from primary]"))
      }
    }
  }

  # ---- best combination PER SUBNATIONAL REGION (2026-08-14 request) --------
  # Same eligibility gate as the domain-wide ranking above (s0's run_ids),
  # but scored per-region on POOLED (every grid + every matched year in that
  # region) metrics from <Crop>_metrics_subnational.csv, same mechanism
  # hpc_rasterize_best.R uses per-grid - see pick_unit_winners() in
  # hpc_ranking.R. Done twice (primary + "_compare") whenever comparison
  # columns are present, same as the domain-wide ranking above.
  smet_f <- file.path(PKG, RESULTS_DIR, sprintf("%s_metrics_subnational.csv", crop))
  if (file.exists(smet_f) && !is.null(region_centroids)) {
    smet <- utils::read.csv(smet_f, stringsAsFactors = FALSE)
    names(smet)[names(smet) == "unit"] <- "region"
    rw <- pick_unit_winners(smet, "region", s0$run_id, region_centroids, "")
    if (!is.null(rw)) {
      utils::write.csv(rw, file.path(PKG, RESULTS_DIR, sprintf("%s_best_per_region.csv", crop)), row.names = FALSE)
      message(sprintf("  %-12s (%s) %d region(s) -> %d distinct run_id(s) won at least one region",
                      crop, OBS_LABEL, nrow(rw), length(unique(rw$run_id))))
    }
    if (all(compare_cols %in% names(smet))) {
      rwc <- pick_unit_winners(smet, "region", s0$run_id, region_centroids, "_compare")
      if (!is.null(rwc)) {
        utils::write.csv(rwc, file.path(PKG, RESULTS_DIR, sprintf("%s_best_per_region_compare.csv", crop)), row.names = FALSE)
        agree_n <- sum(rw$region %in% rwc$region & rw$run_id == rwc$run_id[match(rw$region, rwc$region)])
        message(sprintf("  %-12s (%s) %d region(s) -> %d distinct run_id(s); %d/%d regions agree with primary selection",
                        crop, COMPARE_LABEL, nrow(rwc), length(unique(rwc$run_id)), agree_n, nrow(rw)))
      }
    }
  }
}
if (length(best_all)) {
  bb <- do.call(rbind, lapply(best_all, function(x) x[, intersect(names(x),
    c("run_id","crop","source","cultivar_code","fert_level","fert_factor","sow_offset",
      "sim_mean","obs_mean","R2","r","d","RMSE","MAE","nRMSE","NSE","PBIAS","MDAP","composite_score"))]))
  utils::write.csv(bb, file.path(PKG, RESULTS_DIR, "_best_per_crop.csv"), row.names = FALSE)
  cat("\n=== best DOMAIN-WIDE parameter set per crop (objective:", OBJ, ") ===\n")
  cat("(rasters use the per-grid winners from hpc_rasterize_best.R instead, not this table)\n")
  print(bb, row.names = FALSE)
  cat("\n->", file.path(PKG, RESULTS_DIR, "_best_per_crop.csv"), "\n")
}
if (length(best_all_compare)) {
  bc_all <- do.call(rbind, lapply(best_all_compare, function(x) x[, intersect(names(x),
    c("run_id","crop","source","cultivar_code","fert_level","fert_factor","sow_offset",
      "sim_mean","obs_mean_compare","R2_compare","r_compare","d_compare","RMSE_compare",
      "MAE_compare","nRMSE_compare","NSE_compare","PBIAS_compare","MDAP","composite_score_compare"))]))
  utils::write.csv(bc_all, file.path(PKG, RESULTS_DIR, "_best_per_crop_compare.csv"), row.names = FALSE)
  cat("\n=== best DOMAIN-WIDE parameter set per crop, ranked against the COMPARISON",
      "observed-yield file instead (objective:", OBJ, ") ===\n")
  cat("(", Sys.getenv("COMPARE_OBS_FILE", "COMPARE_OBS_FILE"), "- may pick a DIFFERENT run_id than the primary table above)\n")
  print(bc_all, row.names = FALSE)
  cat("\n->", file.path(PKG, RESULTS_DIR, "_best_per_crop_compare.csv"), "\n")
  # quick cross-check: which crops agree on the winner between the two validations
  agree <- vapply(names(best_all), function(cr)
    !is.null(best_all_compare[[cr]]) && identical(best_all[[cr]]$run_id, best_all_compare[[cr]]$run_id),
    logical(1))
  if (length(agree)) {
    cat("\nwinner agreement (primary vs comparison validation):\n")
    for (cr in names(agree)) cat(sprintf("  %-12s %s\n", cr, if (agree[[cr]]) "SAME run_id" else "DIFFERENT run_id"))
  }
}
