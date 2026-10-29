# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/63_regional_climate_regression.R
# =============================================================================
# TWO REGIONAL YIELD-vs-CLIMATE REGRESSIONS: OBSERVED and SIMULATED (2026-10-06).
# The same climate predictors, the same region-year cells, the same anomaly
# transform, fitted twice:
#   MODEL OBS : observed (detrended) yield anomaly  ~ climate anomalies
#   MODEL SIM : simulated yield anomaly (each province's FINAL calibrated winner)
#               ~ the same climate anomalies
# If the calibrated model has the right climate response, the two models should
# give similar R2 and the same coefficient signs and sizes. A SIM model that is
# much more climate-driven than the OBS model means the observations carry noise
# (or non-climate effects) the crop model cannot reproduce; opposite signs flag
# a process the model gets wrong.
#
# PREDICTORS (literature-based, see docs/climate_predictor_literature_review.md).
# Rainfed West African cereals respond first to seasonal rainfall and its
# within-season distribution (dry spells, establishment rain), and to
# temperature (mean, and heat above ~35 C around flowering). Rice adds
# radiation and heat sterility; cassava is the weakest-evidenced crop and gets
# radiation as its energy-limited extra.
#   Maize        rain_total  max_dry_spell  tmean  hot_days
#   Sorghum      rain_total  max_dry_spell  rain_first30  tmean
#   PearlMillet  rain_total  max_dry_spell  rain_first30  tmean
#   Rice         rain_total  max_dry_spell  tmean  hot_days  srad_mean
#   Cassava      rain_total  max_dry_spell  tmean  srad_mean
# Override for all crops with --predictors=a,b,c.
#
# DESIGN (and why)
#  * REGION-YEAR level: the observations are reported per admin unit and spread
#    over its grid cells, so the real resolution is the province, not the 0.5
#    degree cell (60/61 found most of the signal is shared within a province).
#    A region-year is kept only if >= --min-grids matched grid cells exist.
#  * IDENTICAL CELLS for both models: only grid-years that have an observation,
#    a simulation AND climate indicators enter either model, so the models differ
#    only in the response series.
#  * ANOMALIES: each province's yield is expressed as a relative anomaly
#    (y / its own mean - 1) and each predictor as a deviation from its own mean,
#    then standardised pooled, so only the "wetter/hotter than usual" signal is
#    tested, not geography. Coefficients are therefore comparable across
#    predictors and between the two models. The observed series is the DETRENDED
#    yield (the technology trend is not weather); the simulated series needs no
#    detrending (management is fixed in the simulation).
#  * Same cleaning on both series: non-positive/sentinel values and per-grid IQR
#    outliers removed, as in the calibration (hpc_common.R flag_outliers).
#  * INFERENCE: standard errors are cluster-robust by province (successive years
#    in a province are not independent). The OBS-vs-SIM coefficient difference is
#    tested in one stacked model with the same clustering, so the covariance
#    between the two fits is accounted for.
#  * Also fitted within rainfall zones (terciles of each province's mean seasonal
#    rainfall: dry / mid / wet) because the controlling factor changes from
#    water in the Sahel to radiation/temperature in the Guinea zone, and within
#    each country with enough cells.
#
#   Rscript scripts/63_regional_climate_regression.R [PKG_ROOT] [crops]
#     [--ind-dir=<PKG_ROOT>/climate] [--sim-dir=<PKG_ROOT>/results_final/sim_yields]
#     [--out=<PKG_ROOT>/climate/regional] [--obs-file=observations_dedup_detrended.csv]
#     [--target=yield|yield_raw] [--min-grids=3] [--min-years=8] [--predictors=a,b,c]
#
# Inputs : <ind-dir>/<Crop>_climate_indicators.csv   (60_extract_climate_indicators.R)
#          <sim-dir>/<Crop>_final_sim_grid_year.csv  (62_extract_final_sim_yields.R)
# Outputs (under --out):
#   <Crop>_regional_regression_models.csv        R2 / adjR2 / p per scope and series (obs, sim)
#   <Crop>_regional_regression_coefficients.csv  standardised coefficients, cluster-robust SE/p, OBS-SIM difference test
#   <Crop>_regional_region_year_data.csv         the region-year table both models were fitted on
#   regional_regression_summary.csv              one row per crop
#   regional_regression_coefficients.png         obs vs sim coefficients with 95% CI (if ggplot2 is installed)

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
PKG_ROOT <- if (length(pos) >= 1) normalizePath(pos[1]) else normalizePath(file.path(this_dir, "..", "..", "hpc_pik"))
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
IND_DIR <- getarg("ind-dir", file.path(PKG_ROOT, "climate"))
SIM_DIR <- getarg("sim-dir", file.path(PKG_ROOT, "results_final", "sim_yields"))
OUT_DIR <- getarg("out", file.path(IND_DIR, "regional"))
OBS_FILE <- getarg("obs-file", "observations_dedup_detrended.csv")
TARGET <- getarg("target", "yield")
MIN_GRIDS <- as.integer(getarg("min-grids", "3"))
MIN_YEARS <- as.integer(getarg("min-years", "8"))
PRED_OVERRIDE <- getarg("predictors", NA)
if (!TARGET %in% c("yield", "yield_raw")) stop("--target must be yield or yield_raw")
dir.create(OUT_DIR, recursive = TRUE, showWarnings = FALSE)

