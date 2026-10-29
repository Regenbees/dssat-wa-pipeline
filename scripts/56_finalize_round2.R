# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/56_finalize_round2.R
# =============================================================================
# FINALISE ROUND 2 (2026-10-04): decide, per region per crop, which run is the
# FINAL calibration - round 1's winner or round 2's winner, whichever scores
# better head-to-head - and write (a) the final best-parameters table that
# hpc_rasterize_best.R --by=final turns into rasters, and (b) the round-1-vs-
# round-2 comparison tables.
#
# A region NEVER ends up worse than round 1: if round 2's best does not beat
# round 1's best head-to-head (or round 2 had nothing for that region - not
# refined, too little data, array task not finished), round 1's winner stays
# the final answer for it.
#
# Head-to-head, not stored scores: composite_score() is a rank WITHIN
# whatever pool it was computed over (hpc_ranking.R), so round 1's
# rank-1-of-thousands and round 2's rank-1-of-a-handful are not comparable
# numbers (see 53_compare_rounds.R's header for the full reasoning). The two
# candidate rows per region are re-ranked against EACH OTHER on their real
# d / r / MAE / nRMSE values.
#
# Like-for-like metrics: round 1's metrics come from the region-pooled
# subnational validation (51_regional_validation_report.R's top10 table).
# Round 2's winner's metrics are read from that run's OWN subnational file in
# its region folder (results2/<Crop>/<Region>/<Crop>/subnational/<run_id>.csv)
# - the same region-pooled quantity - rather than from the domain-wide
# summary_task row, falling back to the latter only if that file is missing.
#
#   Rscript scripts/56_finalize_round2.R <PKG_ROOT> [crops]
#           [--round1-dir=results] [--round2-dir=results2]
#
# Needs, per crop: <round1-dir>/<Crop>_region_validation_top10.csv (run
# 51_regional_validation_report.R --level=region first) and, for round 2,
# calibration_db/<Crop>_round2_best_per_region.csv (55_merge_round2_best.R).
#
# Outputs:
#   calibration_db/<Crop>_final_best_per_region.csv   final winner per region
#                  (+ its parameters and where its Summary.OUT is archived)
#   results_final/<Crop>_region_round1_vs_round2.csv  per-region comparison
#   results_final/all_crops_round1_vs_round2.csv      same, all crops
#   results_final/round_comparison_summary.csv        one row per crop

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/56_finalize_round2.R <PKG_ROOT> [crops] [--round1-dir=results] [--round2-dir=results2]")
PKG_ROOT <- normalizePath(pos[1])
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
getarg <- function(k, default) {
  m <- grep(sprintf("^--%s=", k), args, value = TRUE)
  if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default
}
R1_DIR <- getarg("round1-dir", "results")
R2_DIR <- getarg("round2-dir", "results2")

source(file.path(PKG_ROOT, "scripts", "hpc_ranking.R"))
METRICS <- names(COMPOSITE_WEIGHTS)   # d, r, MAE, nRMSE
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)

region_file_stem <- function(region) gsub("[^A-Za-z0-9_-]+", "_", region)
MGMT_COLS <- c("sow_offset", "harvest_dap", "density_pct", "fert_abs_kg", "rue_pct")

# the parameter columns of a calibration_db-shaped table: everything between
# cultivar_name and fert_level (the genetic coefficients), plus the
# management columns that follow.
param_cols <- function(df) {
  a <- which(names(df) == "cultivar_name"); b <- which(names(df) == "fert_level")
  g <- if (length(a) && length(b) && b > a + 1) names(df)[(a + 1):(b - 1)] else character(0)
  unique(c(g, intersect(MGMT_COLS, names(df))))
}

dir.create(file.path(PKG_ROOT, "results_final"), recursive = TRUE, showWarnings = FALSE)
all_cmp <- list(); summ <- list()

