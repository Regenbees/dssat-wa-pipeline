# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/61_climate_yield_regression.R
# =============================================================================
# OBSERVED YIELD vs CLIMATE (2026-10-04): the independent data-quality check
# on the observations. The systems are rainfed with almost no fertiliser, so
# interannual yield variability should be measurably tied to growing-season
# rainfall / temperature. Where it is not, the OBSERVATION is a suspect - not
# only the DSSAT calibration.
#
# Design (and why):
#  * WITHIN-GRID ANOMALIES. Yield differs enormously between grids for
#    reasons that have nothing to do with a given year's weather (soil,
#    management, crop mix), so each grid's yield is expressed as a relative
#    anomaly (yield / grid mean - 1) and each climate indicator as a deviation
#    from that grid's own mean. Only grids with >= --min-years matched years
#    are used. This is a regression of "how much better/worse than usual was
#    this year" on "how much wetter/hotter than usual was this year" - the
#    climate signal, not the geography.
#  * Model A (parsimonious, 3 predictors): rain_total + max_dry_spell + tmean.
#    Model B (7): A + rain_first30 + hot_days + srad_mean + et0_total.
#    Predictors are standardised so coefficients are comparable.
#  * Fitted on ALL data for the crop, and again within each observation
#    SOURCE and each COUNTRY - the source split matters: e.g. MAPSPAM values
#    exist only at snapshot years (modelled, not an annual record) and
#    "Country_level" series are national statistics disaggregated to grids,
#    so a weak climate link in one source and a strong one in another points
#    at the data, not the crop.
#  * Same observation cleaning as the calibration (hpc_common.R load_obs():
#    1979-2017, finite yield, sentinel/IQR outliers removed per grid), on the
#    DETRENDED yield by default (the trend is technology/management, not
#    weather) - --target=yield_raw to test the raw series instead.
#
#   Rscript scripts/61_climate_yield_regression.R [PKG_ROOT] [crops]
#           [--ind-dir=<PKG_ROOT>/climate] [--out=<ind-dir>] [--min-years=8]
#           [--obs-file=observations_dedup_detrended.csv] [--target=yield|yield_raw]
#
# Inputs : <ind-dir>/<Crop>_climate_indicators.csv (60_extract_climate_indicators.R)
# Outputs (under --out):
#   <Crop>_regression_models.csv        R2 / adj R2 / p per scope (all, per source, per country) and model
#   <Crop>_regression_coefficients.csv  standardised coefficients of Model A (+ p-values) per scope
#   <Crop>_grid_diagnostics.csv         per grid: n years, yield CV, yield~rain correlation, sources
#   <Crop>_flagged_observations.csv     grid-years with |standardised residual| > 3 (candidate bad records)
#   climate_regression_summary.csv      one row per crop

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
PKG_ROOT <- if (length(pos) >= 1) normalizePath(pos[1]) else normalizePath(file.path(this_dir, "..", "..", "hpc_pik"))
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
IND_DIR   <- getarg("ind-dir", file.path(PKG_ROOT, "climate"))
OUT_DIR   <- getarg("out", IND_DIR)
MIN_YEARS <- as.integer(getarg("min-years", "8"))
OBS_FILE  <- getarg("obs-file", "observations_dedup_detrended.csv")
TARGET    <- getarg("target", "yield")
# --year-shift=S pairs the yield of year Y with the climate of year Y+S. 0 is
# the real analysis. -1/+1 are DIAGNOSTICS for a year misalignment in the
# observations (a classic data fault): if climate of the year before/after
# explains yield clearly better than the same year does, the yield years are
# offset. Use a separate --out when testing a shift.
YEAR_SHIFT <- as.integer(getarg("year-shift", "0"))
if (!TARGET %in% c("yield", "yield_raw")) stop("--target must be yield or yield_raw")
dir.create(OUT_DIR, recursive = TRUE, showWarnings = FALSE)