Y0 <- 1979L; Y1 <- 2017L
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
OBS_CROP <- c(Maize = "Maize", Rice = "Rice", Cassava = "Cassava", PearlMillet = "Millet", Sorghum = "Sorghum")
PRED <- list(Maize = c("rain_total", "max_dry_spell", "tmean", "hot_days"),
             Sorghum = c("rain_total", "max_dry_spell", "rain_first30", "tmean"),
             PearlMillet = c("rain_total", "max_dry_spell", "rain_first30", "tmean"),
             Rice = c("rain_total", "max_dry_spell", "tmean", "hot_days", "srad_mean"),
             Cassava = c("rain_total", "max_dry_spell", "tmean", "srad_mean"))
if (!is.na(PRED_OVERRIDE)) { po <- strsplit(PRED_OVERRIDE, ",")[[1]]; PRED <- stats::setNames(rep(list(po), length(PRED)), names(PRED)) }
MIN_SCOPE_CELLS <- 60L   # a rainfall-zone / country fit needs at least this many region-year cells

flag_outliers <- function(df, val_col, grid_col = "GridID") {   # identical to hpc_common.R, copied so no package is needed
  v <- df[[val_col]]
  outlier <- !is.finite(v) | v <= 0 | v %in% c(-99, -999)
  iqr_flag <- function(y) {
    z <- y[is.finite(y)]
    if (length(z) < 8) return(rep(FALSE, length(y)))
    q <- stats::quantile(z, c(.25, .75), na.rm = TRUE); iqr <- q[2] - q[1]
    y < q[1] - 1.5 * iqr | y > q[2] + 1.5 * iqr
  }
  for (g in unique(df[[grid_col]][!outlier])) {
    i <- which(df[[grid_col]] == g & !outlier)
    outlier[i[iqr_flag(v[i])]] <- TRUE
  }
  df$outlier <- outlier; df
}

# cluster-robust OLS (CR1) with t reference on (clusters - 1) df
cr_fit <- function(y, X, cl) {
  X <- cbind(`(Intercept)` = 1, X)
  n <- nrow(X); k <- ncol(X)
  XtXi <- tryCatch(solve(crossprod(X)), error = function(e) NULL)
  if (is.null(XtXi)) return(NULL)
  b <- as.vector(XtXi %*% crossprod(X, y)); names(b) <- colnames(X)
  e <- as.vector(y - X %*% b)
  sc <- rowsum(X * e, cl)                                 # per-cluster score sums
  G <- nrow(sc)
  V <- XtXi %*% crossprod(sc) %*% XtXi * (G / (G - 1)) * ((n - 1) / (n - k))
  se <- sqrt(diag(V)); tv <- b / se
  list(b = b, se = se, p = 2 * stats::pt(-abs(tv), df = max(G - 1, 1)), V = V, resid = e, n = n, G = G,
       r2 = 1 - sum(e^2) / sum((y - mean(y))^2), k = k)
}