for (crop in CROPS) {
  f1 <- file.path(PKG_ROOT, R1_DIR, sprintf("%s_region_validation_top10.csv", crop))
  if (!file.exists(f1)) { message(sprintf("%-12s no %s - run 51_regional_validation_report.R --level=region first - skipping", crop, f1)); next }
  v1 <- utils::read.csv(f1, stringsAsFactors = FALSE)
  v1 <- v1[v1$rank == 1, c("region", "run_id", METRICS)]
  names(v1)[-1] <- paste0(names(v1)[-1], "_r1")

  db1 <- utils::read.csv(file.path(PKG_ROOT, "calibration_db", sprintf("%s_calibration_db.csv", crop)), stringsAsFactors = FALSE)

  f2 <- file.path(PKG_ROOT, "calibration_db", sprintf("%s_round2_best_per_region.csv", crop))
  b2 <- if (file.exists(f2)) utils::read.csv(f2, stringsAsFactors = FALSE) else NULL
  if (is.null(b2)) message(sprintf("%-12s no round-2 winners yet (%s) - every region keeps its round-1 winner", crop, basename(f2)))

  # round 2 winner's like-for-like (region-pooled) metrics, from its own
  # subnational file; fall back to the summary_task metrics extract_region_
  # best.R already stored on the row.
  r2_metrics <- function(i) {
    region <- b2$region[i]; rid <- b2$run_id[i]
    sf <- file.path(PKG_ROOT, R2_DIR, crop, region_file_stem(region), crop, "subnational", sprintf("%s.csv", rid))
    if (file.exists(sf)) {
      sn <- utils::read.csv(sf, stringsAsFactors = FALSE)
      ucol <- intersect(c("unit", "region"), names(sn))[1]
      row <- sn[sn[[ucol]] == region, , drop = FALSE]
      if (nrow(row) && all(METRICS %in% names(row)) && all(is.finite(unlist(row[1, METRICS])))) {
        return(c(unlist(row[1, METRICS]), src = "subnational"))
      }
    }
    fb <- paste0("round2_", METRICS)
    if (all(fb %in% names(b2))) return(c(setNames(unlist(b2[i, fb]), METRICS), src = "summary_task"))
    NULL
  }

  m <- v1
  m$run_id_r2 <- NA_character_
  for (mm in METRICS) m[[paste0(mm, "_r2")]] <- NA_real_
  m$r2_metric_source <- NA_character_
  if (!is.null(b2)) {
    for (i in seq_len(nrow(b2))) {
      j <- match(b2$region[i], m$region)
      if (is.na(j)) next
      mt <- r2_metrics(i); if (is.null(mt)) next
      m$run_id_r2[j] <- b2$run_id[i]
      for (mm in METRICS) m[[paste0(mm, "_r2")]][j] <- as.numeric(mt[[mm]])
      m$r2_metric_source[j] <- mt[["src"]]
    }
  }
  names(m)[names(m) == "run_id"] <- "run_id_r1"

  # head-to-head per region (only where round 2 actually has a winner)
  m$final_round <- "round1"
  has2 <- !is.na(m$run_id_r2) & is.finite(m$d_r2) & is.finite(m$r_r2) & is.finite(m$MAE_r2) & is.finite(m$nRMSE_r2)
  for (i in which(has2)) {
    two <- data.frame(d = c(m$d_r1[i], m$d_r2[i]), r = c(m$r_r1[i], m$r_r2[i]),
                      MAE = c(m$MAE_r1[i], m$MAE_r2[i]), nRMSE = c(m$nRMSE_r1[i], m$nRMSE_r2[i]))
    sc <- composite_score(two[, METRICS, drop = FALSE])
    if (sc[2] < sc[1] - 1e-9) m$final_round[i] <- "round2"
  }
  m$run_id_final <- ifelse(m$final_round == "round2", m$run_id_r2, m$run_id_r1)
  for (mm in METRICS) m[[paste0(mm, "_final")]] <- ifelse(m$final_round == "round2", m[[paste0(mm, "_r2")]], m[[paste0(mm, "_r1")]])
  m$winner <- ifelse(!has2, "round1 (no round-2 candidate)", ifelse(m$final_round == "round2", "round2", "round1"))
  m$d_delta     <- round(m$d_r2 - m$d_r1, 4)
  m$r_delta     <- round(m$r_r2 - m$r_r1, 4)
  m$MAE_delta   <- round(m$MAE_r2 - m$MAE_r1, 1)     # negative = round 2 lower error
  m$nRMSE_delta <- round(m$nRMSE_r2 - m$nRMSE_r1, 4) # negative = round 2 lower error
  m$summary_out_dir <- ifelse(m$final_round == "round2",
    file.path(R2_DIR, crop, vapply(m$region, region_file_stem, ""), crop, "summary_out"),
    file.path(R1_DIR, crop, "summary_out"))

  # final table: winner + its parameters
  p1 <- db1[match(m$run_id_r1, db1$run_id), , drop = FALSE]
  pcols <- unique(c(param_cols(db1), if (!is.null(b2)) param_cols(b2)))
  prm <- as.data.frame(matrix(NA_real_, nrow(m), length(pcols), dimnames = list(NULL, pcols)))
  for (i in seq_len(nrow(m))) {
    src <- if (m$final_round[i] == "round2") b2[match(m$run_id_r2[i], b2$run_id), , drop = FALSE] else p1[i, , drop = FALSE]
    for (pc in intersect(pcols, names(src))) prm[[pc]][i] <- suppressWarnings(as.numeric(src[[pc]][1]))
  }
  final <- cbind(data.frame(crop = crop, region = m$region, final_round = m$final_round,
                            final_run_id = m$run_id_final, round1_run_id = m$run_id_r1, round2_run_id = m$run_id_r2,
                            d = m$d_final, r = m$r_final, MAE = m$MAE_final, nRMSE = m$nRMSE_final,
                            summary_out_dir = m$summary_out_dir, stringsAsFactors = FALSE), prm)
  final <- final[order(final$region), ]
  out_f <- file.path(PKG_ROOT, "calibration_db", sprintf("%s_final_best_per_region.csv", crop))
  utils::write.csv(final, out_f, row.names = FALSE)

  # ---- bridge so 52_plot_regional_maps.R works UNCHANGED on the final result:
  # it wants <dir>/<Crop>_region_validation_top10.csv (rank==1 rows) and
  # <dir>/<Crop>/grid/<run_id>.csv for each winner. The final winners live in
  # different trees (round-1 winners under results/, round-2 winners under
  # results2/<Crop>/<Region>/<Crop>/), so the small per-winner grid files are
  # copied into results_final/<Crop>/grid/ (one file per distinct winner).
  fin_dir <- file.path(PKG_ROOT, "results_final")
  utils::write.csv(data.frame(rank = 1L, region = m$region, run_id = m$run_id_final,
                              d = m$d_final, r = m$r_final, MAE = m$MAE_final, nRMSE = m$nRMSE_final),
                   file.path(fin_dir, sprintf("%s_region_validation_top10.csv", crop)), row.names = FALSE)
  gdir <- file.path(fin_dir, crop, "grid"); dir.create(gdir, recursive = TRUE, showWarnings = FALSE)
  n_cp <- 0L; n_miss <- 0L
  for (i in seq_len(nrow(m))) {
    rid <- m$run_id_final[i]
    srcg <- if (m$final_round[i] == "round2")
      file.path(PKG_ROOT, R2_DIR, crop, region_file_stem(m$region[i]), crop, "grid", sprintf("%s.csv", rid))
    else file.path(PKG_ROOT, R1_DIR, crop, "grid", sprintf("%s.csv", rid))
    if (file.exists(srcg)) { file.copy(srcg, file.path(gdir, sprintf("%s.csv", rid)), overwrite = TRUE); n_cp <- n_cp + 1L } else n_miss <- n_miss + 1L
  }
  if (n_miss) message(sprintf("  %s: %d winner grid file(s) not found on disk (yield map panels will skip those regions)", crop, n_miss))

  # ---- round 1's winners WITH their parameters (for the report package; the
  # final table only carries the parameters of whichever round won).
  p1cols <- param_cols(db1)
  r1tab <- cbind(data.frame(crop = crop, region = m$region, run_id = m$run_id_r1,
                            d = m$d_r1, r = m$r_r1, MAE = m$MAE_r1, nRMSE = m$nRMSE_r1, stringsAsFactors = FALSE),
                 stats::setNames(lapply(p1cols, function(pc) suppressWarnings(as.numeric(p1[[pc]]))), p1cols))
  utils::write.csv(r1tab[order(r1tab$region), ], file.path(fin_dir, sprintf("%s_round1_best_per_region.csv", crop)), row.names = FALSE)

  # ---- round 2 ONLY (provinces that have a round-2 winner), in the same
  # bridge format, so 52_plot_regional_maps.R can draw a ROUND-2 map exactly
  # like round 1's: --results-dir=results_round2_only. Provinces with no
  # round-2 winner simply stay grey there.
  r2dir <- file.path(PKG_ROOT, "results_round2_only")
  gdir2 <- file.path(r2dir, crop, "grid"); dir.create(gdir2, recursive = TRUE, showWarnings = FALSE)
  k2 <- which(has2)
  utils::write.csv(data.frame(rank = 1L, region = m$region[k2], run_id = m$run_id_r2[k2],
                              d = m$d_r2[k2], r = m$r_r2[k2], MAE = m$MAE_r2[k2], nRMSE = m$nRMSE_r2[k2]),
                   file.path(r2dir, sprintf("%s_region_validation_top10.csv", crop)), row.names = FALSE)
  for (i in k2) {
    srcg <- file.path(PKG_ROOT, R2_DIR, crop, region_file_stem(m$region[i]), crop, "grid", sprintf("%s.csv", m$run_id_r2[i]))
    if (file.exists(srcg)) file.copy(srcg, file.path(gdir2, sprintf("%s.csv", m$run_id_r2[i])), overwrite = TRUE)
  }

  cmp_cols <- c("region", "run_id_r1", "run_id_r2", paste0(rep(METRICS, each = 2), c("_r1", "_r2")),
                "d_delta", "r_delta", "MAE_delta", "nRMSE_delta", "winner", "r2_metric_source")
  cmp <- cbind(crop = crop, m[order(m$region), intersect(cmp_cols, names(m))], stringsAsFactors = FALSE)
  utils::write.csv(cmp, file.path(PKG_ROOT, "results_final", sprintf("%s_region_round1_vs_round2.csv", crop)), row.names = FALSE)
  all_cmp[[crop]] <- cmp

  n <- nrow(m); n2 <- sum(m$final_round == "round2"); nc <- sum(has2)
  cat(sprintf("\n=== %s: %d region(s) | round-2 candidate for %d | round 2 won %d | round 1 kept %d ===\n", crop, n, nc, n2, n - n2))
  if (nc) cat(sprintf("  where both exist, mean delta (round2 - round1): d %+.3f | r %+.3f | MAE %+.1f | nRMSE %+.3f\n",
                      mean(m$d_delta[has2]), mean(m$r_delta[has2]), mean(m$MAE_delta[has2]), mean(m$nRMSE_delta[has2])))
  cat(sprintf("  final median across regions: d %.3f | r %.3f | MAE %.1f | nRMSE %.3f   (round-1-only median d %.3f | r %.3f)\n",
              stats::median(final$d, na.rm = TRUE), stats::median(final$r, na.rm = TRUE),
              stats::median(final$MAE, na.rm = TRUE), stats::median(final$nRMSE, na.rm = TRUE),
              stats::median(m$d_r1, na.rm = TRUE), stats::median(m$r_r1, na.rm = TRUE)))
  cat("  ->", out_f, "\n")
  summ[[crop]] <- data.frame(crop = crop, regions = n, round2_candidates = nc, round2_won = n2, round1_kept = n - n2,
    median_d_round1 = round(stats::median(m$d_r1, na.rm = TRUE), 3), median_d_final = round(stats::median(final$d, na.rm = TRUE), 3),
    median_r_round1 = round(stats::median(m$r_r1, na.rm = TRUE), 3), median_r_final = round(stats::median(final$r, na.rm = TRUE), 3),
    median_MAE_round1 = round(stats::median(m$MAE_r1, na.rm = TRUE), 1), median_MAE_final = round(stats::median(final$MAE, na.rm = TRUE), 1),
    median_nRMSE_round1 = round(stats::median(m$nRMSE_r1, na.rm = TRUE), 3), median_nRMSE_final = round(stats::median(final$nRMSE, na.rm = TRUE), 3),
    stringsAsFactors = FALSE)
}

if (length(all_cmp)) {
  utils::write.csv(do.call(rbind, all_cmp), file.path(PKG_ROOT, "results_final", "all_crops_round1_vs_round2.csv"), row.names = FALSE)
  s <- do.call(rbind, summ)
  utils::write.csv(s, file.path(PKG_ROOT, "results_final", "round_comparison_summary.csv"), row.names = FALSE)
  cat("\n=== round 1 vs final (round 2 where it won) - summary ===\n"); print(s, row.names = FALSE)
  cat("\n->", file.path(PKG_ROOT, "results_final"), "\n")
  cat("next:  Rscript scripts/hpc_rasterize_best.R --by=final                          (final GeoTIFF rasters -> results_final/rasters_final/)\n")
  cat("       Rscript scripts/52_plot_regional_maps.R . --level=region --results-dir=results_final   (final agreement + yield maps -> results_final/maps/)\n")
} else cat("\nNothing finalised - no crop had a round-1 region_validation_top10.csv yet.\n")
