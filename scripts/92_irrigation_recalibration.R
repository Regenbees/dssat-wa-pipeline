# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-24 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/92_irrigation_recalibration.R
# =============================================================================
# IRRIGATION RECALIBRATION (2026-10-20 request: "recalibrate rice, rainfed and irrigated, and for every region choose the variant
# with the better accuracy"). Rice is the crop it was asked for, but nothing in the script is rice specific (--crop=...).
#
# Idea. The rainfed calibration (literature-constrained rounds, calibration_db/lit/) left an evaluated pool and an incumbent per
# province. The IRRIGATED variant is calibrated from the same starting material, in the same state format, so the existing refinement
# machinery (75_literature_refine.R --variant=irr) can continue it:
#   seed      per province, the K best eligible runs (--pick=spread: the best K/2 plus K/2 evenly spaced over the rest of the pool, so coefficient sets that are poor under rainfed but may suit another water practice are tried too) of the rainfed pool (the rainfed incumbent among them) are written as a design with
#             irr_mode = supplemental. Same coefficients, same cells, only the water management differs.
#   (simulate with 49_build_round2_slurm.R --design-subdir=lit_irr/R0 --results-dir=results_lit_irr/R0 --tag=irrR0 --post=none)
#   collect0  scores those runs exactly like the refinement loop does (province-pooled d, r, MAE, nRMSE against the same observations)
#             and writes the state of the variant: calibration_db/lit_irr/<Crop>_evaluated.csv and _incumbent.csv
#   (optional: refinement rounds 3, 4, ... of the irrigated variant with run_lit_rounds.sh --variant=irr --start-round=3 --no-init)
#   choose    per province, the irrigated incumbent replaces the rainfed one only if it is better on the same weighted improvement index the
#             loop uses (idx = 0.3 dD + 0.3 dR - 0.2 dMAE/MAE - 0.2 dnRMSE/nRMSE >= --tol); otherwise the province stays rainfed. Writes
#             calibration_db/<Crop>_irrigation_choice.csv (both sets of metrics, the idx and the choice) and
#             calibration_db/lit/<Crop>_litirr_best_per_region.csv (the chosen set per province, with a column irr_mode), which
#             77_build_final_run.R --table=litirr turns into the final run database (irr_mode is carried into every later run).
#             Several variants can compete: --variants=irr:supplemental,flood:flood (name:mode pairs, each with its own state calibration_db/lit_<name>/).
#   finalize  (allocated calibration) best set per province with its allocated practice -> litirr table for 77_build_final_run.R, with a before/after summary
#   status    counts per step
#
#   Rscript scripts/92_irrigation_recalibration.R <seed|collect0|choose|status> <PKG_ROOT> [--crop=Rice] [--variant=irr] [--mode=supplemental]
#                                                  [--top=10] [--tol=0.002]
# The irrigation schedule itself (events by crop stage, from the province's simulated phenology) is defined in hpc/hpc_common.R (supp_schedule).

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (length(pos) < 2) stop("usage: Rscript scripts/92_irrigation_recalibration.R <seed|collect0|choose|status> <PKG_ROOT> [--crop=Rice] [--variant=irr] [--mode=supplemental] [--top=10] [--tol=0.002]")
CMD <- pos[1]; if (!CMD %in% c("seed", "collect0", "choose", "finalize", "status")) stop("command must be seed, collect0, choose, finalize or status")
PKG_ROOT <- normalizePath(pos[2])
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
CROP <- getarg("crop", "Rice"); VARIANT <- getarg("variant", "irr"); MODE <- getarg("mode", "supplemental"); TOP <- as.integer(getarg("top", "10")); TOL <- as.numeric(getarg("tol", "0.002")); PICK <- getarg("pick", "top"); if (!PICK %in% c("top", "spread")) stop("--pick must be top or spread")
VALID_MODE <- function(m) m %in% c("supplemental", "flood", "bund", "basal", "flooddrain", "automatic", "rainfed") | grepl("^(supp|flood|bundsupp)[0-9]+$", m)
if (!VALID_MODE(MODE)) stop("--mode must be rainfed, bund, supp<mm> (e.g. supp250), flood<mm> (e.g. flood30), supplemental, flood, basal, flooddrain or automatic")
ALLOC <- getarg("alloc", "")      # allocation table (94_allocate_practice.R): one practice per province, used instead of --mode
source(file.path(PKG_ROOT, "scripts", "hpc_ranking.R"))
MET <- names(COMPOSITE_WEIGHTS)
STATE_R <- file.path(PKG_ROOT, "calibration_db", "lit"); STATE_V <- file.path(PKG_ROOT, "calibration_db", paste0("lit_", VARIANT))
RES_V <- paste0("results_lit_", VARIANT)
MODEL <- c(Maize = "MZCER048", Rice = "RICER048", Sorghum = "SGCER048", PearlMillet = "MLCER048", Cassava = "CSYCA048")
YIELD_COL <- c(Maize = "HWAM", Rice = "HWAM", Sorghum = "HWAM", PearlMillet = "HWAM", Cassava = "HWAHF")
KNOWN_MGMT <- c("fert_abs_kg", "density_pct", "rue_pct", "sow_offset", "harvest_dap", "fert_factor")
rd <- function(f) utils::read.csv(f, stringsAsFactors = FALSE); wr <- function(x, f) utils::write.csv(x, f, row.names = FALSE)
region_file_stem <- function(region) gsub("[^A-Za-z0-9_-]+", "_", region)
improvement <- function(new, old) 0.3 * (new$d - old$d) + 0.3 * (new$r - old$r) - 0.2 * (new$MAE - old$MAE) / abs(old$MAE) - 0.2 * (new$nRMSE - old$nRMSE) / abs(old$nRMSE)
best_by <- function(z) z[which.min(composite_score(z[, MET, drop = FALSE])), , drop = FALSE]
REVISED <- rd(file.path(PKG_ROOT, "config", "revised_coefficient_intervals.csv"))
adm <- rd(file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv")); region_grid_ids <- lapply(split(adm$GridID, adm$region), paste, collapse = ",")
db <- rd(file.path(PKG_ROOT, "calibration_db", sprintf("%s_calibration_db.csv", CROP)))
params <- { p <- c(unique(REVISED$param[REVISED$crop == CROP]), KNOWN_MGMT); p <- p[p %in% names(db)]; p[vapply(p, function(x) is.numeric(db[[x]]) && any(is.finite(db[[x]])), NA)] }
ev_r_f <- file.path(STATE_R, sprintf("%s_evaluated.csv", CROP)); inc_r_f <- file.path(STATE_R, sprintf("%s_incumbent.csv", CROP))
ev_v_f <- file.path(STATE_V, sprintf("%s_evaluated.csv", CROP)); inc_v_f <- file.path(STATE_V, sprintf("%s_incumbent.csv", CROP))

# ===== seed =================================================================
if (CMD == "seed") {
  if (!file.exists(ev_r_f) || !file.exists(inc_r_f)) stop("no rainfed state in ", STATE_R, " (run the literature rounds first)")
  ev <- rd(ev_r_f); inc <- rd(inc_r_f)
  alloc <- NULL
  if (nzchar(ALLOC)) {
    af <- if (grepl("^([A-Za-z]:|/)", ALLOC)) ALLOC else file.path(PKG_ROOT, ALLOC); if (!file.exists(af)) stop("allocation table not found: ", af)
    alloc <- rd(af); if (!all(c("region", "irr_mode") %in% names(alloc))) stop("the allocation table needs the columns region and irr_mode")
    bad <- unique(alloc$irr_mode[!VALID_MODE(alloc$irr_mode)]); if (length(bad)) stop("unknown practice in the allocation table: ", paste(bad, collapse = ", "))
    cat(sprintf("allocation %s: %s\n", basename(af), paste(sprintf("%s=%d", names(table(alloc$irr_mode)), as.integer(table(alloc$irr_mode))), collapse = " ")))
  }
  out_dir <- file.path(STATE_V, "R0", CROP); unlink(out_dir, recursive = TRUE); dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  n_prov <- 0L; n_rows <- 0L
  for (region in inc$region) {
    pool <- ev[ev$region == region & ev$eligible %in% TRUE, ]; if (!nrow(pool)) next
    pool$composite_score <- composite_score(pool[, MET, drop = FALSE]); pool <- pool[order(pool$composite_score), ]
    pool <- pool[!duplicated(pool$run_id), ]; if (TOP > 0L && nrow(pool) > TOP) {                       # --top=0: every eligible rainfed run of the province
      if (PICK == "spread") { k1 <- ceiling(TOP / 2); rest <- seq_len(nrow(pool))[-seq_len(k1)]                 # --pick=spread: the best half by rainfed rank + evenly spaced sets from the rest
                              pool <- pool[c(seq_len(k1), rest[unique(round(seq(1, length(rest), length.out = TOP - k1)))]), ] }
      else pool <- head(pool, TOP)
    }
    n <- nrow(pool)
    df <- data.frame(source = "irr_seed_R0", cultivar_code = sprintf("I0%04d", seq_len(n)), cultivar_name = sprintf("irrigation seed %s %d", region, seq_len(n)), stringsAsFactors = FALSE)
    df <- cbind(df, pool[, params, drop = FALSE])
    for (p in KNOWN_MGMT) if (!(p %in% names(df))) df[[p]] <- NA_real_
    if (!"fert_factor" %in% names(df) || anyNA(df$fert_factor)) df$fert_factor[is.na(df$fert_factor)] <- 1
    if (!"sow_offset" %in% names(df) || anyNA(df$sow_offset)) df$sow_offset[is.na(df$sow_offset)] <- 0
    df$fert_level <- ifelse(df$fert_factor < 1, "minus", ifelse(df$fert_factor > 1, "plus", "base"))
    df$fert_scale_pct <- round((df$fert_factor - 1) * 100)
    df$sow_label <- ifelse(df$sow_offset == 0, "nominal", sprintf("nominal %+dd", round(df$sow_offset)))
    df$region <- region; df$target_grid_ids <- region_grid_ids[[region]]
    df$irr_mode <- if (nzchar(ALLOC)) { am <- alloc$irr_mode[alloc$region == region]; if (!length(am) || is.na(am[1])) "rainfed" else am[1] } else MODE
    df$origin_run_id <- pool$run_id        # irr_mode AFTER fert_level on purpose: the run script reads the columns between cultivar_name and fert_level as coefficients
    rid <- substr(gsub("[^A-Za-z0-9]", "", region), 1, 12)
    df <- cbind(data.frame(run_id = sprintf("%s_I0_%s_%05d", substr(CROP, 1, 2), rid, seq_len(n)), crop = CROP, model = MODEL[[CROP]], yield_col = YIELD_COL[[CROP]], stringsAsFactors = FALSE), df)
    wr(df, file.path(out_dir, sprintf("%s.csv", region_file_stem(region)))); n_prov <- n_prov + 1L; n_rows <- n_rows + n
  }
  cat(sprintf("%-8s seed (%s): %d provinces, %d runs (%s %d per province of the rainfed pool, same coefficients) -> %s\n", CROP, if (nzchar(ALLOC)) "allocated practice per province" else MODE, n_prov, n_rows, PICK, TOP, out_dir))
  cat(sprintf("next: simulate  Rscript scripts/49_build_round2_slurm.R . --design-subdir=lit_%s/R0 --results-dir=%s/R0 --tag=%sR0 --post=none   (or hpc/run_irrigation_recalibration.sh)\n", VARIANT, RES_V, VARIANT))
}

# ===== collect0 ===============================================================
if (CMD == "collect0") {
  dsg <- list.files(file.path(STATE_V, "R0", CROP), pattern = "[.]csv$", full.names = TRUE)
  if (!length(dsg)) stop("no seed design in ", file.path(STATE_V, "R0", CROP), " (run seed first)")
  rdir <- file.path(PKG_ROOT, RES_V, "R0", CROP); new_rows <- list(); no_result <- character(0); n_inel <- 0L
  for (f in dsg) {
    stem <- sub("[.]csv$", "", basename(f)); dz <- rd(f); region <- dz$region[1]; base <- file.path(rdir, stem, CROP)
    st <- read_all(file.path(base, "summary_task"), "^summary_task[0-9]+_core[0-9]+[.]csv$"); sb <- read_all(file.path(base, "subnational"), "[.]csv$")
    if (is.null(st) || is.null(sb)) { no_result <- c(no_result, region); next }
    names(sb)[names(sb) == "unit"] <- "region"; sb <- sb[sb$region == region & sb$run_id %in% dz$run_id, ]
    st$n_years <- 99; okph <- eligible_runs(st, CROP)$run_id
    sb$eligible <- sb$run_id %in% okph & Reduce(`&`, lapply(MET, function(m) is.finite(sb[[m]]))); n_inel <- n_inel + sum(!sb$eligible)
    if (!nrow(sb)) next
    z <- merge(sb[, c("region", "run_id", MET, "eligible")], dz[, c("run_id", params, "irr_mode")], by = "run_id")
    z$source <- dz$source[match(z$run_id, dz$run_id)]; z$round <- 0L
    z$summary_out_dir <- file.path(RES_V, "R0", CROP, stem, CROP, "summary_out")
    new_rows[[length(new_rows) + 1L]] <- z
  }
  if (!length(new_rows)) stop("no scored irrigated run found under ", rdir)
  ev <- rbind_union(new_rows); dir.create(STATE_V, recursive = TRUE, showWarnings = FALSE); wr(ev, ev_v_f)
  inc <- do.call(rbind, lapply(split(ev[ev$eligible, ], ev$region[ev$eligible]), best_by))
  inc$rounds_without_gain <- 0L; inc$converged <- FALSE; inc$round_found <- 0L; inc$last_gain <- NA_real_
  wr(inc, inc_v_f)
  cat(sprintf("%-8s collect0: %d runs scored (%d ineligible) in %d provinces; %d provinces without any result | incumbent median d %.3f r %.3f MAE %.0f nRMSE %.1f\n",
              CROP, nrow(ev), n_inel, nrow(inc), length(no_result), stats::median(inc$d), stats::median(inc$r), stats::median(inc$MAE), stats::median(inc$nRMSE)))
  if (length(no_result)) cat("         provinces without results: ", paste(head(no_result, 8), collapse = ", "), "\n")
}

# ===== choose ================================================================
# One or several irrigated variants compete with the rainfed incumbent. --variants=irr:supplemental,flood:flood (name:mode pairs; default the single
# --variant/--mode). Per province: every variant is compared with the rainfed incumbent on the improvement index; the variant with the highest
# index wins if that index is >= --tol, otherwise the province stays rainfed.
if (CMD == "choose") {
  vs <- strsplit(getarg("variants", sprintf("%s:%s", VARIANT, MODE)), ",")[[1]]
  vname <- sub(":.*$", "", vs); vmode <- ifelse(grepl(":", vs), sub("^.*:", "", vs), "supplemental")
  inc_of <- function(nm) file.path(PKG_ROOT, "calibration_db", paste0("lit_", nm), sprintf("%s_incumbent.csv", CROP))
  for (nm in vname) if (!file.exists(inc_of(nm))) stop("no state for variant ", nm, ": ", inc_of(nm))
  if (!file.exists(inc_r_f)) stop("need the rainfed incumbent: ", inc_r_f)
  r <- rd(inc_r_f); vinc <- lapply(vname, function(nm) rd(inc_of(nm))); names(vinc) <- vname
  regs <- sort(unique(r$region)); rows <- list(); fin_rows <- list()
  lab <- function(x) ifelse(x == 0L, "round1_inrange", ifelse(x == 2L, "round2_existing_inrange", sprintf("lit_R%d", x)))
  for (region in regs) {
    a <- r[r$region == region, ][1, ]
    cand <- lapply(seq_along(vname), function(i) { b <- vinc[[i]][vinc[[i]]$region == region, ]; if (nrow(b)) b[1, ] else NULL })
    idx <- vapply(cand, function(b) if (is.null(b)) NA_real_ else improvement(b, a), 0)
    best <- if (any(is.finite(idx))) which.max(replace(idx, !is.finite(idx), -Inf)) else NA_integer_
    use <- !is.na(best) && idx[best] >= TOL
    rw <- data.frame(region = region, d_rain = a$d, r_rain = a$r, MAE_rain = a$MAE, nRMSE_rain = a$nRMSE, stringsAsFactors = FALSE)
    for (i in seq_along(vname)) { b <- cand[[i]]; nm <- vname[i]
      rw[[paste0("d_", nm)]] <- if (is.null(b)) NA else b$d; rw[[paste0("r_", nm)]] <- if (is.null(b)) NA else b$r
      rw[[paste0("MAE_", nm)]] <- if (is.null(b)) NA else b$MAE; rw[[paste0("nRMSE_", nm)]] <- if (is.null(b)) NA else b$nRMSE
      rw[[paste0("idx_", nm, "_vs_rain")]] <- idx[i]; rw[[paste0("run_id_", nm)]] <- if (is.null(b)) NA else b$run_id }
    w <- if (use) cand[[best]] else a
    rw$chosen_mode <- if (use) vmode[best] else "rainfed"; rw$chosen_run_id <- w$run_id; rw$rain_run_id <- a$run_id
    rows[[length(rows) + 1L]] <- rw
    fin_rows[[length(fin_rows) + 1L]] <- cbind(data.frame(crop = CROP, region = region, final_round = if (use) sprintf("lit_%s_R%d", vname[best], as.integer(w$round_found)) else lab(as.integer(a$round_found)),
      final_run_id = w$run_id, d = w$d, r = w$r, MAE = w$MAE, nRMSE = w$nRMSE, summary_out_dir = w$summary_out_dir, stringsAsFactors = FALSE),
      w[, params, drop = FALSE], data.frame(irr_mode = if (use) vmode[best] else "rainfed", stringsAsFactors = FALSE))
  }
  ch <- rbind_union(rows); fin <- rbind_union(fin_rows)
  wr(ch, file.path(PKG_ROOT, "calibration_db", sprintf("%s_irrigation_choice.csv", CROP)))
  wr(fin[order(fin$region), ], file.path(STATE_R, sprintf("%s_litirr_best_per_region.csv", CROP)))
  cat(sprintf("%-8s choose (tol %.3f, variants %s): %s\n", CROP, TOL, paste(vs, collapse = " "),
              paste(sprintf("%s=%d", names(table(ch$chosen_mode)), as.integer(table(ch$chosen_mode))), collapse = " | ")))
  for (i in seq_along(vname)) {
    ix <- ch[[paste0("idx_", vname[i], "_vs_rain")]]
    cat(sprintf("         %-18s median d %.3f r %.3f MAE %.0f nRMSE %.1f over %d provinces with a result | index vs rainfed: median %.4f, >= tol in %d provinces\n", vs[i],
                stats::median(ch[[paste0("d_", vname[i])]], na.rm = TRUE), stats::median(ch[[paste0("r_", vname[i])]], na.rm = TRUE), stats::median(ch[[paste0("MAE_", vname[i])]], na.rm = TRUE),
                stats::median(ch[[paste0("nRMSE_", vname[i])]], na.rm = TRUE), sum(is.finite(ix)), stats::median(ix, na.rm = TRUE), sum(ix >= TOL, na.rm = TRUE)))
  }
  cat(sprintf("         rainfed only       median d %.3f r %.3f MAE %.0f nRMSE %.1f\n", stats::median(ch$d_rain), stats::median(ch$r_rain), stats::median(ch$MAE_rain), stats::median(ch$nRMSE_rain)))
  cat(sprintf("         chosen             median d %.3f r %.3f MAE %.0f nRMSE %.1f\n", stats::median(fin$d), stats::median(fin$r), stats::median(fin$MAE), stats::median(fin$nRMSE)))
  cat(sprintf("         -> calibration_db/%s_irrigation_choice.csv and calibration_db/lit/%s_litirr_best_per_region.csv (next: Rscript scripts/77_build_final_run.R . %s --table=litirr)\n", CROP, CROP, CROP))
}

# ===== finalize ===============================================================
# After the refinement rounds of an ALLOCATED calibration: the best set of every province (incumbent of the variant) with its allocated practice becomes the final
# table (calibration_db/lit/<Crop>_litirr_best_per_region.csv, column irr_mode), which 77_build_final_run.R --table=litirr turns into the final run database.
# Prints the before / after comparison with the rainfed incumbent and writes calibration_db/<Crop>_allocated_calibration_summary.csv.
if (CMD == "finalize") {
  if (!file.exists(inc_r_f) || !file.exists(inc_v_f)) stop("need both incumbents: ", inc_r_f, " and ", inc_v_f)
  r <- rd(inc_r_f); v <- rd(inc_v_f); fin_rows <- list(); sm <- list()
  for (region in sort(unique(r$region))) {
    a <- r[r$region == region, ][1, ]; b <- v[v$region == region, ]; use <- nrow(b) > 0; w <- if (use) b[1, ] else a; md <- if (use) w$irr_mode else "rainfed"
    fin_rows[[length(fin_rows) + 1L]] <- cbind(data.frame(crop = CROP, region = region, final_round = if (use) sprintf("lit_%s_R%d", VARIANT, as.integer(w$round_found)) else "rainfed_incumbent",
      final_run_id = w$run_id, d = w$d, r = w$r, MAE = w$MAE, nRMSE = w$nRMSE, summary_out_dir = w$summary_out_dir, stringsAsFactors = FALSE), w[, params, drop = FALSE], data.frame(irr_mode = md, stringsAsFactors = FALSE))
    sm[[length(sm) + 1L]] <- data.frame(region = region, irr_mode = md, rounds_run = if (use) as.integer(w$round_found) else NA, converged = if (use) w$converged else NA,
      d_rain = a$d, r_rain = a$r, MAE_rain = a$MAE, nRMSE_rain = a$nRMSE, d_final = w$d, r_final = w$r, MAE_final = w$MAE, nRMSE_final = w$nRMSE, idx_vs_rain = improvement(w, a), stringsAsFactors = FALSE)
  }
  fin <- rbind_union(fin_rows); sm <- rbind_union(sm); wr(fin[order(fin$region), ], file.path(STATE_R, sprintf("%s_litirr_best_per_region.csv", CROP))); wr(sm, file.path(PKG_ROOT, "calibration_db", sprintf("%s_allocated_calibration_summary.csv", CROP)))
  wr(fin[order(fin$region), ], file.path(STATE_R, sprintf("%s_litirr_best_per_region_%s.csv", CROP, VARIANT))); wr(sm, file.path(PKG_ROOT, "calibration_db", sprintf("%s_allocated_calibration_summary_%s.csv", CROP, VARIANT)))   # variant-specific copies
  cat(sprintf("%-8s finalize: %d provinces | practices: %s | converged %d\n", CROP, nrow(fin), paste(sprintf("%s=%d", names(table(fin$irr_mode)), as.integer(table(fin$irr_mode))), collapse = " "), sum(sm$converged %in% TRUE)))
  cat(sprintf("         median d %.3f -> %.3f | r %.3f -> %.3f | MAE %.0f -> %.0f | nRMSE %.1f -> %.1f  (rainfed incumbent -> allocated calibration)\n", median(sm$d_rain), median(sm$d_final), median(sm$r_rain), median(sm$r_final), median(sm$MAE_rain), median(sm$MAE_final), median(sm$nRMSE_rain), median(sm$nRMSE_final)))
  cat(sprintf("         provinces better than the rainfed incumbent on the weighted index: %d, worse: %d\n         -> calibration_db/lit/%s_litirr_best_per_region.csv (next: Rscript scripts/77_build_final_run.R . %s --table=litirr)\n", sum(sm$idx_vs_rain >= 0.002, na.rm = TRUE), sum(sm$idx_vs_rain < -0.002, na.rm = TRUE), CROP, CROP))
}

# ===== status =================================================================
if (CMD == "status") {
  cat(sprintf("%-8s seed design: %s | irrigated state: %s | choice table: %s\n", CROP,
              if (dir.exists(file.path(STATE_V, "R0", CROP))) sprintf("%d provinces", length(list.files(file.path(STATE_V, "R0", CROP)))) else "none",
              if (file.exists(inc_v_f)) sprintf("%d provinces", nrow(rd(inc_v_f))) else "none",
              if (file.exists(file.path(PKG_ROOT, "calibration_db", sprintf("%s_irrigation_choice.csv", CROP)))) "written" else "none"))
}
