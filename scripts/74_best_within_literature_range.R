# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/74_best_within_literature_range.R
# =============================================================================
# BEST COEFFICIENT COMBINATION WITHIN THE LITERATURE RANGE (2026-10-06).
# Run on the CLUSTER. Of the round-1 runs whose genetic coefficients ALL lie
# inside the published West African range (73_literature_coefficient_screen.R
# flags them), which scores best against the observations, per province and for
# the whole domain? Compared with the unconstrained winner, this shows what
# accuracy is given up by insisting on literature-plausible coefficients.
#
# Two constraint levels (both from the 73 screen files):
#   envelope  every coefficient inside min..max of the published cultivars
#   core      every coefficient inside the typical band (p10..p90, or mean +/- 1 SD)
# Ranking is identical to 51_regional_validation_report.R: the domain-wide
# eligibility gate (n_years > 15, phenology window), then per province the
# composite score over d / r / MAE / nRMSE (rank-based, so it is only comparable
# WITHIN one candidate pool - the comparison with the unconstrained winner is
# therefore given as the raw metrics and their differences).
#
#   Rscript scripts/74_best_within_literature_range.R <PKG_ROOT> [crops]
#           [--screen-dir=<PKG_ROOT>/calibration_db/literature_screen] [--results-dir=results]
#
# Needs  <screen-dir>/<Crop>_database_screen.csv (copy it from the PC:
#        Outputs/coefficients_literature/) and the round-1 results
#        (<results-dir>/<Crop>/summary_task and /subnational).
# Writes <PKG_ROOT>/results_literature/:
#   <Crop>_best_within_literature_<level>.csv   per province: best in-range run, its coefficients and metrics, the unconstrained winner's metrics, differences
#   <Crop>_best_domain_within_literature.csv    the single best in-range combination for the whole domain (one row per level, plus the unconstrained domain winner)
#   literature_constrained_summary.csv          one row per crop and level: medians and how many provinces are unaffected

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/74_best_within_literature_range.R <PKG_ROOT> [crops] [--screen-dir=...] [--results-dir=results]")
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
PKG_ROOT <- normalizePath(pos[1])
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
SCREEN_DIR <- getarg("screen-dir", file.path(PKG_ROOT, "calibration_db", "literature_screen"))
RESULTS_DIR <- getarg("results-dir", "results")
OUT <- file.path(PKG_ROOT, "results_literature"); dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
source(file.path(PKG_ROOT, "scripts", "hpc_ranking.R"))
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
MET <- names(COMPOSITE_WEIGHTS)   # d r MAE nRMSE
LEVELS <- c(envelope = "all_in_envelope", core = "all_in_core")

