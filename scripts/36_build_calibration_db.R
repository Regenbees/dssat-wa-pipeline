# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-28 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/36_build_calibration_db.R
# =============================================================================
# Build the CALIBRATION DATABASE for each crop: one row per simulation the
# calibrator will run, so the model can simply loop the rows.
#
# Rows = (existing cultivars + LHS samples of the coefficient ranges) x fertiliser
#        levels (default -25% / 0 / +25% of the ISIMIP N rate) x sowing dates
#        (nominal date +/- up to 30 d in 10-d steps).
#
# Per crop it writes Outputs/calibration/<crop>_calibration_db.{xlsx,csv} with
# sheets:
#   calibration_runs     the loop table: run_id, source, cultivar, one column per
#                        genetic coefficient, fert_factor, + empty result columns
#                        (status, n_obs, R2, r, d, MAE, RMSE, nRMSE, NSE, PBIAS)
#   cultivars_available  every cultivar in the crop's .CUL + its coefficients
#   coefficient_ranges   min/max/step/sensitivity (DSSAT MINIMA/MAXIMA) and the
#                        spread actually seen across the real cultivars
#   fertilizer_levels    the N multipliers and what they mean
#   metrics_definitions  what each metric is and which direction is better
#   README               how the calibrator consumes this file
#
#   Rscript scripts/36_build_calibration_db.R [n_lhs] [crops] [fert_pct]

args <- commandArgs(trailingOnly = TRUE)
# NA (arg omitted) = size per dimension (LHS_PER_DIM x d), the old default.
# An EXPLICIT 0 disables synthetic sampling entirely: real, released DSSAT
# cultivars only (biophysically real by construction -- no independently-
# sampled coefficient combination that a real breeding program never produced).
N_LHS <- if (length(args) >= 1) as.integer(args[1]) else NA_integer_
ONLY  <- if (length(args) >= 2 && nzchar(args[2])) strsplit(args[2], ",")[[1]] else NULL
FPCT  <- if (length(args) >= 3) as.numeric(args[3]) else 25      # +/- this % of N
SOWSTEP <- if (length(args) >= 4) as.integer(args[4]) else 10L   # days between sowing dates
SOWMAX  <- if (length(args) >= 6) as.integer(args[6]) else 30L   # max +/- sowing offset (days) around nominal
# LHS samples are sized per DIMENSION (50 x d). Restricting the calibration to the
# literature-identified sensitive coefficients cuts d sharply (cassava 15 -> 4),
# so far fewer samples give the SAME coverage of the retained space.
LHS_PER_DIM <- if (length(args) >= 5) as.integer(args[5]) else 50L

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))
registry <- load_crops(file.path(root, "config", "crops.csv"))
# literature-identified sensitive coefficients (config/sensitive_coefficients.csv)
SENS <- utils::read.csv(file.path(root, "config", "sensitive_coefficients.csv"),
                        stringsAsFactors = FALSE)

CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
YIELD_COL <- c(Maize = "HWAM", Rice = "HWAM", Cassava = "HWAHF",
               PearlMillet = "HWAM", Sorghum = "HWAM")
FERT <- data.frame(
  fert_level = c("minus", "base", "plus"),
  fert_factor = c(1 - FPCT/100, 1, 1 + FPCT/100),
  fert_scale_pct = c(-FPCT, 0, FPCT),
  description = c(sprintf("ISIMIP N x %.2f (-%g%%)", 1 - FPCT/100, FPCT),
                  "ISIMIP N as-is (histsoc median 1979-2014)",
                  sprintf("ISIMIP N x %.2f (+%g%%)", 1 + FPCT/100, FPCT)),
  stringsAsFactors = FALSE)

ranges_all <- utils::read.csv(file.path(root, "data/coefficients/coefficient_ranges_default.csv"),
                              stringsAsFactors = FALSE)