Y0 <- 1979L; Y1 <- 2017L
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
OBS_CROP <- c(Maize = "Maize", Rice = "Rice", Cassava = "Cassava", PearlMillet = "Millet", Sorghum = "Sorghum")
PRED_A <- c("rain_total", "max_dry_spell", "tmean")
PRED_B <- c(PRED_A, "rain_first30", "hot_days", "srad_mean", "et0_total")
MIN_SCOPE_N <- 200L   # don't fit a per-source / per-country model on fewer grid-years than this

# identical to hpc_common.R's flag_outliers() - copied (not sourced) so this
# script runs without the whole simulation package loaded
flag_outliers <- function(df, val_col, grid_col = "GridID") {
  v <- df[[val_col]]
  outlier <- rep(FALSE, nrow(df))
  sentinel <- !is.finite(v) | v <= 0 | v %in% c(-99, -999)
  outlier[sentinel] <- TRUE
  iqr_flag <- function(y) {
    z <- y[is.finite(y)]
    if (length(z) < 8) return(rep(FALSE, length(y)))
    q <- stats::quantile(z, c(.25, .75), na.rm = TRUE); iqr <- q[2] - q[1]
    y < q[1] - 1.5 * iqr | y > q[2] + 1.5 * iqr
  }
  for (g in unique(df[[grid_col]][!outlier])) {
    i <- which(df[[grid_col]] == g & !outlier)
    fl <- iqr_flag(v[i]); outlier[i[fl]] <- TRUE
  }
  df$outlier <- outlier; df
}

obs_all <- utils::read.csv(file.path(PKG_ROOT, "inputs", "obs", OBS_FILE), stringsAsFactors = FALSE)
if (!TARGET %in% names(obs_all)) stop(TARGET, " not in ", OBS_FILE)