summ <- list()
for (crop in CROPS) {
  sf <- file.path(SCREEN_DIR, sprintf("%s_database_screen.csv", crop))
  if (!file.exists(sf)) { message(sprintf("%-12s no %s - copy Outputs/coefficients_literature/%s_database_screen.csv there first - skipping", crop, sf, crop)); next }
  scr <- utils::read.csv(sf, stringsAsFactors = FALSE)
  pcols <- setdiff(names(scr), c("run_id", "source", "cultivar_name", "n_params", "n_in_envelope", "n_in_core", "all_in_envelope", "all_in_core"))

  d0 <- file.path(PKG_ROOT, RESULTS_DIR, crop)
  dom <- read_all(file.path(d0, "summary_task"), "^summary_task[0-9]+_core[0-9]+[.]csv$")
  if (is.null(dom)) { message(sprintf("%-12s no %s/%s/summary_task - skipping", crop, RESULTS_DIR, crop)); next }
  dom <- eligible_runs(dom, crop)
  sub <- read_all(file.path(d0, "subnational"), "[.]csv$")
  if (is.null(sub)) { message(sprintf("%-12s no %s/%s/subnational - skipping", crop, RESULTS_DIR, crop)); next }
  names(sub)[names(sub) == "unit"] <- "region"
  sub <- sub[sub$run_id %in% dom$run_id, ]
  sub <- sub[Reduce(`&`, lapply(MET, function(m) is.finite(sub[[m]]))), ]
  if (!nrow(sub)) { message(sprintf("%-12s no eligible run with finite metrics - skipping", crop)); next }
  cat(sprintf("\n=== %s: %d eligible runs scored; in literature envelope: %d, in core band: %d ===\n", crop,
              length(unique(sub$run_id)), sum(unique(sub$run_id) %in% scr$run_id[scr$all_in_envelope]), sum(unique(sub$run_id) %in% scr$run_id[scr$all_in_core])))

  best_of <- function(z) { z$composite_score <- round(composite_score(z[, MET, drop = FALSE]), 4); z[which.min(z$composite_score), , drop = FALSE] }
  unc <- do.call(rbind, lapply(split(sub, sub$region), best_of))
  names(unc)[match(c("run_id", MET), names(unc))] <- paste0("unc_", c("run_id", MET))

  for (lv in names(LEVELS)) {
    ok <- scr$run_id[scr[[LEVELS[[lv]]]] %in% TRUE]
    sl <- sub[sub$run_id %in% ok, ]
    if (!nrow(sl)) { cat(sprintf("  %-8s no scored run lies inside the %s\n", lv, lv)); next }
    npool <- table(sl$region)
    con <- do.call(rbind, lapply(split(sl, sl$region), best_of))
    con$n_allowed_runs_scored <- as.integer(npool[con$region])
    con <- cbind(con[, c("region", "run_id", "composite_score", "n_allowed_runs_scored", "n_years", intersect("R2", names(con)), MET), drop = FALSE],
                 scr[match(con$run_id, scr$run_id), pcols, drop = FALSE])
    out <- merge(con, unc[, c("region", paste0("unc_", c("run_id", MET)))], by = "region", all.x = TRUE)
    out$same_run_as_unconstrained <- out$run_id == out$unc_run_id
    out$delta_d <- round(out$d - out$unc_d, 4); out$delta_r <- round(out$r - out$unc_r, 4)
    out$delta_MAE <- round(out$MAE - out$unc_MAE, 1); out$delta_nRMSE <- round(out$nRMSE - out$unc_nRMSE, 4)
    out <- out[order(out$region), ]
    utils::write.csv(out, file.path(OUT, sprintf("%s_best_within_literature_%s.csv", crop, lv)), row.names = FALSE)
    nprov <- length(unique(sub$region))
    cat(sprintf("  %-8s provinces with an in-range candidate: %d of %d | unconstrained winner already in range: %d\n", lv, nrow(out), nprov, sum(out$same_run_as_unconstrained)))
    cat(sprintf("           median d  %.3f (unconstrained %.3f) | r %.3f (%.3f) | MAE %.0f (%.0f) | nRMSE %.3f (%.3f)\n",
                stats::median(out$d), stats::median(out$unc_d), stats::median(out$r), stats::median(out$unc_r),
                stats::median(out$MAE), stats::median(out$unc_MAE), stats::median(out$nRMSE), stats::median(out$unc_nRMSE)))
    summ[[paste(crop, lv)]] <- data.frame(crop = crop, level = lv, provinces_total = nprov, provinces_with_candidate = nrow(out),
      unconstrained_already_in_range = sum(out$same_run_as_unconstrained),
      median_d = round(stats::median(out$d), 3), median_d_unconstrained = round(stats::median(out$unc_d), 3),
      median_r = round(stats::median(out$r), 3), median_r_unconstrained = round(stats::median(out$unc_r), 3),
      median_MAE = round(stats::median(out$MAE), 1), median_MAE_unconstrained = round(stats::median(out$unc_MAE), 1),
      median_nRMSE = round(stats::median(out$nRMSE), 3), median_nRMSE_unconstrained = round(stats::median(out$unc_nRMSE), 3), stringsAsFactors = FALSE)
  }

  # ---- single best combination for the whole domain (domain-wide metrics) ----
  dd <- dom[dom$run_id %in% scr$run_id, ]
  dd <- dd[Reduce(`&`, lapply(MET, function(m) is.finite(dd[[m]]))), ]
  pick <- function(z, label) { if (!nrow(z)) return(NULL); z$composite_score <- composite_score(z[, MET, drop = FALSE]); z <- z[which.min(z$composite_score), , drop = FALSE]
    cbind(data.frame(pool = label, run_id = z$run_id, n_candidates = NA_integer_, stringsAsFactors = FALSE), z[, MET, drop = FALSE], scr[match(z$run_id, scr$run_id), pcols, drop = FALSE]) }
  rows <- list(pick(dd, "unconstrained"), pick(dd[dd$run_id %in% scr$run_id[scr$all_in_envelope %in% TRUE], ], "in literature envelope"),
               pick(dd[dd$run_id %in% scr$run_id[scr$all_in_core %in% TRUE], ], "in literature core band"))
  rows <- rows[!vapply(rows, is.null, NA)]
  if (length(rows)) {
    dm <- rbind_union(rows)
    dm$n_candidates <- c(nrow(dd), sum(dd$run_id %in% scr$run_id[scr$all_in_envelope %in% TRUE]), sum(dd$run_id %in% scr$run_id[scr$all_in_core %in% TRUE]))[seq_len(nrow(dm))]
    utils::write.csv(dm, file.path(OUT, sprintf("%s_best_domain_within_literature.csv", crop)), row.names = FALSE)
    cat("  domain-wide best single combination:\n"); print(dm[, intersect(c("pool", "run_id", "n_candidates", MET, pcols), names(dm))], row.names = FALSE)
  }
}
if (length(summ)) { s <- do.call(rbind, summ); utils::write.csv(s, file.path(OUT, "literature_constrained_summary.csv"), row.names = FALSE) }
cat("\n->", OUT, "\n")
