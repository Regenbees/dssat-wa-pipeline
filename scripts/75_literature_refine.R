# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-20 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/75_literature_refine.R
# =============================================================================
# LITERATURE-CONSTRAINED MULTI-ROUND REFINEMENT (2026-10-06 request: "take best
# parameters within the range, then do multiple rounds until we get maximum
# accuracy"). Every candidate keeps each genetic coefficient inside the
# published West African range (73_literature_coefficient_screen.R envelope),
# so accuracy is improved WITHOUT leaving what the literature supports.
#
#   init     start from each province's BEST IN-RANGE round-1 run (the same
#            candidates 74_best_within_literature_range.R ranks): builds the
#            evaluated pool (all scored in-range round-1 runs per province) and
#            the incumbent table.
#   design   round k: per province, sensitivity of each parameter against the
#            composite score over the evaluated pool, refine the most
#            sensitive (<= 3) with N new values spread over the range of the
#            top runs (the range contracts as rounds go on because the pool
#            keeps growing around the incumbent), CLIPPED to the literature
#            range; non-sensitive parameters stay at the incumbent. Candidates
#            already evaluated in ANY earlier round are dropped.
#   (simulate with 49_build_round2_slurm.R --design-subdir=lit/R<k> --results-dir=results_lit/R<k> --tag=litR<k> --post=none)
#   collect  round k: score the new runs (province-pooled metrics, same source as
#            round 1's province metrics), add them to the pool, and replace a
#            province's incumbent only if a new run gains at least --tol on
#            the weighted improvement index
#               idx = 0.3*dD + 0.3*dR - 0.2*dMAE/MAE - 0.2*dnRMSE/nRMSE
#            (same weights as the composite; relative changes for the two errors).
#            A province is CONVERGED after --patience rounds without such a gain
#            (or when no new combination is possible); converged provinces are
#            not simulated again. The loop ends when every province has converged
#            or --max-rounds is reached.
#   status   per-crop round log and current accuracy.
#   check    after the simulations of round K: were the designed runs really scored? (Rscript ... check . [crops] --round=K)
#   export   write <Crop>_litfinal_best_per_region.csv from the current best sets, without any new round (for a crop that was only initialised)
#
# Gate for region-only runs: phenology window only (+ finite metrics). The
# domain-level "n_years > 15" gate of round 1 is NOT applied to a run that
# simulates a single province, because its n_years is that province's own
# observed years (round 1's n_years was pooled across the whole domain).
#
#   Rscript scripts/75_literature_refine.R <init|design|collect|status> <PKG_ROOT> [crops]
#       [--round=K] [--levels-per-param=3] [--top=10] [--max-params-to-refine=3]
#       [--min-sensitivity=0.10] [--level=envelope|core] [--tol=0.002] [--patience=2]
#       [--screen-dir=<PKG_ROOT>/calibration_db/literature_screen]
#
# Needs in <screen-dir>: <Crop>_database_screen.csv and literature_envelope.csv
# (both written by 73_literature_coefficient_screen.R on the PC; copy them over).
# State and outputs under <PKG_ROOT>/calibration_db/lit/:
#   <Crop>_evaluated.csv     every run evaluated per province (all rounds)
#   <Crop>_incumbent.csv     current best set per province + convergence counters
#   <Crop>_litfinal_best_per_region.csv   incumbent in the same layout as <Crop>_final_best_per_region.csv
#   R<k>/<Crop>/<Region>.csv this round's design (one file per province)
#   lit_round_log.csv        one row per crop and round

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (length(pos) < 2) stop("usage: Rscript scripts/75_literature_refine.R <init|design|collect|status> <PKG_ROOT> [crops] [--round=K] ...")
CMD <- pos[1]
if (!CMD %in% c("init", "design", "collect", "status", "check", "export")) stop("command must be init, design, collect, status, check or export")
PKG_ROOT <- normalizePath(pos[2])
ONLY <- if (length(pos) >= 3 && nzchar(pos[3])) strsplit(pos[3], ",")[[1]] else NULL
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
# rounds are numbered from 3: round 1 is the original full sweep, round 2 the existing unconstrained refinement, so the first NEW in-range round is round 3, then 4, 5 ...
ROUND        <- as.integer(getarg("round", "3"))
N_LEVELS     <- as.integer(getarg("levels-per-param", "3"))
TOP_N        <- as.integer(getarg("top", "10"))
MAX_REFINE   <- as.integer(getarg("max-params-to-refine", "3"))
MIN_SENS     <- as.numeric(getarg("min-sensitivity", "0.10"))
LEVEL        <- getarg("level", "envelope")
TOL          <- as.numeric(getarg("tol", "0.002"))
PATIENCE     <- as.integer(getarg("patience", "1"))   # 1 = a province stops as soon as a round gives it no improvement
SCREEN_DIR   <- getarg("screen-dir", file.path(PKG_ROOT, "calibration_db", "literature_screen"))
# --variant=NAME (2026-10-20): a SEPARATE calibration line with its own state and results, e.g. --variant=irr for the irrigated rice variant
# (state calibration_db/lit_irr/, results results_lit_irr/). The variant's starting state is written by 92_irrigation_recalibration.R, not by init.
VARIANT <- getarg("variant", ""); VSUF <- if (nzchar(VARIANT)) paste0("_", VARIANT) else ""
if (!LEVEL %in% c("envelope", "core")) stop("--level must be envelope or core")
DUP_PAD <- 3L; MIN_POOL <- 3L; GOOD_D <- 0.6; GOOD_R <- 0.6; GOOD_WINDOW <- 2L