adm <- utils::read.csv(file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
# a province is (country, admin-1): 9 admin-1 names (Centre, Eastern, Est, Nord, Northern, Plateau, Savanes, Sud-Ouest, Western) exist in several countries, so label those with the country to keep provinces distinct
adm$region <- ifelse(adm$region %in% adm$region[duplicated(unique(adm[, c("country_shp", "region")])$region) | adm$region %in% unique(adm[, c("country_shp", "region")])$region[duplicated(unique(adm[, c("country_shp", "region")])$region)]], paste0(adm$region, " (", adm$country_shp, ")"), adm$region)
MIN_SCOPE_N_RY <- 40L   # region-year level has far fewer rows than grid level
MIN_GRIDS_PER_CELL <- 3L

fit_scope <- function(d, preds, label, scope, model) {
  d <- d[stats::complete.cases(d[, c("ya", preds)]), ]
  min_n <- if (startsWith(scope, "RY:")) MIN_SCOPE_N_RY else MIN_SCOPE_N
  if (nrow(d) < max(min_n, 5 * length(preds)) && !scope %in% c("all", "RY:all")) return(NULL)
  if (nrow(d) < 5 * length(preds)) return(NULL)
  f <- stats::lm(stats::reformulate(preds, "ya"), data = d)
  s <- summary(f); fs <- s$fstatistic
  list(model = data.frame(scope = scope, model = model, n = nrow(d), n_grids = length(unique(d$GridID)),
                          R2 = round(s$r.squared, 4), adjR2 = round(s$adj.r.squared, 4),
                          p_value = if (is.null(fs)) NA else signif(stats::pf(fs[1], fs[2], fs[3], lower.tail = FALSE), 3),
                          stringsAsFactors = FALSE),
       coef = if (model == "A") data.frame(scope = scope, predictor = rownames(s$coefficients)[-1],
                                           std_beta = round(s$coefficients[-1, 1], 4),
                                           p_value = signif(s$coefficients[-1, 4], 3), stringsAsFactors = FALSE) else NULL,
       fit = f, data = d)
}

summary_rows <- list()
for (crop in CROPS) {
  fi <- file.path(IND_DIR, sprintf("%s_climate_indicators.csv", crop))
  if (!file.exists(fi)) { message(sprintf("%-12s no %s - run 60_extract_climate_indicators.R first - skipping", crop, fi)); next }
  ind <- utils::read.csv(fi, stringsAsFactors = FALSE)
  if (YEAR_SHIFT != 0L) ind$Year <- ind$Year - YEAR_SHIFT   # indicator row for year Y+S now joins observation year Y

  o <- obs_all[obs_all$Year >= Y0 & obs_all$Year <= Y1 & is.finite(obs_all[[TARGET]]) & obs_all$Crop == OBS_CROP[[crop]], ]
  o$ycol <- o[[TARGET]]
  o <- flag_outliers(o, "ycol")
  n_before <- nrow(o); o <- o[!o$outlier, ]
  if (!"Source" %in% names(o)) o$Source <- "unknown"
  d <- merge(o[, c("GridID", "Year", "country", "Source", "ycol")], ind, by = c("GridID", "Year"))
  # a (grid, year) can be reported by more than one source - average within source-less key
  d <- stats::aggregate(cbind(ycol, rain_total, rain_days, max_dry_spell, rain_first30, tmean, tmax_mean, hot_days, gdd,
                              srad_mean, et0_total, water_balance) ~ GridID + Year + country + Source, data = d, FUN = mean)
  ng <- table(d$GridID); keep <- names(ng)[ng >= MIN_YEARS]
  d <- d[d$GridID %in% keep, ]
  if (nrow(d) < 100) { message(sprintf("%-12s only %d grid-years in grids with >= %d years - skipping", crop, nrow(d), MIN_YEARS)); next }

  # within-grid anomalies
  gm <- stats::ave(d$ycol, d$GridID, FUN = mean)
  d$ya <- d$ycol / gm - 1
  for (p in PRED_B) { d[[p]] <- d[[p]] - stats::ave(d[[p]], d$GridID, FUN = mean) }   # deviation from grid mean
  for (p in PRED_B) { s <- stats::sd(d[[p]], na.rm = TRUE); d[[p]] <- if (is.finite(s) && s > 0) d[[p]] / s else NA_real_ }   # standardise

  mods <- list(); cfs <- list()
  add <- function(x) if (!is.null(x)) { mods[[length(mods) + 1L]] <<- x$model; if (!is.null(x$coef)) cfs[[length(cfs) + 1L]] <<- x$coef }
  fa <- fit_scope(d, PRED_A, crop, "all", "A"); add(fa)
  add(fit_scope(d, PRED_B, crop, "all", "B"))
  for (s in sort(unique(d$Source))) add(fit_scope(d[d$Source == s, ], PRED_A, crop, paste0("source:", s), "A"))
  for (cty in sort(unique(d$country))) add(fit_scope(d[d$country == cty, ], PRED_A, crop, paste0("country:", cty), "A"))
  if (is.null(fa)) { message(sprintf("%-12s could not fit the pooled model", crop)); next }

  # ---- REGION-YEAR level. These yields are reported per admin unit and
  # spread over its grid cells, so a region's cells share a common annual
  # signal - the observation's real resolution is the admin unit, not the
  # 0.5-degree grid, and a grid-level regression against grid climate mixes
  # that signal with cell-level noise. share_regionyear = the share of the
  # within-grid yield-anomaly variance that is a region-year effect common to
  # all of a region's grids; if it is large, THIS level is the fair test.
  d$region <- adm$region[match(d$GridID, adm$GridID)]
  dr <- d[!is.na(d$region), ]
  share_ry <- 1 - sum((dr$ya - stats::ave(dr$ya, dr$region, dr$Year))^2, na.rm = TRUE) / sum((dr$ya - mean(dr$ya, na.rm = TRUE))^2, na.rm = TRUE)
  ry <- stats::aggregate(dr[, c("ya", PRED_B)], by = list(region = dr$region, Year = dr$Year, Source = dr$Source, country = dr$country), FUN = mean)
  ry$ng <- as.vector(stats::aggregate(dr$ya, by = list(region = dr$region, Year = dr$Year, Source = dr$Source, country = dr$country), FUN = length)$x)
  ry <- ry[ry$ng >= MIN_GRIDS_PER_CELL, ]
  ry$GridID <- paste(ry$region, ry$Year, sep = "|")   # fit_scope counts distinct GridIDs - here that is region-year cells
  for (p in PRED_B) { s <- stats::sd(ry[[p]], na.rm = TRUE); ry[[p]] <- if (is.finite(s) && s > 0) ry[[p]] / s else NA_real_ }
  fra <- NULL
  if (nrow(ry) >= 100) {
    fra <- fit_scope(ry, PRED_A, crop, "RY:all", "A"); add(fra)
    add(fit_scope(ry, PRED_B, crop, "RY:all", "B"))
    for (s in sort(unique(ry$Source))) add(fit_scope(ry[ry$Source == s, ], PRED_A, crop, paste0("RY:source:", s), "A"))
    for (cty in sort(unique(ry$country))) add(fit_scope(ry[ry$country == cty, ], PRED_A, crop, paste0("RY:country:", cty), "A"))
  }
  models <- do.call(rbind, mods); coefs <- do.call(rbind, cfs)
  utils::write.csv(models, file.path(OUT_DIR, sprintf("%s_regression_models.csv", crop)), row.names = FALSE)
  utils::write.csv(coefs,  file.path(OUT_DIR, sprintf("%s_regression_coefficients.csv", crop)), row.names = FALSE)

  # per-grid diagnostics: near-constant series (CV ~ 0) and no yield~rain relation
  g <- do.call(rbind, lapply(split(d, d$GridID), function(z) data.frame(
    GridID = z$GridID[1], country = z$country[1], n_years = nrow(z),
    yield_mean = round(mean(z$ycol)), yield_cv = round(stats::sd(z$ycol) / mean(z$ycol), 3),
    cor_yield_rain = if (nrow(z) >= 5 && stats::sd(z$rain_total, na.rm = TRUE) > 0) round(stats::cor(z$ya, z$rain_total, use = "complete.obs"), 3) else NA_real_,
    sources = paste(sort(unique(z$Source)), collapse = "+"), stringsAsFactors = FALSE)))
  utils::write.csv(g, file.path(OUT_DIR, sprintf("%s_grid_diagnostics.csv", crop)), row.names = FALSE)

  # candidate bad records: biggest unexplained residuals of the pooled Model A
  dd <- fa$data; dd$pred <- stats::fitted(fa$fit); dd$resid <- stats::resid(fa$fit)
  dd$z <- dd$resid / stats::sd(dd$resid)
  fl <- dd[abs(dd$z) > 3, c("GridID", "Year", "country", "Source", "ycol", "ya", "pred", "z")]
  names(fl)[names(fl) == "ycol"] <- "yield_used"; fl <- fl[order(-abs(fl$z)), ]
  utils::write.csv(fl, file.path(OUT_DIR, sprintf("%s_flagged_observations.csv", crop)), row.names = FALSE)

  ma <- models[models$scope == "all" & models$model == "A", ]; mb <- models[models$scope == "all" & models$model == "B", ]
  src <- models[startsWith(models$scope, "source:") & models$model == "A", ]
  cty <- models[startsWith(models$scope, "country:") & models$model == "A", ]
  cat(sprintf("\n=== %s: %d grid-years in %d grids (>= %d yrs each; %d obs dropped as outliers) ===\n", crop, ma$n, ma$n_grids, MIN_YEARS, n_before - nrow(o)))
  cat(sprintf("  Model A (rain, dry spell, tmean): R2 %.3f (adj %.3f), p %s | Model B (7 predictors): R2 %.3f (adj %.3f)\n",
              ma$R2, ma$adjR2, format(ma$p_value), if (nrow(mb)) mb$R2 else NA, if (nrow(mb)) mb$adjR2 else NA))
  if (nrow(src)) { cat("  by source:\n"); print(src[, c("scope", "n", "n_grids", "R2", "p_value")], row.names = FALSE) }
  if (nrow(cty)) cat(sprintf("  by country (n=%d): R2 median %.3f, range %.3f-%.3f\n", nrow(cty), stats::median(cty$R2), min(cty$R2), max(cty$R2)))
  cb <- coefs[coefs$scope == "all", ]; cat("  Model A standardised coefficients: ", paste(sprintf("%s %+.3f%s", cb$predictor, cb$std_beta, ifelse(cb$p_value < 0.05, "*", "")), collapse = " | "), "  (* p<0.05)\n", sep = "")
  rma <- models[models$scope == "RY:all" & models$model == "A", ]; rmb <- models[models$scope == "RY:all" & models$model == "B", ]
  rsrc <- models[startsWith(models$scope, "RY:source:") & models$model == "A", ]
  rcty <- models[startsWith(models$scope, "RY:country:") & models$model == "A", ]
  cat(sprintf("  REGION-YEAR level: %.1f%% of the within-grid anomaly variance is a region-year effect shared by a region's grids\n", 100 * share_ry))
  if (nrow(rma)) {
    cat(sprintf("    Model A: R2 %.3f (adj %.3f), p %s, %d region-year cells in %d regions | Model B: R2 %.3f (adj %.3f)\n",
                rma$R2, rma$adjR2, format(rma$p_value), rma$n, length(unique(ry$region)), if (nrow(rmb)) rmb$R2 else NA, if (nrow(rmb)) rmb$adjR2 else NA))
    if (nrow(rsrc)) { cat("    by source:\n"); print(rsrc[, c("scope", "n", "R2", "p_value")], row.names = FALSE) }
    if (nrow(rcty)) cat(sprintf("    by country (n=%d): R2 median %.3f, range %.3f-%.3f\n", nrow(rcty), stats::median(rcty$R2), min(rcty$R2), max(rcty$R2)))
    rc <- coefs[coefs$scope == "RY:all", ]
    cat("    Model A standardised coefficients: ", paste(sprintf("%s %+.3f%s", rc$predictor, rc$std_beta, ifelse(rc$p_value < 0.05, "*", "")), collapse = " | "), "\n", sep = "")
  }
  cat(sprintf("  grids with near-constant yield series (CV < 0.05): %d of %d | flagged grid-years (|z|>3): %d (%.2f%%)\n",
              sum(g$yield_cv < 0.05, na.rm = TRUE), nrow(g), nrow(fl), 100 * nrow(fl) / nrow(dd)))

  summary_rows[[crop]] <- data.frame(crop = crop, grid_years = ma$n, grids = ma$n_grids, R2_modelA = ma$R2, adjR2_modelA = ma$adjR2,
    R2_modelB = if (nrow(mb)) mb$R2 else NA, p_modelA = ma$p_value,
    R2_source_min = if (nrow(src)) min(src$R2) else NA, R2_source_max = if (nrow(src)) max(src$R2) else NA,
    country_R2_median = if (nrow(cty)) round(stats::median(cty$R2), 4) else NA,
    share_regionyear = round(share_ry, 3),
    R2_RY_modelA = if (nrow(rma)) rma$R2 else NA, R2_RY_modelB = if (nrow(rmb)) rmb$R2 else NA,
    RY_cells = if (nrow(rma)) rma$n else NA,
    grids_cv_below_0.05 = sum(g$yield_cv < 0.05, na.rm = TRUE), flagged_grid_years = nrow(fl), stringsAsFactors = FALSE)
}

if (length(summary_rows)) {
  s <- do.call(rbind, summary_rows)
  utils::write.csv(s, file.path(OUT_DIR, "climate_regression_summary.csv"), row.names = FALSE)
  cat("\n=== yield-vs-climate summary (within-grid anomalies, target =", TARGET, ") ===\n"); print(s, row.names = FALSE)
  cat("\n->", OUT_DIR, "\n")
} else cat("\nNothing fitted - run 60_extract_climate_indicators.R first.\n")