vif <- function(X) {
  if (ncol(X) < 2) return(stats::setNames(1, colnames(X)))
  vapply(seq_len(ncol(X)), function(j) { r2 <- summary(stats::lm(X[, j] ~ X[, -j, drop = FALSE]))$r.squared; 1 / (1 - r2) }, 0)
}

obs_all <- utils::read.csv(file.path(PKG_ROOT, "inputs", "obs", OBS_FILE), stringsAsFactors = FALSE)
if (!TARGET %in% names(obs_all)) stop(TARGET, " not in ", OBS_FILE)
adm <- utils::read.csv(file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
# a province is (country, admin-1): 9 admin-1 names (Centre, Eastern, Est, Nord, Northern, Plateau, Savanes, Sud-Ouest, Western) exist in several countries, so label those with the country to keep provinces distinct
adm$region <- ifelse(adm$region %in% adm$region[duplicated(unique(adm[, c("country_shp", "region")])$region) | adm$region %in% unique(adm[, c("country_shp", "region")])$region[duplicated(unique(adm[, c("country_shp", "region")])$region)]], paste0(adm$region, " (", adm$country_shp, ")"), adm$region)

fit_pair <- function(d, preds, scope) {
  # d: region-year cells with standardised predictors and anomalies yo (obs), ys (sim)
  d <- d[stats::complete.cases(d[, c("yo", "ys", preds)]), ]
  if (nrow(d) < 5 * length(preds) || length(unique(d$region)) < 5) return(NULL)
  X <- as.matrix(d[, preds, drop = FALSE]); cl <- d$region
  fo <- cr_fit(d$yo, X, cl); fs <- cr_fit(d$ys, X, cl)
  if (is.null(fo) || is.null(fs)) return(NULL)
  # stacked model for the coefficient difference (full interaction, clustered by region)
  Xs <- rbind(cbind(X, X * 0), cbind(X, X)); colnames(Xs) <- c(preds, paste0(preds, ":sim"))
  Xs <- cbind(Xs, sim = rep(c(0, 1), each = nrow(X)))
  st <- cr_fit(c(d$yo, d$ys), Xs, c(cl, cl))
  pj <- preds
  dif <- if (is.null(st)) rep(NA_real_, length(pj)) else st$b[paste0(pj, ":sim")]
  dif_p <- if (is.null(st)) rep(NA_real_, length(pj)) else st$p[paste0(pj, ":sim")]
  ht <- function(f) 1.96 * f$se[pj]
  fit_obs <- as.vector(cbind(1, X) %*% fo$b); fit_sim <- as.vector(cbind(1, X) %*% fs$b)
  nreg <- length(unique(cl))
  fstat <- function(f, y) { # joint F on the slopes with plain OLS (reference only)
    s <- summary(stats::lm(y ~ X)); fs_ <- s$fstatistic
    list(adj = s$adj.r.squared, p = stats::pf(fs_[1], fs_[2], fs_[3], lower.tail = FALSE)) }
  so <- fstat(fo, d$yo); ss <- fstat(fs, d$ys)
  list(
    models = data.frame(scope = scope, series = c("observed", "simulated"), n_cells = nrow(d), n_regions = nreg,
                        R2 = round(c(fo$r2, fs$r2), 4), adjR2 = round(c(so$adj, ss$adj), 4),
                        p_value = signif(c(so$p, ss$p), 3),
                        cor_obs_sim_anomaly = round(stats::cor(d$yo, d$ys), 3),
                        cor_obs_sim_climate_fit = round(stats::cor(fit_obs, fit_sim), 3), stringsAsFactors = FALSE),
    coef = data.frame(scope = scope, predictor = rep(pj, 2), series = rep(c("observed", "simulated"), each = length(pj)),
                      std_beta = round(c(fo$b[pj], fs$b[pj]), 4),
                      se_cluster = round(c(fo$se[pj], fs$se[pj]), 4),
                      ci95_lo = round(c(fo$b[pj] - ht(fo), fs$b[pj] - ht(fs)), 4),
                      ci95_hi = round(c(fo$b[pj] + ht(fo), fs$b[pj] + ht(fs)), 4),
                      p_cluster = signif(c(fo$p[pj], fs$p[pj]), 3),
                      sim_minus_obs = round(rep(dif, 2), 4), p_difference = signif(rep(dif_p, 2), 3),
                      stringsAsFactors = FALSE),
    data = d)
}

summary_rows <- list(); coef_all <- list()
for (crop in CROPS) {
  fi <- file.path(IND_DIR, sprintf("%s_climate_indicators.csv", crop))
  fs <- file.path(SIM_DIR, sprintf("%s_final_sim_grid_year.csv", crop))
  if (!file.exists(fi)) { message(sprintf("%-12s no %s - run 60_extract_climate_indicators.R first - skipping", crop, basename(fi))); next }
  if (!file.exists(fs)) { message(sprintf("%-12s no %s - run 62_extract_final_sim_yields.R on the cluster first - skipping", crop, basename(fs))); next }
  preds <- PRED[[crop]]
  ind <- utils::read.csv(fi, stringsAsFactors = FALSE)
  miss <- setdiff(preds, names(ind)); if (length(miss)) stop(crop, ": indicator column(s) missing: ", paste(miss, collapse = ", "))

  o <- obs_all[obs_all$Year >= Y0 & obs_all$Year <= Y1 & is.finite(obs_all[[TARGET]]) & obs_all$Crop == OBS_CROP[[crop]], ]
  o$v <- o[[TARGET]]; o <- flag_outliers(o, "v"); o <- o[!o$outlier, ]
  o <- stats::aggregate(v ~ GridID + Year, data = o, FUN = mean); names(o)[3] <- "yobs"      # several sources per grid-year -> mean

  s <- utils::read.csv(fs, stringsAsFactors = FALSE)
  s <- s[s$Year >= Y0 & s$Year <= Y1, ]
  s$v <- s$sim; s <- flag_outliers(s, "v"); s <- s[!s$outlier, ]
  s <- stats::aggregate(v ~ GridID + Year, data = s, FUN = mean); names(s)[3] <- "ysim"

  d <- merge(merge(o, s, by = c("GridID", "Year")), ind[, c("GridID", "Year", preds)], by = c("GridID", "Year"))
  d$region <- adm$region[match(d$GridID, adm$GridID)]; d$country <- adm$country_shp[match(d$GridID, adm$GridID)]
  d <- d[!is.na(d$region), ]
  message(sprintf("\n%s: %d matched grid-years (obs+sim+climate) in %d grids", crop, nrow(d), length(unique(d$GridID))))
  if (nrow(d) < 100) { message("  too few matched grid-years - skipping"); next }

  # region-year means over the matched grid cells
  agg <- stats::aggregate(d[, c("yobs", "ysim", preds)], by = list(region = d$region, country = d$country, Year = d$Year), FUN = mean)
  agg$ng <- as.vector(stats::aggregate(d$yobs, by = list(d$region, d$country, d$Year), FUN = length)$x)
  agg <- agg[agg$ng >= MIN_GRIDS, ]
  ny <- table(agg$region); agg <- agg[agg$region %in% names(ny)[ny >= MIN_YEARS], ]
  if (nrow(agg) < 100) { message(sprintf("  only %d region-year cells (>= %d grids, regions with >= %d years) - skipping", nrow(agg), MIN_GRIDS, MIN_YEARS)); next }

  # anomalies per province
  rm_o <- stats::ave(agg$yobs, agg$region, FUN = mean); rm_s <- stats::ave(agg$ysim, agg$region, FUN = mean)
  agg$region_mean_clim <- stats::ave(agg$rain_total, agg$region, FUN = mean)
  agg$yo <- agg$yobs / rm_o - 1; agg$ys <- agg$ysim / rm_s - 1
  for (p in preds) {
    agg[[p]] <- agg[[p]] - stats::ave(agg[[p]], agg$region, FUN = mean)
    sdp <- stats::sd(agg[[p]], na.rm = TRUE); agg[[p]] <- if (is.finite(sdp) && sdp > 0) agg[[p]] / sdp else NA_real_
  }
  agg <- agg[is.finite(agg$yo) & is.finite(agg$ys), ]
  zt <- stats::quantile(unique(agg[, c("region", "region_mean_clim")])$region_mean_clim, c(1 / 3, 2 / 3))
  agg$zone <- cut(agg$region_mean_clim, c(-Inf, zt, Inf), labels = c("dry", "mid", "wet"))

  vv <- tryCatch(stats::setNames(round(vif(as.matrix(agg[stats::complete.cases(agg[, preds]), preds])), 2), preds), error = function(e) NULL)
  models <- list(); coefs <- list(); dat <- NULL
  add <- function(x, keep = FALSE) if (!is.null(x)) { models[[length(models) + 1L]] <<- x$models; coefs[[length(coefs) + 1L]] <<- x$coef; if (keep) dat <<- x$data }
  fall <- fit_pair(agg, preds, "all"); add(fall, TRUE)
  if (is.null(fall)) { message("  could not fit the pooled models"); next }
  for (z in levels(agg$zone)) add(fit_pair(agg[agg$zone == z, ], preds, paste0("zone:", z)))
  for (cty in sort(unique(agg$country))) if (sum(agg$country == cty) >= MIN_SCOPE_CELLS) add(fit_pair(agg[agg$country == cty, ], preds, paste0("country:", cty)))
  models <- do.call(rbind, models); coefs <- do.call(rbind, coefs)
  utils::write.csv(models, file.path(OUT_DIR, sprintf("%s_regional_regression_models.csv", crop)), row.names = FALSE)
  utils::write.csv(coefs, file.path(OUT_DIR, sprintf("%s_regional_regression_coefficients.csv", crop)), row.names = FALSE)
  keepcols <- c("region", "country", "Year", "ng", "yobs", "ysim", "yo", "ys", preds, "zone")
  utils::write.csv(agg[, keepcols], file.path(OUT_DIR, sprintf("%s_regional_region_year_data.csv", crop)), row.names = FALSE)

  mo <- models[models$scope == "all" & models$series == "observed", ]; ms <- models[models$scope == "all" & models$series == "simulated", ]
  co <- coefs[coefs$scope == "all" & coefs$series == "observed", ]; cs <- coefs[coefs$scope == "all" & coefs$series == "simulated", ]
  agree <- sum(sign(co$std_beta) == sign(cs$std_beta))
  fmt <- function(k) paste(sprintf("%s %+.3f%s", k$predictor, k$std_beta, ifelse(k$p_cluster < 0.05, "*", "")), collapse = " | ")
  cat(sprintf("\n=== %s: %d region-year cells in %d provinces (>= %d grids, >= %d years each) ===\n", crop, mo$n_cells, mo$n_regions, MIN_GRIDS, MIN_YEARS))
  cat("  VIF: ", paste(sprintf("%s %.1f", names(vv), vv), collapse = " | "), "\n", sep = "")
  cat(sprintf("  OBSERVED  R2 %.3f (adj %.3f) | %s\n", mo$R2, mo$adjR2, fmt(co)))
  cat(sprintf("  SIMULATED R2 %.3f (adj %.3f) | %s\n", ms$R2, ms$adjR2, fmt(cs)))
  cat(sprintf("  (* cluster-robust p<0.05)  sign agreement %d/%d | corr(obs anomaly, sim anomaly) %.3f | corr(obs climate fit, sim climate fit) %.3f | coefficients that differ (p<0.05): %s\n",
              agree, nrow(co), mo$cor_obs_sim_anomaly, mo$cor_obs_sim_climate_fit,
              if (any(cs$p_difference < 0.05, na.rm = TRUE)) paste(cs$predictor[which(cs$p_difference < 0.05)], collapse = ", ") else "none"))
  zr <- models[startsWith(models$scope, "zone:"), c("scope", "series", "n_cells", "R2")]
  if (nrow(zr)) { cat("  by rainfall zone (R2 obs / sim): "); for (z in unique(zr$scope)) cat(sprintf("%s %.3f / %.3f   ", z, zr$R2[zr$scope == z & zr$series == "observed"], zr$R2[zr$scope == z & zr$series == "simulated"])); cat("\n") }

  summary_rows[[crop]] <- data.frame(crop = crop, predictors = paste(preds, collapse = "+"), region_year_cells = mo$n_cells, provinces = mo$n_regions,
    R2_observed = mo$R2, R2_simulated = ms$R2, adjR2_observed = mo$adjR2, adjR2_simulated = ms$adjR2,
    sign_agreement = sprintf("%d/%d", agree, nrow(co)), cor_obs_sim_anomaly = mo$cor_obs_sim_anomaly,
    cor_obs_sim_climate_fit = mo$cor_obs_sim_climate_fit,
    n_coef_differ_p05 = sum(cs$p_difference < 0.05, na.rm = TRUE), stringsAsFactors = FALSE)
  coef_all[[crop]] <- cbind(crop = crop, coefs[coefs$scope == "all", ])
}

if (length(summary_rows)) {
  sm <- do.call(rbind, summary_rows)
  utils::write.csv(sm, file.path(OUT_DIR, "regional_regression_summary.csv"), row.names = FALSE)
  cat("\n=== regional yield-vs-climate: observed vs simulated (target =", TARGET, ") ===\n"); print(sm[, setdiff(names(sm), "predictors")], row.names = FALSE)
  if (requireNamespace("ggplot2", quietly = TRUE)) {
    cd <- do.call(rbind, coef_all)
    cd$predictor <- factor(cd$predictor, levels = rev(unique(cd$predictor)))
    pl <- ggplot2::ggplot(cd, ggplot2::aes(x = std_beta, y = predictor, colour = series)) +
      ggplot2::geom_vline(xintercept = 0, colour = "grey60") +
      ggplot2::geom_pointrange(ggplot2::aes(xmin = ci95_lo, xmax = ci95_hi), position = ggplot2::position_dodge(width = 0.5), size = 0.35) +
      ggplot2::facet_wrap(~crop, scales = "free_y", ncol = 2) +
      ggplot2::scale_colour_manual(values = c(observed = "#1b6ca8", simulated = "#d95f02")) +
      ggplot2::labs(x = "Standardised coefficient (yield anomaly per 1 SD climate anomaly), 95% CI cluster-robust by province", y = NULL, colour = NULL,
                    title = "Yield response to climate: observed vs simulated (region-year level)") +
      ggplot2::theme_bw(base_family = "sans") + ggplot2::theme(legend.position = "bottom")
    ggplot2::ggsave(file.path(OUT_DIR, "regional_regression_coefficients.png"), pl, width = 10, height = 8, dpi = 200)
    cat("figure ->", file.path(OUT_DIR, "regional_regression_coefficients.png"), "\n")
  }
  cat("->", OUT_DIR, "\n")
} else cat("\nNothing fitted - need both climate indicators (60) and simulated yields (62).\n")