# User-revised min/max/step per coefficient (config/revised_coefficient_intervals.csv) --
# these replace DSSAT's generic MINIMA/MAXIMA step for the synthetic sampling below,
# rounder and coarser by design (e.g. Maize P1 step 11 -> 20). Falls back to the
# DSSAT-default range_all step if a (model, param) pair isn't listed there.
REVISED <- utils::read.csv(file.path(root, "config", "revised_coefficient_intervals.csv"),
                           stringsAsFactors = FALSE)
# Literature-reviewed cultivars (real varieties calibrated in published papers,
# data/coefficients/literature_cultivars.csv, long format: crop, cultivar_code,
# cultivar_name, country, source_url, param, value) -- added alongside the
# DSSAT .CUL existing_cultivar rows below, source = "literature_cultivar".
LIT <- utils::read.csv(file.path(root, "data/coefficients/literature_cultivars.csv"),
                       stringsAsFactors = FALSE)
# per-grid planting windows (script 31: ISIMIP date clamped into the World
# Bank/JRC observed window) -- the sowing dates step across these.
win <- utils::read.csv(file.path(repo, "sowing_window_combined.csv"), stringsAsFactors = FALSE)
out_dir <- file.path(repo, "Outputs", "calibration")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# Grid-combination sampling: each parameter is restricted to the discrete grid
# seq(min, max, by = step) (the user's revised, rounder intervals -- not a
# continuous LHS draw), then n random COMBINATIONS across those per-parameter
# grids are drawn (stratified per parameter, independently paired across
# parameters, same pairing scheme the old continuous LHS used). A full cross
# of every grid point in every dimension is combinatorially infeasible (e.g.
# Cassava's 8 coefficients alone: 16.3 billion sets) -- this draws a BOUNDED
# random sample of combinations FROM that grid instead, sized by n.
grid_sample <- function(n, lo, hi, step, seed) {
  set.seed(seed)
  vapply(seq_along(lo), function(j) {
    g <- seq(lo[j], hi[j], by = step[j])
    g[sample.int(length(g), n, replace = TRUE)]
  }, numeric(n))
}

