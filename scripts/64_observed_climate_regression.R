# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/64_observed_climate_regression.R
# =============================================================================
# OBSERVED YIELD vs OBSERVED CLIMATE, region-year level (2026-10-06). Runs
# entirely on the local computer: it needs only the observations, the climate
# indicators from 60_extract_climate_indicators.R (which come from the W5E5
# weather files) and the grid-to-province lookup. No DSSAT output involved.
#
# Per crop, separately:
#   1. observed (detrended) yield, cleaned like the calibration (non-positive
#      and sentinel values and per-grid IQR outliers removed); where a grid-year
#      has several sources they are averaged;
#   2. joined to that grid-year's season climate (FAO sowing day + fixed season
#      length, harvest-year convention);
#   3. averaged to province-year over the matched grid cells (>= --min-grids
#      cells, provinces with >= --min-years years);
#   4. turned into anomalies: yield = y / province mean - 1; each predictor =
#      deviation from the province's own mean, divided by its overall SD, so a
#      coefficient is "relative yield change per 1 SD of wetter/hotter than
#      usual" and predictors are comparable;
#   5. OLS of the yield anomaly on the crop's predictors, standard errors
#      clustered by province.
# Predictors per crop come from docs/climate_predictor_literature_review.md:
#   Maize        rain_total  max_dry_spell  tmean  hot_days
#   Sorghum      rain_total  max_dry_spell  rain_first30  tmean
#   PearlMillet  rain_total  max_dry_spell  rain_first30  tmean
#   Rice         rain_total  max_dry_spell  tmean  hot_days  srad_mean
#   Cassava      rain_total  max_dry_spell  tmean  srad_mean
# Also reported: the 3-predictor core model (rain_total, max_dry_spell, tmean),
# drop-one R2 loss per predictor (which variable carries the signal), fits per
# observation SOURCE (a data-quality check: a climate link in one source and
# none in another points at the data), per rainfall zone (terciles of each
# province's mean season rainfall) and per country, and each effect converted
# to natural units (% yield per 100 mm rain, per 1 C, ...).
#
#   Rscript scripts/64_observed_climate_regression.R [PKG_ROOT] [crops]
#     [--ind-dir=<PKG_ROOT>/climate] [--out=<ind-dir>/observed_regression]
#     [--obs-file=observations_dedup_detrended.csv] [--target=yield|yield_raw]
#     [--min-grids=3] [--min-years=8] [--predictors=a,b,c]
#
# Outputs (under --out):
#   <Crop>_observed_regression_models.csv        R2 / adjR2 / p per scope and model (main, core3)
#   <Crop>_observed_regression_coefficients.csv  standardised + natural-unit effects, cluster SE/p, drop-one R2 loss
#   <Crop>_observed_region_year_data.csv         the province-year table the fits used
#   observed_regression_summary.csv              one row per crop
#   observed_regression_coefficients.png         coefficients with 95% CI, all crops

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
PKG_ROOT <- if (length(pos) >= 1) normalizePath(pos[1]) else normalizePath(file.path(this_dir, "..", "..", "hpc_pik"))
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
IND_DIR <- getarg("ind-dir", file.path(PKG_ROOT, "climate"))
OUT_DIR <- getarg("out", file.path(IND_DIR, "observed_regression"))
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
CORE <- c("rain_total", "max_dry_spell", "tmean")
# natural-unit step for reporting an effect: (label, size)
UNIT <- list(rain_total = c("100 mm", 100), max_dry_spell = c("1 day", 1), rain_first30 = c("10 mm", 10),
             tmean = c("1 C", 1), hot_days = c("10 days", 10), srad_mean = c("1 MJ m-2 d-1", 1))
MIN_SCOPE_CELLS <- 60L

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

cr_fit <- function(y, X, cl) {   # OLS with cluster-robust (CR1) standard errors, t on (clusters - 1) df
  X <- cbind(`(Intercept)` = 1, X)
  n <- nrow(X); k <- ncol(X)
  XtXi <- tryCatch(solve(crossprod(X)), error = function(e) NULL)
  if (is.null(XtXi)) return(NULL)
  b <- as.vector(XtXi %*% crossprod(X, y)); names(b) <- colnames(X)
  e <- as.vector(y - X %*% b)
  sc <- rowsum(X * e, cl); G <- nrow(sc)
  V <- XtXi %*% crossprod(sc) %*% XtXi * (G / (G - 1)) * ((n - 1) / (n - k))
  se <- sqrt(diag(V))
  list(b = b, se = se, p = 2 * stats::pt(-abs(b / se), df = max(G - 1, 1)), r2 = 1 - sum(e^2) / sum((y - mean(y))^2), n = n, G = G)
}
vif <- function(X) {
  if (ncol(X) < 2) return(stats::setNames(1, colnames(X)))
  stats::setNames(vapply(seq_len(ncol(X)), function(j) 1 / (1 - summary(stats::lm(X[, j] ~ X[, -j, drop = FALSE]))$r.squared), 0), colnames(X))
}