source(file.path(PKG_ROOT, "scripts", "hpc_ranking.R"))
MET <- names(COMPOSITE_WEIGHTS)   # d r MAE nRMSE
REVISED <- utils::read.csv(file.path(PKG_ROOT, "config", "revised_coefficient_intervals.csv"), stringsAsFactors = FALSE)
adm <- utils::read.csv(file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
region_grid_ids <- lapply(split(adm$GridID, adm$region), paste, collapse = ",")
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
MODEL <- c(Maize = "MZCER048", Rice = "RICER048", Sorghum = "SGCER048", PearlMillet = "MLCER048", Cassava = "CSYCA048")
YIELD_COL <- c(Maize = "HWAM", Rice = "HWAM", Sorghum = "HWAM", PearlMillet = "HWAM", Cassava = "HWAHF")
# fert_factor IS used by the simulation (it multiplies each grid's fertiliser rate) and round 1 varies it
# (0.75 / 1 / 1.25), so it is carried from the incumbent and refined like any other parameter - the round-2
# design (48) reset it to 1, which would silently change fertiliser together with the coefficients.
KNOWN_MGMT <- c("fert_abs_kg", "density_pct", "rue_pct", "sow_offset", "harvest_dap", "fert_factor")
STATE <- file.path(PKG_ROOT, "calibration_db", paste0("lit", VSUF)); dir.create(STATE, recursive = TRUE, showWarnings = FALSE)
region_file_stem <- function(region) gsub("[^A-Za-z0-9_-]+", "_", region)

# Sorghum G2 (1.2-8.4) carries decimals and must not be rounded to whole numbers (rounding 1.2 to 1 leaves the literature range)
WHOLE_NUMBER_PARS <- c("P1", "G2", "G4", "P5"); WHOLE_NUMBER_EXCEPTIONS <- list(Rice = "G2", PearlMillet = "G4", Sorghum = "G2")
round_val <- function(x, param, crop) {
  if (param == "fert_factor") return(round(x, 2))
  if (param %in% c("sow_offset", "harvest_dap")) return(round(x))      # whole days
  if (crop %in% names(WHOLE_NUMBER_EXCEPTIONS) && param %in% WHOLE_NUMBER_EXCEPTIONS[[crop]]) return(round(x, 4))
  round(x, if (param %in% WHOLE_NUMBER_PARS) 0 else 1)
}
rd <- function(f) utils::read.csv(f, stringsAsFactors = FALSE)
wr <- function(x, f) utils::write.csv(x, f, row.names = FALSE)
improvement <- function(new, old) 0.3 * (new$d - old$d) + 0.3 * (new$r - old$r) - 0.2 * (new$MAE - old$MAE) / abs(old$MAE) - 0.2 * (new$nRMSE - old$nRMSE) / abs(old$nRMSE)
param_cols <- function(db, crop) {
  p <- c(unique(REVISED$param[REVISED$crop == crop]), KNOWN_MGMT)
  p <- p[p %in% names(db)]; p[vapply(p, function(x) is.numeric(db[[x]]) && any(is.finite(db[[x]])), NA)]
}
# literature bounds per parameter: the envelope (or core band) where the literature has one, otherwise the range round 1 explored
bounds_for <- function(crop, params, db) {
  env <- rd(file.path(SCREEN_DIR, "literature_envelope.csv")); env <- env[env$crop == crop, ]
  b <- t(vapply(params, function(p) {
    e <- env[env$param == p, ]
    if (nrow(e)) { if (LEVEL == "core") c(e$core_lo[1], e$core_hi[1]) else c(e$min[1], e$max[1]) }
    else range(db[[p]], na.rm = TRUE)
  }, numeric(2)))
  colnames(b) <- c("lo", "hi"); b
}
sig <- function(df, params, crop) apply(as.data.frame(lapply(params, function(p) round_val(df[[p]], p, crop))), 1, paste, collapse = "|")
best_by <- function(z) z[which.min(composite_score(z[, MET, drop = FALSE])), , drop = FALSE]

# ----------------------------------------------------------------------------
for (crop in CROPS) {
  ev_f <- file.path(STATE, sprintf("%s_evaluated.csv", crop)); inc_f <- file.path(STATE, sprintf("%s_incumbent.csv", crop))
  db <- rd(file.path(PKG_ROOT, "calibration_db", sprintf("%s_calibration_db.csv", crop)))
  params <- param_cols(db, crop)

  # ===== init ================================================================
  if (CMD == "init") {
    if (nzchar(VARIANT)) stop("init does not apply to --variant=", VARIANT, ": its starting state is written by 92_irrigation_recalibration.R (seed, collect0)")
    sf <- file.path(SCREEN_DIR, sprintf("%s_database_screen.csv", crop))
    if (!file.exists(sf) || !file.exists(file.path(SCREEN_DIR, "literature_envelope.csv"))) { message(sprintf("%-12s missing screen files in %s - skipping", crop, SCREEN_DIR)); next }
    scr <- rd(sf); ok_ids <- scr$run_id[scr[[if (LEVEL == "core") "all_in_core" else "all_in_envelope"]] %in% TRUE]
    d0 <- file.path(PKG_ROOT, "results", crop)
    dom <- read_all(file.path(d0, "summary_task"), "^summary_task[0-9]+_core[0-9]+[.]csv$"); if (is.null(dom)) { message(crop, ": no round-1 results"); next }
    dom <- eligible_runs(dom, crop)
    sub <- read_all(file.path(d0, "subnational"), "[.]csv$"); if (is.null(sub)) { message(crop, ": no round-1 subnational results"); next }
    names(sub)[names(sub) == "unit"] <- "region"
    sub <- sub[sub$run_id %in% intersect(dom$run_id, ok_ids), ]
    sub <- sub[Reduce(`&`, lapply(MET, function(m) is.finite(sub[[m]]))), ]
    if (!nrow(sub)) { message(crop, ": no scored in-range run"); next }
    ev <- merge(sub[, c("region", "run_id", MET)], db[, c("run_id", "source", params)], by = "run_id")
    ev$round <- 0L; ev$eligible <- TRUE; ev$summary_out_dir <- file.path("results", crop, "summary_out")
    # also start from the in-range runs of the EXISTING unconstrained round 2, if 76_round2_within_range.R wrote them
    seed_f <- file.path(STATE, sprintf("%s_round2_inrange_evaluated.csv", crop))
    if (file.exists(seed_f)) {
      sd <- rd(seed_f); for (cn in setdiff(names(ev), names(sd))) sd[[cn]] <- NA
      sd <- sd[!(sd$run_id %in% ev$run_id), names(ev), drop = FALSE]; ev <- rbind(ev, sd)
      cat(sprintf("%-12s starting pool also includes %d in-range runs of the existing round 2\n", crop, nrow(sd)))
    }
    wr(ev, ev_f)
    inc <- do.call(rbind, lapply(split(ev, ev$region), best_by))
    inc$rounds_without_gain <- 0L; inc$converged <- FALSE; inc$round_found <- as.integer(inc$round); inc$last_gain <- NA_real_
    wr(inc, inc_f)
    cat(sprintf("%-12s init: %d in-range scored runs, %d provinces, incumbent median d %.3f r %.3f\n", crop, nrow(ev), nrow(inc), stats::median(inc$d), stats::median(inc$r)))
    next
  }
  # ===== check: did the simulations of round K really produce scored results? (no state needed) =====
  if (CMD == "check") {
    dsg <- list.files(file.path(STATE, sprintf("R%d", ROUND), crop), pattern = "[.]csv$", full.names = TRUE)
    if (!length(dsg)) { cat(sprintf("%-12s round %d: no design (nothing was simulated for this crop)\n", crop, ROUND)); next }
    rdir <- file.path(PKG_ROOT, paste0("results_lit", VSUF), sprintf("R%d", ROUND), crop)
    n_design <- 0L; n_scored <- 0L; n_finite <- 0L; n_usable <- 0L; n_prov_ok <- 0L; no_res <- character(0)
    for (f in dsg) {
      dz <- rd(f); stem <- sub("[.]csv$", "", basename(f)); n_design <- n_design + nrow(dz)
      st <- read_all(file.path(rdir, stem, crop, "summary_task"), "^summary_task[0-9]+_core[0-9]+[.]csv$")
      if (is.null(st)) { no_res <- c(no_res, dz$region[1]); next }
      st <- st[st$run_id %in% dz$run_id, ]; n_prov_ok <- n_prov_ok + 1L; n_scored <- n_scored + length(unique(st$run_id))
      fin <- Reduce(`&`, lapply(MET, function(m) is.finite(st[[m]]))); n_finite <- n_finite + sum(fin)
      st$n_years <- 99; ph <- eligible_runs(st, crop)$run_id; n_usable <- n_usable + length(unique(st$run_id[fin & st$run_id %in% ph]))
    }
    cat(sprintf("%-12s round %d: designed %d runs in %d provinces | provinces with results %d | runs scored %d (%.0f%%) | with finite accuracy %d | usable (phenology ok) %d (%.0f%%)\n",
                crop, ROUND, n_design, length(dsg), n_prov_ok, n_scored, 100 * n_scored / n_design, n_finite, n_usable, 100 * n_usable / n_design))
    if (length(no_res)) cat(sprintf("             provinces WITHOUT any result: %d, e.g. %s\n", length(no_res), paste(head(no_res, 6), collapse = ", ")))
    next
  }
  if (!file.exists(ev_f) || !file.exists(inc_f)) { message(sprintf("%-12s no state - run init first", crop)); next }
  ev <- rd(ev_f); inc <- rd(inc_f)

  # ===== design ==============================================================
  if (CMD == "design") {
    bnd <- bounds_for(crop, params, db)
    out_dir <- file.path(STATE, sprintf("R%d", ROUND), crop); unlink(out_dir, recursive = TRUE); dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
    todo <- inc$region[!inc$converged]; n_rows <- 0L; n_skip <- 0L; n_dup_only <- 0L
    for (region in todo) {
      pool <- ev[ev$region == region & ev$eligible, ]; allsig <- sig(ev[ev$region == region, ], params, crop)
      if (nrow(pool) < MIN_POOL) { n_skip <- n_skip + 1L; next }
      pool$composite_score <- composite_score(pool[, MET, drop = FALSE]); pool <- pool[order(pool$composite_score), ]
      best <- inc[inc$region == region, ][1, ]
      # a coefficient the incumbent leaves unset (NA = cultivar default, as in cassava permutation rows) stays unset
      usable <- params[vapply(params, function(p) sum(is.finite(pool[[p]])) >= 3 && is.finite(best[[p]]), NA)]
      sens <- vapply(usable, function(p) { v <- pool[[p]]; ok <- is.finite(v)
        if (sum(ok) < 3 || length(unique(v[ok])) < 2) 0 else suppressWarnings(abs(stats::cor(v[ok], pool$composite_score[ok], method = "spearman"))) }, 0)
      sens[is.na(sens)] <- 0
      refine <- usable[sens >= MIN_SENS]
      # the in-range pool is narrow, so correlations are weaker than in round 1: never let a province stall with nothing
      # to explore - always refine at least its single most sensitive coefficient
      if (!length(refine) && length(usable) && any(sens > 0)) refine <- names(which.max(sens))
      if (length(refine) > MAX_REFINE) refine <- names(sort(sens[refine], decreasing = TRUE))[seq_len(MAX_REFINE)]
      already_good <- is.finite(best$d) && is.finite(best$r) && best$d > GOOD_D && best$r > GOOD_R
      n_win <- min(nrow(pool), if (already_good) GOOD_WINDOW else max(TOP_N, ceiling(0.10 * nrow(pool))))
      win <- pool[seq_len(n_win), ]
      grids <- list()
      for (p in params) {
        # a coefficient that is not refined keeps the incumbent's EXACT value: rounding it (e.g. rice P5 523.8 -> 524) can push it outside the literature range
        if (!p %in% refine) { grids[[p]] <- best[[p]]; next }
        v <- win[[p]]; v <- v[is.finite(v)]; lo <- min(v); hi <- max(v)
        if (!(hi > lo)) {   # nothing varies in the window: open it by half the typical spacing around the incumbent
          u <- sort(unique(pool[[p]][is.finite(pool[[p]])])); sp <- if (length(u) > 1) min(diff(u)) else abs(best[[p]]) * 0.1
          lo <- best[[p]] - sp / 2; hi <- best[[p]] + sp / 2
        }
        lo <- max(lo, bnd[p, "lo"]); hi <- min(hi, bnd[p, "hi"])           # stay inside the literature range
        if (!(hi >= lo)) { lo <- hi <- min(max(best[[p]], bnd[p, "lo"]), bnd[p, "hi"]) }
        vals <- unique(round_val(seq(lo, hi, length.out = N_LEVELS + DUP_PAD), p, crop))
        grids[[p]] <- pmin(pmax(vals, bnd[p, "lo"]), bnd[p, "hi"])
      }
      full <- do.call(expand.grid, c(grids, list(KEEP.OUT.ATTRS = FALSE, stringsAsFactors = FALSE)))
      fs <- apply(as.data.frame(lapply(params, function(p) full[[p]])), 1, paste, collapse = "|")
      full <- full[!(fs %in% allsig) & !duplicated(fs), , drop = FALSE]    # nothing already evaluated in any earlier round
      target <- N_LEVELS ^ max(length(refine), 1L)
      if (nrow(full) > target) full <- full[unique(round(seq(1, nrow(full), length.out = target))), , drop = FALSE]
      n <- nrow(full)
      if (n == 0L) { inc$converged[inc$region == region] <- TRUE; n_dup_only <- n_dup_only + 1L; next }   # nothing new to try
      df <- data.frame(source = sprintf("lit_refinement_R%d", ROUND), cultivar_code = sprintf("L%d%04d", ROUND, seq_len(n)),
                       cultivar_name = sprintf("literature round %d %s combination %d", ROUND, region, seq_len(n)), stringsAsFactors = FALSE)
      df <- cbind(df, full)
      for (p in KNOWN_MGMT) if (!(p %in% names(df))) df[[p]] <- NA_real_
      if (!"fert_factor" %in% names(df)) df$fert_factor <- 1
      df$fert_level <- ifelse(df$fert_factor < 1, "minus", ifelse(df$fert_factor > 1, "plus", "base"))
      df$fert_scale_pct <- round((df$fert_factor - 1) * 100)
      df$sow_label <- ifelse(df$sow_offset == 0, "nominal", sprintf("nominal %+dd", round(df$sow_offset)))
      df$region <- region; df$target_grid_ids <- region_grid_ids[[region]]
      if ("irr_mode" %in% names(inc)) df$irr_mode <- inc$irr_mode[inc$region == region][1]   # the variant's water management, after fert_level on purpose (the run script reads the columns before it as coefficients)
      rid <- substr(gsub("[^A-Za-z0-9]", "", region), 1, 12)
      df <- cbind(data.frame(run_id = sprintf("%s_L%d_%s_%05d", substr(crop, 1, 2), ROUND, rid, seq_len(n)), crop = crop, model = MODEL[[crop]],
                             yield_col = YIELD_COL[[crop]], stringsAsFactors = FALSE), df)
      wr(df, file.path(out_dir, sprintf("%s.csv", region_file_stem(region)))); n_rows <- n_rows + n
    }
    wr(inc, inc_f)   # provinces with no new combination are now flagged converged
    cat(sprintf("%-12s round %d design: %d provinces still active, %d with a design (%d runs), %d converged for lack of new combinations, %d too little data -> %s\n",
                crop, ROUND, length(todo), length(list.files(out_dir)), n_rows, n_dup_only, n_skip, out_dir))
    next
  }

  # ===== collect =============================================================
  if (CMD == "collect") {
    rdir <- file.path(PKG_ROOT, paste0("results_lit", VSUF), sprintf("R%d", ROUND), crop)
    dsg <- list.files(file.path(STATE, sprintf("R%d", ROUND), crop), pattern = "[.]csv$", full.names = TRUE)
    if (!length(dsg)) { message(sprintf("%-12s no round-%d design files - nothing to collect", crop, ROUND)); next }
    new_rows <- list(); n_noresult <- 0L; n_ineligible <- 0L; improved <- character(0); gains <- numeric(0); noresult_regions <- character(0)
    # a run whose coefficients lie outside the literature range is NEVER eligible (it cannot become an incumbent or enter the pool)
    n_out_range <- 0L; range_hit_regions <- character(0)
    bnd_env0 <- { e0 <- rd(file.path(SCREEN_DIR, "literature_envelope.csv")); e0[e0$crop == crop & e0$param %in% params, ] }
    lit_ok <- function(df) {
      ok <- rep(TRUE, nrow(df))
      for (i in seq_len(nrow(bnd_env0))) { p <- bnd_env0$param[i]; if (!p %in% names(df)) next
        lo <- if (LEVEL == "core") bnd_env0$core_lo[i] else bnd_env0$min[i]; hi <- if (LEVEL == "core") bnd_env0$core_hi[i] else bnd_env0$max[i]
        v <- df[[p]]; ok <- ok & (is.na(v) | (v >= lo - 1e-9 & v <= hi + 1e-9)) }
      ok
    }
    for (f in dsg) {
      stem <- sub("[.]csv$", "", basename(f)); dz <- rd(f); region <- dz$region[1]
      base <- file.path(rdir, stem, crop)
      st <- read_all(file.path(base, "summary_task"), "^summary_task[0-9]+_core[0-9]+[.]csv$")
      sb <- read_all(file.path(base, "subnational"), "[.]csv$")
      if (is.null(st) || is.null(sb)) { n_noresult <- n_noresult + 1L; noresult_regions <- c(noresult_regions, region); next }
      names(sb)[names(sb) == "unit"] <- "region"; sb <- sb[sb$region == region & sb$run_id %in% dz$run_id, ]
      st$n_years <- 99                                                  # phenology-only gate for single-province runs (see header)
      okph <- eligible_runs(st, crop)$run_id
      sb$eligible <- sb$run_id %in% okph & Reduce(`&`, lapply(MET, function(m) is.finite(sb[[m]])))
      n_ineligible <- n_ineligible + sum(!sb$eligible)
      if (!nrow(sb)) next
      z <- merge(sb[, c("region", "run_id", MET, "eligible")], dz[, c("run_id", params)], by = "run_id")
      inr <- lit_ok(z); n_out_range <- n_out_range + sum(!inr & z$eligible); if (any(!inr)) range_hit_regions <- c(range_hit_regions, region)
      z$eligible <- z$eligible & inr
      if ("irr_mode" %in% names(dz)) z$irr_mode <- dz$irr_mode[match(z$run_id, dz$run_id)]
      z$source <- dz$source[match(z$run_id, dz$run_id)]; z$round <- ROUND; z$summary_out_dir <- file.path(paste0("results_lit", VSUF), sprintf("R%d", ROUND), crop, stem, crop, "summary_out")
      new_rows[[length(new_rows) + 1L]] <- z[, names(ev)[names(ev) %in% names(z)], drop = FALSE]
    }
    designed_regions <- vapply(dsg, function(f) rd(f)$region[1], "")
    if (length(new_rows)) {
      nr <- rbind_union(new_rows); for (cn in setdiff(names(ev), names(nr))) nr[[cn]] <- NA
      ev <- rbind_union(list(ev[!(ev$run_id %in% nr$run_id), ], nr[, names(ev)]))
      wr(ev, ev_f)
      for (region in unique(nr$region)) {
        cand <- nr[nr$region == region & nr$eligible, ]; i <- which(inc$region == region)
        if (!nrow(cand) || !length(i)) next
        cand$idx <- improvement(cand, inc[i, ]); b <- cand[which.max(cand$idx), ]
        if (b$idx >= TOL) {
          for (cn in intersect(names(inc), names(b))) inc[[cn]][i] <- b[[cn]]
          inc$rounds_without_gain[i] <- 0L; inc$converged[i] <- FALSE; inc$round_found[i] <- ROUND; inc$last_gain[i] <- round(b$idx, 4)
          improved <- c(improved, region); gains <- c(gains, b$idx)
        }
      }
    }
    # (a province that had runs excluded for leaving the range is not counted as stalled either: it stays active and gets a fresh design next round)
    for (region in setdiff(designed_regions, c(improved, noresult_regions, range_hit_regions))) {   # scored, but no meaningful gain this round (a province whose job produced nothing is not counted as stalled)
      i <- which(inc$region == region); if (!length(i)) next
      inc$rounds_without_gain[i] <- inc$rounds_without_gain[i] + 1L
      if (inc$rounds_without_gain[i] >= PATIENCE) inc$converged[i] <- TRUE
    }
    wr(inc, inc_f)
    # GUARANTEE: nothing evaluated in this round (and no incumbent) may lie outside the literature range of any coefficient that has one
    bnd_env <- { e <- rd(file.path(SCREEN_DIR, "literature_envelope.csv")); e[e$crop == crop & e$param %in% params, ] }
    n_outside <- 0L
    for (i in seq_len(nrow(bnd_env))) {
      p <- bnd_env$param[i]; lo <- if (LEVEL == "core") bnd_env$core_lo[i] else bnd_env$min[i]; hi <- if (LEVEL == "core") bnd_env$core_hi[i] else bnd_env$max[i]
      v <- c(ev[[p]][ev$round == ROUND & ev$eligible %in% TRUE], inc[[p]]); n_outside <- n_outside + sum(v < lo - 1e-9 | v > hi + 1e-9, na.rm = TRUE)
    }
    if (n_outside > 0) stop(sprintf("%s round %d: %d candidate/incumbent value(s) lie outside the literature range - this must not happen", crop, ROUND, n_outside))
    # incumbent in the layout of <Crop>_final_best_per_region.csv, so rasters / simulated-yield extraction can use it
    fin <- data.frame(crop = crop, region = inc$region, final_round = ifelse(inc$round_found == 0L, "round1_inrange", ifelse(inc$round_found == 2L, "round2_existing_inrange", sprintf("lit_R%d", inc$round_found))),
                      final_run_id = inc$run_id, d = inc$d, r = inc$r, MAE = inc$MAE, nRMSE = inc$nRMSE, summary_out_dir = inc$summary_out_dir, stringsAsFactors = FALSE)
    fin <- cbind(fin, inc[, params, drop = FALSE]); if ("irr_mode" %in% names(inc)) fin$irr_mode <- inc$irr_mode; wr(fin[order(fin$region), ], file.path(STATE, sprintf("%s_litfinal_best_per_region.csv", crop)))
    lg_f <- file.path(STATE, "lit_round_log.csv")
    lg <- data.frame(crop = crop, round = ROUND, provinces_designed = length(dsg), runs_scored = sum(unlist(lapply(new_rows, nrow))), runs_ineligible = n_ineligible, runs_excluded_outside_range = n_out_range, provinces_with_excluded_runs = length(unique(range_hit_regions)),
      no_result_provinces = n_noresult, provinces_improved = length(improved), median_gain_idx = if (length(gains)) round(stats::median(gains), 4) else NA,
      values_outside_literature_range = n_outside, provinces_converged = sum(inc$converged), provinces_total = nrow(inc), median_d = round(stats::median(inc$d), 4), median_r = round(stats::median(inc$r), 4),
      median_MAE = round(stats::median(inc$MAE), 1), median_nRMSE = round(stats::median(inc$nRMSE), 3), stringsAsFactors = FALSE)
    old <- if (file.exists(lg_f)) rd(lg_f) else NULL; old <- if (!is.null(old)) old[!(old$crop == crop & old$round == ROUND), ] else NULL
    wr(rbind_union(list(old, lg)), lg_f)
    cat(sprintf("%-12s round %d: %d scored (%d ineligible), %d province(s) without results | improved %d of %d | converged %d of %d | runs excluded for leaving the range: %d (%d provinces) | values outside the range among kept: 0 (checked) | median d %.3f r %.3f MAE %.0f nRMSE %.1f\n",
                crop, ROUND, lg$runs_scored, n_ineligible, n_noresult, length(improved), length(dsg), lg$provinces_converged, lg$provinces_total, n_out_range, length(unique(range_hit_regions)),
                lg$median_d, lg$median_r, lg$median_MAE, lg$median_nRMSE))
    next
  }

  # ===== export: write the final table from the CURRENT incumbents, without any new round =====
  # Used for a crop that was only initialised (best in-range run of rounds 1 and 2, no further refinement),
  # e.g. cassava, so it can go through the same raster / simulated-yield steps as the refined crops.
  if (CMD == "export") {
    fin <- data.frame(crop = crop, region = inc$region, final_round = ifelse(inc$round_found == 0L, "round1_inrange", ifelse(inc$round_found == 2L, "round2_existing_inrange", sprintf("lit_R%d", inc$round_found))),
                      final_run_id = inc$run_id, d = inc$d, r = inc$r, MAE = inc$MAE, nRMSE = inc$nRMSE, summary_out_dir = inc$summary_out_dir, stringsAsFactors = FALSE)
    fin <- cbind(fin, inc[, params, drop = FALSE]); if ("irr_mode" %in% names(inc)) fin$irr_mode <- inc$irr_mode; wr(fin[order(fin$region), ], file.path(STATE, sprintf("%s_litfinal_best_per_region.csv", crop)))
    cat(sprintf("%-12s exported %d provinces (from: %s) | median d %.3f r %.3f MAE %.0f nRMSE %.1f -> %s_litfinal_best_per_region.csv\n", crop, nrow(fin),
                paste(names(table(fin$final_round)), table(fin$final_round), sep = ":", collapse = " "), stats::median(inc$d), stats::median(inc$r), stats::median(inc$MAE), stats::median(inc$nRMSE), crop))
    next
  }

  # ===== status ==============================================================
  if (CMD == "status") {
    cat(sprintf("%-12s incumbent: %d provinces | converged %d | median d %.3f r %.3f MAE %.0f nRMSE %.1f | found in: %s\n", crop, nrow(inc), sum(inc$converged),
                stats::median(inc$d), stats::median(inc$r), stats::median(inc$MAE), stats::median(inc$nRMSE),
                paste(names(table(inc$round_found)), table(inc$round_found), sep = ":", collapse = " ")))
  }
}
if (CMD == "status") {
  lg_f <- file.path(STATE, "lit_round_log.csv"); if (file.exists(lg_f)) { cat("\nround log:\n"); print(rd(lg_f), row.names = FALSE) }
}