summary_rows <- list()
for (crop in CROPS) {
  meta <- remap_dssat_paths(crop_meta(registry, crop), "C:/DSSAT48")
  model <- meta$run_module
  cul <- read_cul(meta$cultivar_file)
  cults <- cul$cultivars
  rg <- ranges_all[ranges_all$model == model, ]
  # Calibrate the coefficients that the .CUL exposes AND we have a range for AND
  # the cultivars actually carry. Some headers declare columns the rows omit
  # (sorghum declares PBASE/PSAT but no cultivar defines them) -- sampling those
  # would write a column DSSAT cannot use.
  pars <- intersect(cul$coefficients, rg$param[!rg$fixed])
  # keep ONLY the coefficients the literature identifies as sensitive for yield
  keep <- SENS$param[SENS$crop == crop]
  if (length(keep)) {
    dropped <- setdiff(pars, keep)
    if (length(dropped))
      message(sprintf("  %s: %d -> %d coefficients (dropped %s)", crop,
                      length(pars), length(intersect(pars, keep)), paste(dropped, collapse = ",")))
    pars <- intersect(pars, keep)
  }
  defined <- vapply(pars, function(p) any(is.finite(cults[[p]])), logical(1))
  if (any(!defined))
    message(sprintf("  %s: dropping %s (declared in the .CUL header but no cultivar defines them)",
                    crop, paste(pars[!defined], collapse = ", ")))
  pars <- pars[defined]
  rg <- rg[match(pars, rg$param), ]

  # --- rows from the existing cultivars ---
  # Drop cultivars whose row is missing any calibrated coefficient: an incomplete
  # set cannot be written back to the .CUL and DSSAT would reject it.
  ok <- stats::complete.cases(cults[, pars, drop = FALSE])
  if (any(!ok))
    message(sprintf("  %s: dropping %d cultivar(s) with incomplete coefficients (%s)",
                    crop, sum(!ok), paste(utils::head(cults$cultivar_code[!ok], 5), collapse = ", ")))
  cults <- cults[ok, , drop = FALSE]
  a <- data.frame(source = "existing_cultivar",
                  cultivar_code = cults$cultivar_code,
                  cultivar_name = cults$cultivar_name,
                  stringsAsFactors = FALSE)
  a <- cbind(a, cults[, pars, drop = FALSE])

  # user-revised min/max/step per coefficient (falls back to the DSSAT-default
  # step if a coefficient isn't in REVISED) -- computed here so it's available
  # both for filling literature-cultivar gaps below AND the grid_sample() draw.
  rv <- REVISED[REVISED$model == model, ]
  rv <- rv[match(pars, rv$param), ]
  grid_step <- ifelse(is.na(rv$step), rg$step, rv$step)
  grid_min  <- ifelse(is.na(rv$min),  rg$min,  rv$min)
  grid_max  <- ifelse(is.na(rv$max),  rg$max,  rv$max)

  # --- rows from literature-reviewed real cultivars (published, calibrated
  # varieties, not DSSAT's built-in genotype file) -- long format pivoted wide.
  # A coefficient this crop's literature source doesn't cover (e.g. Rice's
  # G1/G2, whose reported values in the source paper fall far outside
  # RICER048's own documented MINIMA/MAXIMA -- likely a units/definition
  # mismatch in that paper, not a real biophysical extreme) is filled with a
  # single grid-combination draw instead of dropping the cultivar entirely.
  a2 <- NULL
  lit <- LIT[LIT$crop == crop, ]
  if (nrow(lit) && length(pars)) {
    wide <- stats::reshape(lit[, c("cultivar_code", "cultivar_name", "param", "value")],
                           idvar = c("cultivar_code", "cultivar_name"), timevar = "param",
                           direction = "wide")
    names(wide) <- sub("^value\\.", "", names(wide))
    missing_pars <- setdiff(pars, names(wide))
    if (length(missing_pars)) {
      message(sprintf("  %s: literature source has no %s -- filled with grid-combination draws",
                      crop, paste(missing_pars, collapse = ", ")))
      fill_idx <- match(missing_pars, pars)
      m <- grid_sample(nrow(wide), grid_min[fill_idx], grid_max[fill_idx], grid_step[fill_idx],
                       seed = 1042 + which(CROPS == crop))
      colnames(m) <- missing_pars
      wide <- cbind(wide, round(as.data.frame(m), 4))
    }
    ok2 <- stats::complete.cases(wide[, pars, drop = FALSE])
    wide <- wide[ok2, , drop = FALSE]
    if (nrow(wide)) {
      a2 <- data.frame(source = "literature_cultivar",
                       cultivar_code = wide$cultivar_code,
                       cultivar_name = wide$cultivar_name,
                       stringsAsFactors = FALSE)
      a2 <- cbind(a2, wide[, pars, drop = FALSE])
      message(sprintf("  %s: +%d literature-reviewed cultivar(s) from published sources",
                      crop, nrow(a2)))
    }
  }

  b <- NULL
  n_lhs <- if (!is.na(N_LHS)) N_LHS else LHS_PER_DIM * length(pars)
  if (n_lhs > 0 && length(pars)) {
    m <- grid_sample(n_lhs, grid_min, grid_max, grid_step, seed = 42 + which(CROPS == crop))
    colnames(m) <- pars
    m <- as.data.frame(round(m, 4))
    b <- cbind(data.frame(source = "grid_sample",
                          cultivar_code = sprintf("GRD%04d", seq_len(n_lhs)),
                          cultivar_name = sprintf("grid-combination sample %d", seq_len(n_lhs)),
                          stringsAsFactors = FALSE), m)
  }
  base <- rbind(a, a2, b)

  # --- sowing dates: SOWSTEP-day offsets CENTRED ON THE NOMINAL DATE ----------
  # PLANT=R, so the date is explicit. sow_offset is signed days relative to each
  # grid's NOMINAL sowing date (sowing_doy, the ISIMIP date clamped into the
  # World Bank/JRC window); the runner sets PDATE = sowing_doy + sow_offset PER
  # GRID. Automatic (soil-water-triggered) planting was unreliable, so instead
  # we bracket the nominal date by +/- SOWMAX in SOWSTEP steps (e.g. -30..+30 by
  # 10 = 7 dates) to test whether earlier/later sowing than currently practised
  # improves the fit. Offsets are NOT clamped to the observed window - the
  # extreme +/-SOWMAX dates may fall outside it, which is deliberate.
  offs <- seq(-as.integer(SOWMAX), as.integer(SOWMAX), by = SOWSTEP)
  SOW <- data.frame(sow_offset = offs,
    sow_label = ifelse(offs == 0, "nominal", sprintf("nominal %+dd", offs)),
    stringsAsFactors = FALSE)

  # --- cross with the fertiliser levels AND the sowing dates ---
  grid <- expand.grid(fi = seq_len(nrow(FERT)), si = seq_len(nrow(SOW)))
  runs <- do.call(rbind, lapply(seq_len(nrow(grid)), function(k) {
    x <- base
    x$fert_level <- FERT$fert_level[grid$fi[k]]
    x$fert_factor <- FERT$fert_factor[grid$fi[k]]
    x$fert_scale_pct <- FERT$fert_scale_pct[grid$fi[k]]
    x$sow_offset <- SOW$sow_offset[grid$si[k]]
    x$sow_label <- SOW$sow_label[grid$si[k]]
    x }))
  runs <- cbind(data.frame(run_id = sprintf("%s_%05d", substr(crop, 1, 2), seq_len(nrow(runs))),
                           crop = crop, model = model, yield_col = YIELD_COL[[crop]],
                           stringsAsFactors = FALSE), runs)
  # result columns the calibrator fills in
  for (cc in c("status", "run_dir", "n_grids", "n_obs")) runs[[cc]] <- NA
  for (cc in c("R2", "r", "d", "MAE", "RMSE", "nRMSE", "NSE", "PBIAS")) runs[[cc]] <- NA_real_
  # simulated PHENOLOGY, averaged over the grids/seasons of the run (days after
  # planting, so it can be averaged; raw YrDoy dates cannot). Cassava has no
  # anthesis stage, so ADAP stays NA for it.
  for (cc in c("EDAP_mean", "ADAP_mean", "MDAP_mean", "EM2MAT_mean", "NDCH_mean"))
    runs[[cc]] <- NA_real_

  # --- reference sheets ---
  spread <- do.call(rbind, lapply(pars, function(p) {
    v <- suppressWarnings(as.numeric(cults[[p]])); v <- v[is.finite(v)]
    data.frame(param = p,
               dssat_min = rg$min[rg$param == p], dssat_max = rg$max[rg$param == p],
               step = rg$step[rg$param == p], sensitivity = rg$sensitivity[rg$param == p],
               cultivar_min = if (length(v)) min(v) else NA,
               cultivar_median = if (length(v)) stats::median(v) else NA,
               cultivar_max = if (length(v)) max(v) else NA,
               stringsAsFactors = FALSE) }))

  mdef <- data.frame(
    metric = c("R2", "r", "d", "MAE", "RMSE", "nRMSE", "NSE", "PBIAS",
               "EDAP_mean", "ADAP_mean", "MDAP_mean", "EM2MAT_mean", "NDCH_mean"),
    definition = c("Coefficient of determination (0-1)",
      "Pearson correlation (-1..1; keeps the sign, unlike R2)",
      "Willmott index of agreement (0-1)",
      "Mean absolute error (kg/ha)", "Root mean square error (kg/ha)",
      "RMSE as % of the observed mean", "Nash-Sutcliffe efficiency (<=1)",
      "Percent bias (% ; >0 = model over-predicts)",
      "Emergence, days after planting", "Anthesis, days after planting (no anthesis stage in cassava)",
      "Physiological maturity, days after planting",
      "EMERGENCE TO MATURITY duration (d)", "Planting to harvest (d, DSSAT NDCH)"),
    better = c("higher", "higher", "higher", "lower", "lower", "lower", "higher", "nearer 0",
               rep("reported (not scored)", 5)),
    stringsAsFactors = FALSE)

  pdf_f <- file.path(repo, "Outputs", "calibration", "planting_details_by_crop.csv")
  pdet <- if (file.exists(pdf_f)) {
    z <- utils::read.csv(pdf_f, stringsAsFactors = FALSE); z[z$crop == crop, ] } else NULL

  readme <- data.frame(item = c(
    "purpose", "loop", "coefficients", "fertiliser", "sowing date",
    "planting", "yield column", "grids", "years", "observed", "levels", "outputs"),
    value = c(
      sprintf("Calibration database for %s (%s)", crop, model),
      "One row of `calibration_runs` = one DSSAT run. Loop run_id.",
      paste("Written into the crop's .CUL as a new cultivar per row:", paste(pars, collapse = ", ")),
      sprintf("fert_factor multiplies each grid's ISIMIP N (app1_FAMN): %s",
              paste(sprintf("%s=%.2f", FERT$fert_level, FERT$fert_factor), collapse = ", ")),
      sprintf("PLANT=R (reported date). PDATE = sowing_doy + sow_offset per grid; %d offsets of %d d centred on the nominal date (+/-%d d), not clamped to the window",
              nrow(SOW), SOWSTEP, SOWMAX),
      "PPOP/PLRS/PLDP etc are explicit in planting.csv (see the planting_details sheet)",
      sprintf("%s (cassava = HWAHF fresh weight; cereals = HWAM dry)", YIELD_COL[[crop]]),
      "all 2359 grids", "1979-2019 seasonal",
      "Obs_data/Combined_Country_harvst_spam_WA.csv, matched by GridID x Year",
      "yield metrics AND mean phenology (EDAP/ADAP/MDAP/EM2MAT/NDCH) at GRID, COUNTRY and REGION level",
      "metrics_grid.csv / metrics_country.csv / metrics_region.csv + the filled db"),
    stringsAsFactors = FALSE)

  sheets <- list(calibration_runs = runs, cultivars_available = cults,
                 coefficient_ranges = spread, fertilizer_levels = FERT,
                 sowing_dates = SOW, planting_details = pdet,
                 metrics_definitions = mdef, README = readme)
  xf <- file.path(out_dir, sprintf("%s_calibration_db.xlsx", crop))
  if (requireNamespace("writexl", quietly = TRUE)) writexl::write_xlsx(sheets, xf)
  utils::write.csv(runs, file.path(out_dir, sprintf("%s_calibration_db.csv", crop)),
                   row.names = FALSE)

  message(sprintf("%-12s %3d cult + %d lit + %d grid = %4d sets x %d fert x %2d sow = %6d runs | %2d coefs",
                  crop, nrow(a), if (is.null(a2)) 0 else nrow(a2), if (is.null(b)) 0 else nrow(b),
                  nrow(base), nrow(FERT), nrow(SOW), nrow(runs), length(pars)))
  summary_rows[[crop]] <- data.frame(crop = crop, model = model,
    cultivars = nrow(a), literature = if (is.null(a2)) 0L else nrow(a2),
    lhs = if (is.null(b)) 0L else nrow(b),
    coef_sets = nrow(base), fert_levels = nrow(FERT), sow_dates = nrow(SOW),
    total_runs = nrow(runs),
    n_coefficients = length(pars), coefficients = paste(pars, collapse = " "),
    file = basename(xf), stringsAsFactors = FALSE)
}
s <- do.call(rbind, summary_rows)
utils::write.csv(s, file.path(out_dir, "_calibration_db_summary.csv"), row.names = FALSE)
cat("\n=== calibration databases ===\n")
print(s[, c("crop", "model", "cultivars", "literature", "lhs", "coef_sets", "fert_levels",
            "sow_dates", "total_runs", "n_coefficients")], row.names = FALSE)
cat("\nTotal runs across crops:", sum(s$total_runs), "\n")
cat("Written to", out_dir, "\n")