obs_all <- utils::read.csv(file.path(PKG_ROOT, "inputs", "obs", OBS_FILE), stringsAsFactors = FALSE)
if (!TARGET %in% names(obs_all)) stop(TARGET, " not in ", OBS_FILE)
adm <- utils::read.csv(file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
# a province is (country, admin-1): 9 admin-1 names (Centre, Eastern, Est, Nord, Northern, Plateau, Savanes, Sud-Ouest, Western) exist in several countries, so label those with the country to keep provinces distinct
adm$region <- ifelse(adm$region %in% adm$region[duplicated(unique(adm[, c("country_shp", "region")])$region) | adm$region %in% unique(adm[, c("country_shp", "region")])$region[duplicated(unique(adm[, c("country_shp", "region")])$region)]], paste0(adm$region, " (", adm$country_shp, ")"), adm$region)

# grid-year observations (GridID, Year, yobs) + indicators -> standardised province-year anomaly table
build_cells <- function(o, ind, preds) {
  d <- merge(o, ind[, c("GridID", "Year", preds)], by = c("GridID", "Year"))
  d$region <- adm$region[match(d$GridID, adm$GridID)]; d$country <- adm$country_shp[match(d$GridID, adm$GridID)]
  d <- d[!is.na(d$region), ]
  if (nrow(d) < 50) return(NULL)
  d$ng <- stats::ave(seq_len(nrow(d)), d$region, d$country, d$Year, FUN = length)
  agg <- stats::aggregate(d[, c("yobs", "ng", preds)], by = list(region = d$region, country = d$country, Year = d$Year), FUN = mean)
  agg <- agg[agg$ng >= MIN_GRIDS, ]
  ny <- table(agg$region); agg <- agg[agg$region %in% names(ny)[ny >= MIN_YEARS], ]
  if (nrow(agg) < 30) return(NULL)
  agg$region_rain <- stats::ave(agg$rain_total, agg$region, FUN = mean)
  agg$yo <- agg$yobs / stats::ave(agg$yobs, agg$region, FUN = mean) - 1
  sds <- stats::setNames(rep(NA_real_, length(preds)), preds)
  for (p in preds) {
    agg[[p]] <- agg[[p]] - stats::ave(agg[[p]], agg$region, FUN = mean)
    sds[p] <- stats::sd(agg[[p]], na.rm = TRUE)
    agg[[p]] <- if (is.finite(sds[p]) && sds[p] > 0) agg[[p]] / sds[p] else NA_real_
  }
  attr(agg, "sds") <- sds
  agg[is.finite(agg$yo), ]
}

fit_scope <- function(agg, preds, scope, sds, full = TRUE) {
  d <- agg[stats::complete.cases(agg[, c("yo", preds)]), ]
  if (nrow(d) < 5 * length(preds) || length(unique(d$region)) < 5) return(NULL)
  X <- as.matrix(d[, preds, drop = FALSE]); f <- cr_fit(d$yo, X, d$region)
  if (is.null(f)) return(NULL)
  pl <- summary(stats::lm(d$yo ~ X)); fs <- pl$fstatistic
  mod <- data.frame(scope = scope, model = if (identical(preds, CORE)) "core3" else "main", n_cells = nrow(d), n_regions = length(unique(d$region)),
                    R2 = round(f$r2, 4), adjR2 = round(pl$adj.r.squared, 4),
                    p_value = signif(stats::pf(fs[1], fs[2], fs[3], lower.tail = FALSE), 3), stringsAsFactors = FALSE)
  cf <- NULL
  if (full) {
    drop1 <- vapply(preds, function(p) { q <- setdiff(preds, p); if (!length(q)) return(f$r2); f$r2 - cr_fit(d$yo, as.matrix(d[, q, drop = FALSE]), d$region)$r2 }, 0)
    u <- vapply(preds, function(p) if (!is.null(UNIT[[p]])) UNIT[[p]][1] else "1 SD", "")
    uv <- vapply(preds, function(p) if (!is.null(UNIT[[p]])) as.numeric(UNIT[[p]][2]) else NA_real_, 0)
    cf <- data.frame(scope = scope, predictor = preds, std_beta = round(f$b[preds], 4), se_cluster = round(f$se[preds], 4),
                     ci95_lo = round(f$b[preds] - 1.96 * f$se[preds], 4), ci95_hi = round(f$b[preds] + 1.96 * f$se[preds], 4),
                     p_cluster = signif(f$p[preds], 3), drop_one_R2_loss = round(drop1, 4),
                     effect_pct_per_unit = round(100 * f$b[preds] / sds[preds] * uv, 2), unit = u, stringsAsFactors = FALSE)
    rownames(cf) <- NULL
  }
  list(models = mod, coef = cf, data = d)
}

summary_rows <- list(); coef_all <- list()
for (crop in CROPS) {
  fi <- file.path(IND_DIR, sprintf("%s_climate_indicators.csv", crop))
  if (!file.exists(fi)) { message(sprintf("%-12s no %s - run 60_extract_climate_indicators.R first - skipping", crop, basename(fi))); next }
  preds <- PRED[[crop]]
  ind <- utils::read.csv(fi, stringsAsFactors = FALSE)
  miss <- setdiff(preds, names(ind)); if (length(miss)) stop(crop, ": indicator column(s) missing: ", paste(miss, collapse = ", "))

  o <- obs_all[obs_all$Year >= Y0 & obs_all$Year <= Y1 & is.finite(obs_all[[TARGET]]) & obs_all$Crop == OBS_CROP[[crop]], ]
  o$v <- o[[TARGET]]; if (!"Source" %in% names(o)) o$Source <- "unknown"
  o <- flag_outliers(o, "v"); n_out <- sum(o$outlier); o <- o[!o$outlier, ]
  og <- stats::aggregate(v ~ GridID + Year, data = o, FUN = mean); names(og)[3] <- "yobs"   # sources averaged
  agg <- build_cells(og, ind, preds)
  if (is.null(agg)) { message(sprintf("%-12s too few province-years - skipping", crop)); next }
  sds <- attr(agg, "sds")
  message(sprintf("\n%s: %d observations kept (%d outliers dropped) -> %d province-year cells", crop, nrow(o), n_out, nrow(agg)))

  mods <- list(); cfs <- list()
  add <- function(x) if (!is.null(x)) { mods[[length(mods) + 1L]] <<- x$models; if (!is.null(x$coef)) cfs[[length(cfs) + 1L]] <<- x$coef }
  fall <- fit_scope(agg, preds, "all", sds); add(fall)
  if (is.null(fall)) { message("  could not fit"); next }
  if (!identical(preds, CORE)) add(fit_scope(agg, CORE, "all", sds, full = FALSE))
  # per source: rebuild the table from that source's own observations
  for (s in sort(unique(o$Source))) {
    os <- stats::aggregate(v ~ GridID + Year, data = o[o$Source == s, ], FUN = mean); names(os)[3] <- "yobs"
    a <- build_cells(os, ind, preds)
    if (!is.null(a) && nrow(a) >= MIN_SCOPE_CELLS) add(fit_scope(a, preds, paste0("source:", s), attr(a, "sds")))
  }
  zt <- stats::quantile(unique(agg[, c("region", "region_rain")])$region_rain, c(1 / 3, 2 / 3))
  agg$zone <- cut(agg$region_rain, c(-Inf, zt, Inf), labels = c("dry", "mid", "wet"))
  for (z in levels(agg$zone)) add(fit_scope(agg[agg$zone == z, ], preds, paste0("zone:", z), sds))
  for (cty in sort(unique(agg$country))) if (sum(agg$country == cty) >= MIN_SCOPE_CELLS) add(fit_scope(agg[agg$country == cty, ], preds, paste0("country:", cty), sds))
  models <- do.call(rbind, mods); coefs <- do.call(rbind, cfs)
  utils::write.csv(models, file.path(OUT_DIR, sprintf("%s_observed_regression_models.csv", crop)), row.names = FALSE)
  utils::write.csv(coefs, file.path(OUT_DIR, sprintf("%s_observed_regression_coefficients.csv", crop)), row.names = FALSE)
  utils::write.csv(agg[, c("region", "country", "Year", "ng", "yobs", "yo", preds, "zone")], file.path(OUT_DIR, sprintf("%s_observed_region_year_data.csv", crop)), row.names = FALSE)

  mm <- models[models$scope == "all" & models$model == "main", ]; mc <- models[models$scope == "all" & models$model == "core3", ]
  ca <- coefs[coefs$scope == "all", ]
  vv <- vif(as.matrix(agg[stats::complete.cases(agg[, preds]), preds]))
  cat(sprintf("\n=== %s: %d province-year cells in %d provinces (>= %d grids/cell, >= %d years/province) ===\n", crop, mm$n_cells, mm$n_regions, MIN_GRIDS, MIN_YEARS))
  cat(sprintf("  main model R2 %.3f (adj %.3f, p %s)%s | VIF max %.1f\n", mm$R2, mm$adjR2, format(mm$p_value),
              if (nrow(mc)) sprintf(" | core-3 model R2 %.3f", mc$R2) else "", max(vv)))
  cat("  predictor        std_beta   p(cluster)  R2 lost if dropped  effect on yield\n")
  for (i in seq_len(nrow(ca)))
    cat(sprintf("  %-15s %+8.3f   %9s   %17.4f   %+.1f%% per %s\n", ca$predictor[i], ca$std_beta[i], format(ca$p_cluster[i]),
                ca$drop_one_R2_loss[i], ca$effect_pct_per_unit[i], ca$unit[i]))
  sr <- models[startsWith(models$scope, "source:"), ]
  if (nrow(sr)) cat("  by source (R2): ", paste(sprintf("%s %.3f (n=%d)", sub("source:", "", sr$scope), sr$R2, sr$n_cells), collapse = " | "), "\n", sep = "")
  zr <- models[startsWith(models$scope, "zone:"), ]
  if (nrow(zr)) cat("  by rainfall zone (R2): ", paste(sprintf("%s %.3f", sub("zone:", "", zr$scope), zr$R2), collapse = " | "), "\n", sep = "")
  cr <- models[startsWith(models$scope, "country:"), ]
  if (nrow(cr)) cat(sprintf("  by country (n=%d): R2 median %.3f, range %.3f to %.3f\n", nrow(cr), stats::median(cr$R2), min(cr$R2), max(cr$R2)))

  top <- ca[which.max(ca$drop_one_R2_loss), ]
  summary_rows[[crop]] <- data.frame(crop = crop, predictors = paste(preds, collapse = "+"), province_year_cells = mm$n_cells, provinces = mm$n_regions,
    R2_main = mm$R2, adjR2_main = mm$adjR2, R2_core3 = if (nrow(mc)) mc$R2 else mm$R2, p_value = mm$p_value,
    strongest_predictor = top$predictor, strongest_std_beta = top$std_beta, strongest_p = top$p_cluster,
    n_predictors_p05 = sum(ca$p_cluster < 0.05), R2_source_min = if (nrow(sr)) min(sr$R2) else NA, R2_source_max = if (nrow(sr)) max(sr$R2) else NA,
    stringsAsFactors = FALSE)
  coef_all[[crop]] <- cbind(crop = crop, ca)
}

if (length(summary_rows)) {
  sm <- do.call(rbind, summary_rows)
  utils::write.csv(sm, file.path(OUT_DIR, "observed_regression_summary.csv"), row.names = FALSE)
  cat("\n=== observed yield vs observed climate, province-year anomalies (target =", TARGET, ") ===\n"); print(sm[, setdiff(names(sm), "predictors")], row.names = FALSE)
  if (requireNamespace("ggplot2", quietly = TRUE)) {
    cd <- do.call(rbind, coef_all); cd$predictor <- factor(cd$predictor, levels = rev(unique(cd$predictor)))
    cd$sig <- ifelse(cd$p_cluster < 0.05, "p < 0.05", "not significant")
    pl <- ggplot2::ggplot(cd, ggplot2::aes(x = std_beta, y = predictor, colour = sig)) +
      ggplot2::geom_vline(xintercept = 0, colour = "grey60") +
      ggplot2::geom_pointrange(ggplot2::aes(xmin = ci95_lo, xmax = ci95_hi), size = 0.35) +
      ggplot2::facet_wrap(~crop, scales = "free_y", ncol = 2) +
      ggplot2::scale_colour_manual(values = c("p < 0.05" = "#1b6ca8", "not significant" = "grey55")) +
      ggplot2::labs(x = "Standardised coefficient (relative yield change per 1 SD climate anomaly), 95% CI clustered by province", y = NULL, colour = NULL,
                    title = "Observed yield vs observed climate (province-year anomalies)") +
      ggplot2::theme_bw(base_family = "sans") + ggplot2::theme(legend.position = "bottom")
    ggplot2::ggsave(file.path(OUT_DIR, "observed_regression_coefficients.png"), pl, width = 10, height = 8, dpi = 200)
    cat("figure ->", file.path(OUT_DIR, "observed_regression_coefficients.png"), "\n")
  }
  cat("->", OUT_DIR, "\n")
} else cat("\nNothing fitted - run 60_extract_climate_indicators.R first.\n")
