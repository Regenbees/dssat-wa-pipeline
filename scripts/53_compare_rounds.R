# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-08-31 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/53_compare_rounds.R
# =============================================================================
# ROUND 1 vs ROUND 2 COMPARISON, per region per crop (2026-08-28 request):
# "compare round and round 2 metrics for each region and crop". Reads each
# round's own <Crop>_region_validation_top10.csv (51_regional_validation_
# report.R output - round 1 from results/, round 2 from results2/ via
# --results-dir=), takes the rank==1 (best) row per region from EACH round,
# and reports both the raw metric values side by side and which round
# actually wins.
#
# IMPORTANT: composite_score is NOT directly comparable between rounds - it
# is a RANK normalised to [0,1] WITHIN WHATEVER POOL OF CANDIDATES IT WAS
# COMPUTED AGAINST (hpc_ranking.R). Round 1's best-per-region score is
# rank-1-of-thousands; round 2's is rank-1-of-a-much-smaller-refined-set.
# Both are 0 (best) by construction, which says nothing about whether round
# 2 actually fits BETTER. So this script ignores the stored composite_score
# columns entirely and instead re-ranks the two candidate rows (round 1's
# best vs round 2's best) against EACH OTHER using their real d/r/MAE/nRMSE
# values - a genuine head-to-head comparison, not two scores from unrelated
# pools.
#
#   Rscript scripts/53_compare_rounds.R <PKG_ROOT> [crops]
#           [--round1-dir=results] [--round2-dir=results2] [--level=region|country]

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/53_compare_rounds.R <PKG_ROOT> [crops] [--round1-dir=results] [--round2-dir=results2] [--level=region|country]")
PKG_ROOT <- normalizePath(pos[1])
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL

getarg <- function(k, default) {
  m <- grep(sprintf("^--%s=", k), args, value = TRUE)
  if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default
}
R1_DIR <- getarg("round1-dir", "results")
R2_DIR <- getarg("round2-dir", "results2")
LEVEL  <- getarg("level", "region")
if (!LEVEL %in% c("region", "country")) stop("--level must be 'region' or 'country', got: ", LEVEL)

source(file.path(PKG_ROOT, "scripts", "hpc_ranking.R"))
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)

# the 4 metrics the CURRENT composite score actually uses (d/r/MAE/nRMSE,
# 2026-08-26 revision) - re-ranking on exactly these keeps this comparison
# consistent with whatever ranking is currently driving calibration.
METRICS_FOR_COMPARE <- names(COMPOSITE_WEIGHTS)

read_best <- function(dir_name, crop) {
  f <- file.path(PKG_ROOT, dir_name, sprintf("%s_%s_validation_top10.csv", crop, LEVEL))
  if (!file.exists(f)) return(NULL)
  v <- utils::read.csv(f, stringsAsFactors = FALSE)
  v <- v[v$rank == 1, ]
  if (!nrow(v)) return(NULL)
  v
}

all_out <- list()
for (crop in CROPS) {
  b1 <- read_best(R1_DIR, crop)
  b2 <- read_best(R2_DIR, crop)
  if (is.null(b1)) { message(sprintf("%-12s no round-1 best-per-%s (%s/) - skipping", crop, LEVEL, R1_DIR)); next }
  if (is.null(b2)) { message(sprintf("%-12s no round-2 best-per-%s (%s/) - skipping", crop, LEVEL, R2_DIR)); next }

  keep_cols <- c(LEVEL, "run_id", METRICS_FOR_COMPARE)
  b1 <- b1[, intersect(keep_cols, names(b1))]
  b2 <- b2[, intersect(keep_cols, names(b2))]
  names(b1)[names(b1) != LEVEL] <- paste0(names(b1)[names(b1) != LEVEL], "_r1")
  names(b2)[names(b2) != LEVEL] <- paste0(names(b2)[names(b2) != LEVEL], "_r2")

  m <- merge(b1, b2, by = LEVEL)
  if (!nrow(m)) { message(sprintf("%-12s round 1 and round 2 share no %s(s) in common - skipping", crop, LEVEL)); next }

  # head-to-head: for EACH region, re-rank its 2 candidate rows (round-1's
  # best vs round-2's best) against each other on the real metric values -
  # NOT the stored (pool-relative, incomparable) composite_score columns.
  h2h <- do.call(rbind, lapply(seq_len(nrow(m)), function(i) {
    row <- m[i, ]
    two <- data.frame(
      round = c("round1", "round2"),
      d      = c(row$d_r1, row$d_r2),
      r      = c(row$r_r1, row$r_r2),
      MAE    = c(row$MAE_r1, row$MAE_r2),
      nRMSE  = c(row$nRMSE_r1, row$nRMSE_r2)
    )
    sc <- composite_score(two[, METRICS_FOR_COMPARE, drop = FALSE])
    winner <- if (abs(sc[1] - sc[2]) < 1e-9) "tie" else if (sc[1] < sc[2]) "round1" else "round2"
    data.frame(winner = winner)
  }))
  m$winner <- h2h$winner
  m$d_delta     <- round(m$d_r2 - m$d_r1, 4)
  m$r_delta     <- round(m$r_r2 - m$r_r1, 4)
  m$MAE_delta   <- round(m$MAE_r2 - m$MAE_r1, 1)      # negative = round 2 lower error = better
  m$nRMSE_delta <- round(m$nRMSE_r2 - m$nRMSE_r1, 1)  # negative = round 2 lower error = better

  out_cols <- c(LEVEL, "run_id_r1", "run_id_r2",
               "d_r1", "d_r2", "d_delta", "r_r1", "r_r2", "r_delta",
               "MAE_r1", "MAE_r2", "MAE_delta", "nRMSE_r1", "nRMSE_r2", "nRMSE_delta", "winner")
  m <- m[, intersect(out_cols, names(m))]
  m <- m[order(m[[LEVEL]]), ]
  m <- cbind(crop = crop, m, stringsAsFactors = FALSE)
  all_out[[crop]] <- m

  out_f <- file.path(PKG_ROOT, R2_DIR, sprintf("%s_%s_round1_vs_round2.csv", crop, LEVEL))
  utils::write.csv(m, out_f, row.names = FALSE)

  n <- nrow(m)
  n_r2 <- sum(m$winner == "round2"); n_r1 <- sum(m$winner == "round1"); n_tie <- sum(m$winner == "tie")
  cat(sprintf("\n=== %s: %d %s(s) compared (round 2 improved %d, round 1 still better %d, tied %d) ===\n",
              crop, n, LEVEL, n_r2, n_r1, n_tie))
  cat(sprintf("  mean delta (round2 - round1): d %+.3f | r %+.3f | MAE %+.1f | nRMSE %+.1f%%\n",
              mean(m$d_delta), mean(m$r_delta), mean(m$MAE_delta), mean(m$nRMSE_delta)))
  cat("  ->", out_f, "\n")
}

if (length(all_out)) {
  combined <- do.call(rbind, all_out)
  out_f <- file.path(PKG_ROOT, R2_DIR, sprintf("all_crops_%s_round1_vs_round2.csv", LEVEL))
  utils::write.csv(combined, out_f, row.names = FALSE)
  cat("\ncombined (all crops) ->", out_f, "\n")
  cat(sprintf("\noverall: %d/%d %s(s) improved by round 2 (%.1f%%)\n",
              sum(combined$winner == "round2"), nrow(combined), LEVEL,
              100 * mean(combined$winner == "round2")))
}
