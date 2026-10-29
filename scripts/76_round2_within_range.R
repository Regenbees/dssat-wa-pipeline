# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/76_round2_within_range.R
# =============================================================================
# HOW MANY PROVINCES IMPROVED FROM ROUND 1 TO ROUND 2 WHILE STAYING INSIDE THE
# LITERATURE RANGE (2026-10-06). Run on the CLUSTER, from the EXISTING round-1
# and round-2 databases and results - no new simulation.
#
# For every province:
#   round 1 best in range  = best-scoring round-1 run whose coefficients all lie in the published range
#   round 2 best in range  = best-scoring run among ALL round-2 runs of that province (not just the
#                            round-2 winner) whose coefficients all lie in the published range
# and the head-to-head between the two, using the same rule 56_finalize_round2.R uses (composite
# score over d / r / MAE / nRMSE of the two rows). For context the same comparison is made with no
# range restriction, which for the strict gate must reproduce 56's own round-2 counts (a cross-check).
#
# Two eligibility gates for round-2 runs:
#   strict   as the original round 2 (n_years > 15 AND phenology window)
#   relaxed  phenology window only (a single-province run's n_years is that province's own years)
# "improved" is reported two ways: head-to-head win (as 56) and a win that also gains at least
# --tol on the weighted improvement index (0.3 dD + 0.3 dR - 0.2 dMAE/MAE - 0.2 dnRMSE/nRMSE).
#
#   Rscript scripts/76_round2_within_range.R <PKG_ROOT> [crops] [--level=envelope|core] [--tol=0.002]
#           [--screen-dir=<PKG_ROOT>/calibration_db/literature_screen] [--r2-dir=results2]
#
# Needs: <screen-dir>/<Crop>_database_screen.csv + literature_envelope.csv (from 73 on the PC),
#        results/<Crop>/{summary_task,subnational}, calibration_db/round2/<Crop>/*.csv,
#        results2/<Crop>/<Region>/<Crop>/{summary_task,subnational}.
# Writes <PKG_ROOT>/results_literature/:
#   <Crop>_round2_within_range.csv    per province: in-range round-1 best, in-range round-2 best, deltas, improved flags (both gates)
#   round2_within_range_summary.csv   one row per crop and gate: counts
#   and calibration_db/lit/<Crop>_round2_inrange_evaluated.csv  every eligible in-range round-2 run (relaxed gate), read by
#   75_literature_refine.R init as extra starting candidates.

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/76_round2_within_range.R <PKG_ROOT> [crops] [--level=envelope|core] [--tol=0.002]")
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
PKG_ROOT <- normalizePath(pos[1])
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
LEVEL <- getarg("level", "envelope"); TOL <- as.numeric(getarg("tol", "0.002"))
SCREEN_DIR <- getarg("screen-dir", file.path(PKG_ROOT, "calibration_db", "literature_screen")); R2_DIR <- getarg("r2-dir", "results2")
if (!LEVEL %in% c("envelope", "core")) stop("--level must be envelope or core")
source(file.path(PKG_ROOT, "scripts", "hpc_ranking.R"))
MET <- names(COMPOSITE_WEIGHTS)
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum"); if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
OUT <- file.path(PKG_ROOT, "results_literature"); dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
STATE <- file.path(PKG_ROOT, "calibration_db", "lit"); dir.create(STATE, recursive = TRUE, showWarnings = FALSE)
region_file_stem <- function(region) gsub("[^A-Za-z0-9_-]+", "_", region)
KNOWN_MGMT <- c("fert_abs_kg", "density_pct", "rue_pct", "sow_offset", "harvest_dap", "fert_factor")
REVISED <- utils::read.csv(file.path(PKG_ROOT, "config", "revised_coefficient_intervals.csv"), stringsAsFactors = FALSE)
if (!file.exists(file.path(SCREEN_DIR, "literature_envelope.csv")))
  stop("missing ", file.path(SCREEN_DIR, "literature_envelope.csv"), "\n  copy the literature screen files from the PC first:\n  rsync -av /mnt/c/ClusterSync/hpc_pik/calibration_db/literature_screen/ <user>@hpc.pik-potsdam.de:<PKG_ROOT>/calibration_db/literature_screen/")
env_all <- utils::read.csv(file.path(SCREEN_DIR, "literature_envelope.csv"), stringsAsFactors = FALSE)

improvement <- function(new, old) 0.3 * (new$d - old$d) + 0.3 * (new$r - old$r) - 0.2 * (new$MAE - old$MAE) / abs(old$MAE) - 0.2 * (new$nRMSE - old$nRMSE) / abs(old$nRMSE)
best_by <- function(z) z[which.min(composite_score(z[, MET, drop = FALSE])), , drop = FALSE]
in_range <- function(df, e) {   # all coefficients that have a literature range, and that the row sets, inside it
  ok <- rep(TRUE, nrow(df)); nset <- rep(0L, nrow(df))
  for (i in seq_len(nrow(e))) { p <- e$param[i]; if (!p %in% names(df)) next
    lo <- if (LEVEL == "core") e$core_lo[i] else e$min[i]; hi <- if (LEVEL == "core") e$core_hi[i] else e$max[i]
    v <- df[[p]]; set <- is.finite(v); nset <- nset + set; ok <- ok & (!set | (v >= lo - 1e-9 & v <= hi + 1e-9)) }
  ok & nset > 0
}

summ <- list()
for (crop in CROPS) {
  d1 <- file.path(PKG_ROOT, "results", crop)
  dom <- read_all(file.path(d1, "summary_task"), "^summary_task[0-9]+_core[0-9]+[.]csv$"); sub1 <- read_all(file.path(d1, "subnational"), "[.]csv$")
  if (is.null(dom) || is.null(sub1)) { message(sprintf("%-12s no round-1 results - skipping", crop)); next }
  dsgn_dir <- file.path(PKG_ROOT, "calibration_db", "round2", crop)
  dsg <- list.files(dsgn_dir, pattern = "[.]csv$", full.names = TRUE)
  if (!length(dsg)) { message(sprintf("%-12s no round-2 design files - skipping", crop)); next }
  db <- utils::read.csv(file.path(PKG_ROOT, "calibration_db", sprintf("%s_calibration_db.csv", crop)), stringsAsFactors = FALSE)
  e <- env_all[env_all$crop == crop, ]
  gp <- c(unique(REVISED$param[REVISED$crop == crop]), KNOWN_MGMT); gp <- gp[gp %in% names(db)]
  gp <- gp[vapply(gp, function(x) is.numeric(db[[x]]) && any(is.finite(db[[x]])), NA)]

  # ---- round 1: eligible (domain gate, as round 1 always was), province metrics
  dom <- eligible_runs(dom, crop); names(sub1)[names(sub1) == "unit"] <- "region"
  sub1 <- sub1[sub1$run_id %in% dom$run_id, ]; sub1 <- sub1[Reduce(`&`, lapply(MET, function(m) is.finite(sub1[[m]]))), ]
  sub1 <- merge(sub1, db[, c("run_id", gp)], by = "run_id")
  sub1$in_range <- in_range(sub1, e)

  # ---- round 2: every run of every province, params from its own design file
  r2 <- list()
  for (f in dsg) {
    stem <- sub("[.]csv$", "", basename(f)); dz <- utils::read.csv(f, stringsAsFactors = FALSE); region <- dz$region[1]
    base <- file.path(PKG_ROOT, R2_DIR, crop, stem, crop)
    st <- read_all(file.path(base, "summary_task"), "^summary_task[0-9]+_core[0-9]+[.]csv$"); sb <- read_all(file.path(base, "subnational"), "[.]csv$")
    if (is.null(st) || is.null(sb)) next
    uc <- intersect(c("unit", "region"), names(sb))[1]; sb$region <- sb[[uc]]; sb <- sb[sb$region == region & sb$run_id %in% dz$run_id, ]
    if (!nrow(sb)) next
    st2 <- st; elig_strict <- eligible_runs(st2, crop)$run_id
    st2$n_years <- 99; elig_relaxed <- eligible_runs(st2, crop)$run_id
    fin <- Reduce(`&`, lapply(MET, function(m) is.finite(sb[[m]])))
    sb$ok_strict <- fin & sb$run_id %in% elig_strict; sb$ok_relaxed <- fin & sb$run_id %in% elig_relaxed
    z <- merge(sb[, c("region", "run_id", MET, "ok_strict", "ok_relaxed")], dz[, c("run_id", intersect(gp, names(dz)))], by = "run_id")
    for (p in setdiff(gp, names(z))) z[[p]] <- NA_real_
    z$summary_out_dir <- file.path(R2_DIR, crop, stem, crop, "summary_out"); r2[[length(r2) + 1L]] <- z
  }
  if (!length(r2)) { message(sprintf("%-12s no round-2 results found under %s - skipping", crop, R2_DIR)); next }
  r2 <- rbind_union(r2); r2$in_range <- in_range(r2, e)
  cat(sprintf("\n=== %s: round-1 eligible runs %d (in range %d) | round-2 scored runs %d (in range %d; eligible strict %d, relaxed %d) ===\n", crop,
              length(unique(sub1$run_id)), length(unique(sub1$run_id[sub1$in_range])), nrow(r2), sum(r2$in_range), sum(r2$ok_strict), sum(r2$ok_relaxed)))

  regions <- sort(unique(sub1$region)); rows <- list(); seed <- list()
  for (g in regions) {
    s1 <- sub1[sub1$region == g, ]; r1_any <- if (nrow(s1)) best_by(s1) else NULL
    s1i <- s1[s1$in_range, ]; r1_in <- if (nrow(s1i)) best_by(s1i) else NULL
    row <- data.frame(region = g, r1_in_range_run = if (is.null(r1_in)) NA else r1_in$run_id, stringsAsFactors = FALSE)
    if (!is.null(r1_in)) { for (m in MET) row[[paste0(m, "_r1_in")]] <- r1_in[[m]]; for (p in gp) row[[paste0(p, "_r1_in")]] <- r1_in[[p]] }
    for (gate in c("strict", "relaxed")) {
      s2 <- r2[r2$region == g & r2[[paste0("ok_", gate)]], ]
      s2i <- s2[s2$in_range, ]; r2_any <- if (nrow(s2)) best_by(s2) else NULL; r2_in <- if (nrow(s2i)) best_by(s2i) else NULL
      row[[paste0("n_r2_eligible_", gate)]] <- nrow(s2); row[[paste0("n_r2_in_range_", gate)]] <- nrow(s2i)
      h2h <- function(a, b) { if (is.null(a) || is.null(b)) return(c(win = NA, idx = NA)); two <- rbind(a[, MET, drop = FALSE], b[, MET, drop = FALSE])
        sc <- composite_score(two); c(win = as.numeric(sc[2] < sc[1] - 1e-9), idx = improvement(b, a)) }
      hi <- h2h(r1_in, r2_in); ha <- h2h(r1_any, r2_any)
      row[[paste0("r2_in_range_run_", gate)]] <- if (is.null(r2_in)) NA else r2_in$run_id
      if (!is.null(r2_in) && gate == "relaxed") for (m in MET) row[[paste0(m, "_r2_in")]] <- r2_in[[m]]
      row[[paste0("improved_in_range_h2h_", gate)]] <- hi[["win"]] == 1; row[[paste0("improved_in_range_tol_", gate)]] <- isTRUE(hi[["win"]] == 1 && hi[["idx"]] >= TOL)
      row[[paste0("idx_in_range_", gate)]] <- round(hi[["idx"]], 4)
      row[[paste0("improved_any_range_h2h_", gate)]] <- ha[["win"]] == 1
      if (gate == "relaxed" && nrow(s2i)) seed[[length(seed) + 1L]] <- s2i
    }
    rows[[length(rows) + 1L]] <- row
  }
  tab <- rbind_union(rows); tab <- tab[order(tab$region), ]
  utils::write.csv(tab, file.path(OUT, sprintf("%s_round2_within_range.csv", crop)), row.names = FALSE)
  if (length(seed)) { sd <- rbind_union(seed); sd$round <- 2L; sd$eligible <- TRUE; sd$source <- "round2_existing"
    sd <- sd[, c("region", "run_id", MET, "source", gp, "round", "eligible", "summary_out_dir")]
    utils::write.csv(sd, file.path(STATE, sprintf("%s_round2_inrange_evaluated.csv", crop)), row.names = FALSE) }
  for (gate in c("strict", "relaxed")) {
    nz <- function(x) sum(x %in% TRUE)
    s <- data.frame(crop = crop, gate = gate, provinces = nrow(tab),
      with_in_range_round1_candidate = sum(!is.na(tab$r1_in_range_run)),
      with_in_range_round2_candidate = sum(tab[[paste0("n_r2_in_range_", gate)]] > 0),
      improved_any_range_h2h = nz(tab[[paste0("improved_any_range_h2h_", gate)]]),
      improved_in_range_h2h = nz(tab[[paste0("improved_in_range_h2h_", gate)]]),
      improved_in_range_with_gain_ge_tol = nz(tab[[paste0("improved_in_range_tol_", gate)]]), stringsAsFactors = FALSE)
    summ[[paste(crop, gate)]] <- s
    cat(sprintf("  %-7s gate: provinces with an in-range round-2 candidate %d of %d | improved round 1 -> round 2: any range %d | within range %d (with gain >= %.3f: %d)\n",
                gate, s$with_in_range_round2_candidate, s$provinces, s$improved_any_range_h2h, s$improved_in_range_h2h, TOL, s$improved_in_range_with_gain_ge_tol))
  }
}
if (length(summ)) { s <- do.call(rbind, summ); sf_ <- file.path(OUT, "round2_within_range_summary.csv")
  if (file.exists(sf_)) { o <- utils::read.csv(sf_, stringsAsFactors = FALSE); o <- o[!(o$crop %in% s$crop), ]; if (nrow(o)) s <- rbind_union(list(o, s)) }   # keep the rows of crops not run this time
  s <- s[order(match(s$crop, c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")), s$gate), ]; utils::write.csv(s, sf_, row.names = FALSE); cat("\n"); print(s, row.names = FALSE) }
cat("\n->", OUT, "\n")
