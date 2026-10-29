# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/65_observation_quality_assessment.R
# =============================================================================
# FITNESS-FOR-PURPOSE ASSESSMENT OF THE OBSERVED YIELDS (2026-10-06). Local,
# observation-only: needs the observations, the climate indicators from
# 60_extract_climate_indicators.R and the grid-to-province lookup.
#
# Treatments are never mixed (see the report, section 2):
#   SPEC A  detrended yield (anomaly)  ~  detrended climate (anomaly)
#   SPEC B  raw (actual) yield         ~  actual climate
#             B0 = pooled, no province terms (does yield follow the climate GRADIENT?)
#             B1 = province effects + common year trend (does yield follow the
#                  year-to-year climate AFTER removing level and trend?)
#   Climate is detrended per grid cell exactly like the yield (linear trend,
#   series mean added back, series with < 4 distinct years left untouched).
# A province is (country, admin-1); the nine admin-1 names that exist in several
# countries are labelled "Name (Country)".
#
# Output (all under --out), per crop unless stated:
#   <Crop>_cells.csv                 province-year table (raw + detrended yield and climate)
#   <Crop>_province_metrics.csv      per province: coverage, integrity, interannual variability,
#                                    province fit (R2, p, FDR q), criteria and quality class
#   specA_coefficients.csv  specB_coefficients.csv  spec_comparison.csv   (all crops)
#   by_scope.csv                     Spec A R2 by source / rainfall zone / country
#   robustness.csv                   Spec A R2 under alternative choices
#   interannual_variability.csv      cross-province medians of yield and climate variability
#   variance_partition.csv           spatial / trend / interannual shares of raw yield variance
#   disaggregation.csv               share of anomaly variance that is a province-year effect
#   cross_source.csv                 agreement between sources on shared grid-years
#   integrity.csv                    records removed and why
#   quality_classes.csv              provinces per class and crop
#
#   Rscript scripts/65_observation_quality_assessment.R [PKG_ROOT] [crops]
#     [--ind-dir=<PKG_ROOT>/climate] [--out=<ind-dir>/quality_assessment]
#     [--min-grids=3] [--min-years=8] [--boot=500] [--seed=1]

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
PKG_ROOT <- if (length(pos) >= 1) normalizePath(pos[1]) else normalizePath(file.path(this_dir, "..", "..", "hpc_pik"))
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
IND_DIR <- getarg("ind-dir", file.path(PKG_ROOT, "climate"))
OUT_DIR <- getarg("out", file.path(IND_DIR, "quality_assessment"))
MIN_GRIDS <- as.integer(getarg("min-grids", "3"))
MIN_YEARS <- as.integer(getarg("min-years", "8"))
NBOOT <- as.integer(getarg("boot", "500"))
set.seed(as.integer(getarg("seed", "1")))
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
UNIT <- list(rain_total = c("100 mm", 100), max_dry_spell = c("1 day", 1), rain_first30 = c("10 mm", 10),
             tmean = c("1 C", 1), hot_days = c("10 days", 10), srad_mean = c("1 MJ m-2 d-1", 1))
# quality-class thresholds (proposed, reported in the paper's Methods)
Q_MIN_YEARS <- 15L; Q_MAX_OUTLIER <- 0.10; Q_MAX_CONST <- 0.10; Q_CV_RANGE <- c(0.10, 0.60); Q_FDR <- 0.10; PROV_FIT_MIN_YEARS <- 12L

# ---------------------------------------------------------------- helpers
sentinel_flag <- function(v) !is.finite(v) | v <= 0 | v %in% c(-99, -999)
flag_outliers <- function(df, val_col, grid_col = "GridID") {   # same rule as hpc_common.R
  v <- df[[val_col]]; sen <- sentinel_flag(v); outlier <- sen
  for (g in unique(df[[grid_col]][!sen])) {
    i <- which(df[[grid_col]] == g & !outlier); z <- v[i]
    if (length(z) < 8) next
    q <- stats::quantile(z, c(.25, .75), na.rm = TRUE); iqr <- q[2] - q[1]
    outlier[i[z < q[1] - 1.5 * iqr | z > q[2] + 1.5 * iqr]] <- TRUE
  }
  df$outlier <- outlier; df$sentinel <- sen; df
}
cr_fit <- function(y, X, cl) {   # OLS, cluster-robust CR1 variance, t on (clusters - 1) df
  X <- cbind(`(Intercept)` = 1, X); n <- nrow(X); k <- ncol(X)
  XtXi <- tryCatch(solve(crossprod(X)), error = function(e) NULL); if (is.null(XtXi)) return(NULL)
  b <- as.vector(XtXi %*% crossprod(X, y)); names(b) <- colnames(X)
  e <- as.vector(y - X %*% b); sc <- rowsum(X * e, cl); G <- nrow(sc)
  V <- XtXi %*% crossprod(sc) %*% XtXi * (G / (G - 1)) * ((n - 1) / (n - k)); dimnames(V) <- list(names(b), names(b))
  se <- sqrt(diag(V))
  list(b = b, se = se, V = V, p = 2 * stats::pt(-abs(b / se), df = max(G - 1, 1)), r2 = 1 - sum(e^2) / sum((y - mean(y))^2), rss = sum(e^2), n = n, G = G)
}
wald <- function(f, nm) {   # joint test that coefficients nm are zero, F reference (q, G - 1)
  b <- f$b[nm]; V <- f$V[nm, nm, drop = FALSE]; W <- as.numeric(t(b) %*% solve(V) %*% b); q <- length(nm)
  list(F = W / q, p = stats::pf(W / q, q, max(f$G - 1, 1), lower.tail = FALSE))
}
detrend_cols <- function(df, cols) {   # per grid, linear trend removed, mean kept; < 4 distinct years untouched (as in 48_detrend_observations.R)
  for (g in split(seq_len(nrow(df)), df$GridID)) {
    if (length(unique(df$Year[g])) < 4) next
    for (cc in cols) { x <- df[[cc]][g]; if (anyNA(x) || stats::sd(x) == 0) next; df[[cc]][g] <- stats::resid(stats::lm(x ~ df$Year[g])) + mean(x) }
  }
  df
}
lag1 <- function(yr, v) { o <- order(yr); yr <- yr[o]; v <- v[o]; i <- which(diff(yr) == 1); if (length(i) < 6) return(NA_real_); stats::cor(v[i], v[i + 1]) }

source(file.path(this_dir, "obs_prep_helpers.R"))
obs_all <- utils::read.csv(file.path(PKG_ROOT, "inputs", "obs", "observations_dedup_detrended.csv"), stringsAsFactors = FALSE)
comb_f <- file.path(PKG_ROOT, "inputs", "obs", "Combined_Country_harvst_spam_WA.csv")
if (!file.exists(comb_f)) comb_f <- file.path(dirname(PKG_ROOT), "Obs_data", "Combined_Country_harvst_spam_WA.csv")
comb <- utils::read.csv(comb_f, stringsAsFactors = FALSE)   # pre-deduplication, all sources
adm <- utils::read.csv(file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
u <- unique(adm[, c("country_shp", "region")]); dupn <- u$region[duplicated(u$region)]
adm$province <- ifelse(adm$region %in% dupn, paste0(adm$region, " (", adm$country_shp, ")"), adm$region)
prov_of <- function(g) adm$province[match(g, adm$GridID)]
ctry_of <- function(g) adm$country_shp[match(g, adm$GridID)]

# grid-year table (yd, yr = detrended / raw yield means) joined to climate; optionally detrend climate
grid_year <- function(o, ind, preds, detrend_climate = TRUE) {
  g <- stats::aggregate(cbind(yd = yield, yr = yield_raw) ~ GridID + Year, data = o, FUN = mean)
  d <- merge(g, ind[, c("GridID", "Year", preds)], by = c("GridID", "Year"))
  for (p in preds) d[[paste0(p, "_d")]] <- d[[p]]
  if (detrend_climate) d <- detrend_cols(d, paste0(preds, "_d"))
  d$province <- prov_of(d$GridID); d$country <- ctry_of(d$GridID)
  d[!is.na(d$province), ]
}
# province-year cells (means over the matched grid cells)
make_cells <- function(gy, preds, min_grids = MIN_GRIDS, min_years = MIN_YEARS) {
  if (nrow(gy) < 50) return(NULL)
  gy$ng <- stats::ave(seq_len(nrow(gy)), gy$province, gy$country, gy$Year, FUN = length)
  cols <- c("yd", "yr", "ng", preds, paste0(preds, "_d"))
  a <- stats::aggregate(gy[, cols], by = list(province = gy$province, country = gy$country, Year = gy$Year), FUN = mean)
  a <- a[a$ng >= min_grids, ]; ny <- table(a$province); a <- a[a$province %in% names(ny)[ny >= min_years], ]
  if (nrow(a) < 30) return(NULL)
  a$region_rain <- stats::ave(a$rain_total, a$province, FUN = mean)
  a[stats::complete.cases(a[, c("yd", "yr", preds, paste0(preds, "_d"))]), ]
}
# Spec A design: yield anomaly and standardised climate deviations
spec_a_data <- function(cells, preds, detrend = TRUE) {
  cc <- if (detrend) paste0(preds, "_d") else preds
  y <- cells$yd / stats::ave(cells$yd, cells$province) - 1
  X <- sapply(seq_along(preds), function(j) { x <- cells[[cc[j]]] - stats::ave(cells[[cc[j]]], cells$province); s <- stats::sd(x); if (is.finite(s) && s > 0) x / s else rep(NA_real_, length(x)) })
  colnames(X) <- preds; list(y = y, X = X, cl = cells$province)
}
fit_a <- function(cells, preds, detrend = TRUE) {
  d <- spec_a_data(cells, preds, detrend); ok <- stats::complete.cases(d$X) & is.finite(d$y)
  if (sum(ok) < 5 * length(preds) || length(unique(d$cl[ok])) < 5) return(NULL)
  f <- cr_fit(d$y[ok], d$X[ok, , drop = FALSE], d$cl[ok]); f$preds <- preds
  f$adj <- 1 - (1 - f$r2) * (f$n - 1) / (f$n - length(preds) - 1); f
}
r2_fast <- function(y, X) { f <- stats::lm.fit(cbind(1, X), y); 1 - sum(f$residuals^2) / sum((y - mean(y))^2) }

# ---------------------------------------------------------------- per crop
spA <- list(); spB <- list(); cmp <- list(); scope_all <- list(); rob_all <- list(); iav_all <- list(); vp_all <- list()
dis_all <- list(); xs_all <- list(); dsrc_all <- list(); dup_all <- list(); int_all <- list(); qc_all <- list()
for (crop in CROPS) {
  preds <- PRED[[crop]]
  fi <- file.path(IND_DIR, sprintf("%s_climate_indicators.csv", crop))
  if (!file.exists(fi)) { message(crop, ": no indicators, skipping"); next }
  ind <- utils::read.csv(fi, stringsAsFactors = FALSE)
  o0 <- obs_all[obs_all$Year >= Y0 & obs_all$Year <= Y1 & obs_all$Crop == OBS_CROP[[crop]] & !is.na(obs_all$yield_raw), ]
  po <- prep_obs(o0)   # raw zeros dropped BEFORE detrending, then re-detrended from the raw yield (obs_prep_helpers.R)
  o0 <- po$all; o <- po$kept
  o0$province <- prov_of(o0$GridID); o0$country <- ctry_of(o0$GridID); o$province <- prov_of(o$GridID); o$country <- ctry_of(o$GridID)
  message(sprintf("\n%s: %d records, %d removed (%d sentinel, %d outlier)", crop, nrow(o0), sum(o0$outlier), sum(o0$sentinel), sum(o0$outlier & !o0$sentinel)))
  # records the earlier screen (sentinel + Tukey fence on the already-detrended column) would have kept, and how many of those have a raw yield of zero or less
  old <- obs_all[obs_all$Year >= Y0 & obs_all$Year <= Y1 & obs_all$Crop == OBS_CROP[[crop]] & is.finite(obs_all$yield) & is.finite(obs_all$yield_raw), ]
  old <- flag_outliers(old, "yield"); old <- old[!old$outlier, ]
  old_zero <- mean(old$yield_raw <= 0)
  int_all[[crop]] <- data.frame(crop = crop, records = nrow(o0), old_screen_kept = nrow(old), old_screen_raw_zero_share = round(old_zero, 4),
                                sentinel = sum(o0$sentinel), iqr_outliers = sum(o0$outlier & !o0$sentinel),
                                kept = nrow(o), share_removed = round(mean(o0$outlier), 4), grids = length(unique(o$GridID)),
                                grid_years = nrow(unique(o[, c("GridID", "Year")])), year_min = min(o$Year), year_max = max(o$Year),
                                median_years_per_grid = stats::median(table(unique(o[, c("GridID", "Year")])$GridID)), stringsAsFactors = FALSE)

  gy <- grid_year(o, ind, preds, TRUE); cells <- make_cells(gy, preds)
  if (is.null(cells)) { message("  too few province-years"); next }
  utils::write.csv(cells, file.path(OUT_DIR, sprintf("%s_cells.csv", crop)), row.names = FALSE)
  zt <- stats::quantile(unique(cells[, c("province", "region_rain")])$region_rain, c(1 / 3, 2 / 3))
  cells$zone <- cut(cells$region_rain, c(-Inf, zt, Inf), labels = c("dry", "mid", "wet"))
  nprov <- length(unique(cells$province))
  message(sprintf("  %d province-year cells, %d provinces", nrow(cells), nprov))

  # ---- Spec A (both detrended) and its non-detrended-climate contrast
  fA <- fit_a(cells, preds, TRUE); fA0 <- fit_a(cells, preds, FALSE)
  dA <- spec_a_data(cells, preds, TRUE); ok <- stats::complete.cases(dA$X) & is.finite(dA$y)
  idx <- split(which(ok), dA$cl[ok]); pn <- names(idx)
  bs <- t(replicate(NBOOT, { ii <- unlist(idx[sample(pn, length(pn), replace = TRUE)], use.names = FALSE)
                             f <- stats::lm.fit(cbind(1, dA$X[ii, , drop = FALSE]), dA$y[ii])
                             c(r2 = 1 - sum(f$residuals^2) / sum((dA$y[ii] - mean(dA$y[ii]))^2), f$coefficients[-1]) }))
  colnames(bs) <- c("r2", preds)
  ci <- apply(bs, 2, stats::quantile, c(.025, .975), na.rm = TRUE)
  pr <- preds
  sp <- data.frame(crop = crop, predictor = pr, std_beta = round(fA$b[pr], 4), se_cluster = round(fA$se[pr], 4), p_cluster = signif(fA$p[pr], 3),
                   boot_lo = round(ci[1, pr], 4), boot_hi = round(ci[2, pr], 4), stringsAsFactors = FALSE)
  unit_l <- vapply(pr, function(p) UNIT[[p]][1], ""); unit_v <- vapply(pr, function(p) as.numeric(UNIT[[p]][2]), 0)
  sdx <- vapply(pr, function(p) { x <- cells[[paste0(p, "_d")]] - stats::ave(cells[[paste0(p, "_d")]], cells$province); stats::sd(x) }, 0)
  sp$effect_pct_per_unit <- round(100 * sp$std_beta / sdx * unit_v, 2); sp$unit <- unit_l
  dr1 <- vapply(pr, function(p) fA$r2 - cr_fit(dA$y[ok], dA$X[ok, setdiff(pr, p), drop = FALSE], dA$cl[ok])$r2, 0); sp$drop_one_R2_loss <- round(dr1, 4)
  spA[[crop]] <- sp
  fa_wald <- wald(fA, pr)

  # ---- Spec B0 (levels, pooled) and B1 (province effects + year trend)
  Xr <- as.matrix(cells[, preds, drop = FALSE]); yr <- cells$yr
  f0 <- cr_fit(yr, Xr, cells$province)
  dm <- function(x) x - stats::ave(x, cells$province)
  Xw <- sapply(preds, function(p) dm(cells[[p]])); colnames(Xw) <- preds; yw <- dm(yr); tw <- dm(cells$Year)
  f1 <- cr_fit(yw, cbind(Xw, trend = tw), cells$province); f1t <- cr_fit(yw, cbind(trend = tw), cells$province)
  tss <- sum((yr - mean(yr))^2)
  incr <- (f1t$rss - f1$rss) / tss; w1 <- wald(f1, preds)
  fe_trend_r2 <- 1 - f1t$rss / tss
  sb <- rbind(data.frame(crop = crop, spec = "B0", predictor = preds, beta = round(f0$b[preds], 3), se_cluster = round(f0$se[preds], 3), p_cluster = signif(f0$p[preds], 3), stringsAsFactors = FALSE),
              data.frame(crop = crop, spec = "B1", predictor = preds, beta = round(f1$b[preds], 3), se_cluster = round(f1$se[preds], 3), p_cluster = signif(f1$p[preds], 3), stringsAsFactors = FALSE))
  sb$unit <- rep(unit_l, 2); sb$effect_per_unit <- round(sb$beta * rep(unit_v, 2), 1); spB[[crop]] <- sb

  cmp[[crop]] <- data.frame(crop = crop, province_year_cells = nrow(cells), provinces = nprov, predictors = paste(preds, collapse = "+"),
    A_R2 = round(fA$r2, 4), A_adjR2 = round(fA$adj, 4), A_R2_boot_lo = round(ci[1, "r2"], 4), A_R2_boot_hi = round(ci[2, "r2"], 4),
    A_wald_F = round(fa_wald$F, 2), A_wald_p = signif(fa_wald$p, 3), A_R2_climate_not_detrended = round(fA0$r2, 4),
    B0_R2 = round(f0$r2, 4), B1_province_trend_R2 = round(fe_trend_r2, 4), B1_climate_increment_R2 = round(incr, 4),
    B1_wald_F = round(w1$F, 2), B1_wald_p = signif(w1$p, 3), stringsAsFactors = FALSE)

  # ---- Spec A by scope (source, zone, country)
  sc <- list()
  add_scope <- function(label, cl) { f <- if (!is.null(cl)) fit_a(cl, preds, TRUE) else NULL
    if (!is.null(f)) sc[[length(sc) + 1L]] <<- data.frame(crop = crop, scope = label, n_cells = f$n, n_provinces = f$G, R2 = round(f$r2, 4), stringsAsFactors = FALSE) }
  add_scope("all", cells)
  for (s in sort(unique(o$Source))) { cs <- make_cells(grid_year(o[o$Source == s, ], ind, preds, TRUE), preds); if (!is.null(cs) && nrow(cs) >= 60) add_scope(paste0("source:", s), cs) }
  for (z in levels(cells$zone)) add_scope(paste0("zone:", z), cells[cells$zone == z, ])
  for (cty in sort(unique(cells$country))) if (sum(cells$country == cty) >= 60) add_scope(paste0("country:", cty), cells[cells$country == cty, ])
  scope_all[[crop]] <- do.call(rbind, sc)

  # ---- robustness of Spec A R2
  rb <- list(); radd <- function(lab, f) if (!is.null(f)) rb[[length(rb) + 1L]] <<- data.frame(crop = crop, variant = lab, n_cells = f$n, n_provinces = f$G, R2 = round(f$r2, 4), stringsAsFactors = FALSE)
  radd("baseline", fA)
  radd(sprintf("min %d grids per cell", 5L), { cc <- make_cells(gy, preds, 5L, MIN_YEARS); if (is.null(cc)) NULL else fit_a(cc, preds, TRUE) })
  radd("min 12 years per province", { cc <- make_cells(gy, preds, MIN_GRIDS, 12L); if (is.null(cc)) NULL else fit_a(cc, preds, TRUE) })
  radd("climate not detrended", fA0)
  radd("core predictors only (rain, dry spell, temperature)", fit_a(cells, c("rain_total", "max_dry_spell", "tmean"), TRUE))
  loco <- vapply(unique(cells$country), function(cty) { f <- fit_a(cells[cells$country != cty, ], preds, TRUE); if (is.null(f)) NA_real_ else f$r2 }, 0)
  rb[[length(rb) + 1L]] <- data.frame(crop = crop, variant = sprintf("leave-one-country-out (min / max over %d)", sum(is.finite(loco))), n_cells = NA, n_provinces = NA,
                                      R2 = NA, stringsAsFactors = FALSE); rb[[length(rb)]]$R2_min <- round(min(loco, na.rm = TRUE), 4); rb[[length(rb)]]$R2_max <- round(max(loco, na.rm = TRUE), 4)
  rob_all[[crop]] <- do.call(rbind, lapply(rb, function(x) { if (is.null(x$R2_min)) { x$R2_min <- NA; x$R2_max <- NA }; x }))

  # ---- interannual variability (province level, from province-year cells)
  yo_prov <- cells$yd / stats::ave(cells$yd, cells$province) - 1
  pv <- do.call(rbind, lapply(split(seq_len(nrow(cells)), cells$province), function(i) {
    z <- cells[i, ]
    data.frame(province = z$province[1], country = z$country[1], n_years = nrow(z), mean_cells = round(mean(z$ng), 1),
               mean_yield = round(mean(z$yr)), cv_raw = stats::sd(z$yr) / mean(z$yr), cv_detrended = stats::sd(z$yd) / mean(z$yd),
               sd_anomaly = stats::sd(z$yd / mean(z$yd) - 1), lag1 = lag1(z$Year, z$yd),
               rain_cv = stats::sd(z$rain_total) / mean(z$rain_total), rain_mean = mean(z$rain_total),
               dryspell_sd = stats::sd(z$max_dry_spell), tmean_sd = stats::sd(z$tmean), stringsAsFactors = FALSE)
  }))
  # province fit: yield anomaly on detrended rain and temperature
  pf <- do.call(rbind, lapply(split(seq_len(nrow(cells)), cells$province), function(i) {
    z <- cells[i, ]
    if (nrow(z) < PROV_FIT_MIN_YEARS) return(data.frame(province = z$province[1], fit_n = nrow(z), fit_R2 = NA, fit_p = NA, rain_sign = NA))
    ya <- z$yd / mean(z$yd) - 1; m <- stats::lm(ya ~ rain_total_d + tmean_d, data = z); s <- summary(m); fs <- s$fstatistic
    data.frame(province = z$province[1], fit_n = nrow(z), fit_R2 = s$r.squared, fit_p = stats::pf(fs[1], fs[2], fs[3], lower.tail = FALSE),
               rain_sign = sign(stats::coef(m)["rain_total_d"]), stringsAsFactors = FALSE)
  }))
  pf$fit_q <- NA_real_; pf$fit_q[!is.na(pf$fit_p)] <- stats::p.adjust(pf$fit_p[!is.na(pf$fit_p)], "BH")
  # integrity per province from the raw record table, near-constant grids from kept data
  integ <- do.call(rbind, lapply(split(o0, o0$province), function(z) data.frame(province = z$province[1], records = nrow(z), outlier_share = mean(z$outlier))))
  gcv <- do.call(rbind, lapply(split(o, o$GridID), function(z) data.frame(GridID = z$GridID[1], province = z$province[1], n = nrow(z), cv = if (nrow(z) >= 8) stats::sd(z$yield_raw) / mean(z$yield_raw) else NA_real_)))
  nc <- do.call(rbind, lapply(split(gcv[is.finite(gcv$cv), ], gcv$province[is.finite(gcv$cv)]), function(z) data.frame(province = z$province[1], const_share = mean(z$cv < 0.05))))
  pm <- Reduce(function(a, b) merge(a, b, by = "province", all.x = TRUE), list(pv, pf, integ, nc))
  pm$const_share[is.na(pm$const_share)] <- 0
  pm$c1_years <- pm$n_years >= Q_MIN_YEARS
  pm$c2_integrity <- pm$outlier_share <= Q_MAX_OUTLIER & pm$const_share <= Q_MAX_CONST
  pm$c3_variability <- pm$cv_detrended >= Q_CV_RANGE[1] & pm$cv_detrended <= Q_CV_RANGE[2]
  pm$c4_climate <- !is.na(pm$fit_q) & pm$fit_q < Q_FDR
  pm$quality <- ifelse(pm$c1_years & pm$c2_integrity & pm$c3_variability & pm$c4_climate, "high",
                ifelse(pm$c1_years & pm$c2_integrity & (pm$c3_variability | pm$c4_climate), "medium", "low"))
  pm$crop <- crop
  utils::write.csv(pm, file.path(OUT_DIR, sprintf("%s_province_metrics.csv", crop)), row.names = FALSE)
  qc_all[[crop]] <- data.frame(crop = crop, provinces = nrow(pm), high = sum(pm$quality == "high"), medium = sum(pm$quality == "medium"), low = sum(pm$quality == "low"),
    pass_years = sum(pm$c1_years), pass_integrity = sum(pm$c2_integrity), pass_variability = sum(pm$c3_variability), pass_climate = sum(pm$c4_climate),
    fit_tested = sum(!is.na(pm$fit_q)), fit_p05_raw = sum(pm$fit_p < 0.05, na.rm = TRUE), fit_q10 = sum(pm$fit_q < Q_FDR, na.rm = TRUE), stringsAsFactors = FALSE)

  q <- function(x) stats::median(x, na.rm = TRUE)
  iav_all[[crop]] <- data.frame(crop = crop, provinces = nrow(pm), median_n_years = q(pm$n_years),
    yield_cv_raw = round(q(pm$cv_raw), 3), yield_cv_detrended = round(q(pm$cv_detrended), 3),
    yield_cv_detrended_q25 = round(stats::quantile(pm$cv_detrended, .25), 3), yield_cv_detrended_q75 = round(stats::quantile(pm$cv_detrended, .75), 3),
    yield_anomaly_sd = round(q(pm$sd_anomaly), 3), lag1_autocorr = round(q(pm$lag1), 3),
    rain_cv = round(q(pm$rain_cv), 3), tmean_sd_C = round(q(pm$tmean_sd), 2), dryspell_sd_days = round(q(pm$dryspell_sd), 1),
    ratio_yield_cv_to_rain_cv = round(q(pm$cv_detrended) / q(pm$rain_cv), 2), stringsAsFactors = FALSE)

  # ---- variance partition of raw yield (province-year): spatial / province trend / interannual
  gm <- mean(cells$yr); pmn <- stats::ave(cells$yr, cells$province)
  ss_tot <- sum((cells$yr - gm)^2); ss_sp <- sum((pmn - gm)^2)
  rss_tr <- sum(unlist(lapply(split(seq_len(nrow(cells)), cells$province), function(i) { z <- cells[i, ]; if (nrow(z) < 4) sum((z$yr - mean(z$yr))^2) else sum(stats::resid(stats::lm(yr ~ Year, z))^2) })))
  vp_all[[crop]] <- data.frame(crop = crop, spatial = round(ss_sp / ss_tot, 4), trend = round((ss_tot - ss_sp - rss_tr) / ss_tot, 4), interannual = round(rss_tr / ss_tot, 4), stringsAsFactors = FALSE)

  # ---- disaggregation: share of the grid anomaly variance that is a province-year effect, and identical-value groups
  gg <- gy[ave(seq_len(nrow(gy)), gy$GridID, FUN = length) >= MIN_YEARS, ]
  gg$ya <- gg$yd / stats::ave(gg$yd, gg$GridID) - 1
  dis <- function(d) { d$py <- paste(d$province, d$Year); n <- stats::ave(d$ya, d$py, FUN = length); d <- d[n >= 2, ]
    if (nrow(d) < 50) return(c(NA, NA)); c(1 - sum((d$ya - stats::ave(d$ya, d$py))^2) / sum((d$ya - mean(d$ya))^2), nrow(d)) }
  dd <- dis(gg)
  o$py <- paste(o$province, o$Year, o$Source)
  same <- function(v) diff(range(v)) < 1e-6 * max(1, mean(abs(v)))
  grp <- split(o$yield_raw, o$py); grp <- grp[lengths(grp) >= 2]
  ident <- mean(vapply(grp, same, TRUE))
  dsrc <- do.call(rbind, lapply(sort(unique(o$Source)), function(s) { g2 <- split(o$yield_raw[o$Source == s], o$py[o$Source == s]); g2 <- g2[lengths(g2) >= 2]
    if (length(g2) < 20) return(NULL); data.frame(crop = crop, source = s, groups = length(g2), identical_share = round(mean(vapply(g2, same, TRUE)), 3)) }))
  dis_all[[crop]] <- data.frame(crop = crop, province_year_share_of_anomaly_variance = round(dd[1], 3), grid_years_used = dd[2],
                                share_province_year_groups_identical = round(ident, 3), stringsAsFactors = FALSE)
  dsrc_all[[crop]] <- dsrc

  # ---- cross-source agreement on shared grid-years, from the PRE-deduplication combined file
  # (the dedup file keeps one source per grid-year, so overlaps only exist before it)
  ca <- comb[comb$Crop == OBS_CROP[[crop]] & comb$Year >= Y0 & comb$Year <= Y1 & is.finite(comb$yield) & comb$yield > 0, ]
  ca$key <- paste(ca$GridID, ca$Year)
  nsrc <- stats::ave(match(ca$Source, unique(ca$Source)), ca$key, FUN = function(v) length(unique(v)))
  within_dup <- mean(duplicated(paste(ca$key, ca$Source)) | duplicated(paste(ca$key, ca$Source), fromLast = TRUE))
  src <- sort(unique(ca$Source)); gs <- lapply(src, function(s) stats::aggregate(yield ~ GridID + Year, data = ca[ca$Source == s, ], FUN = mean))
  names(gs) <- src; xr <- list()
  for (i in seq_along(src)) for (j in seq_along(src)) if (i < j) {
    m <- merge(gs[[i]], gs[[j]], by = c("GridID", "Year")); if (nrow(m) < 30) next
    xr[[length(xr) + 1L]] <- data.frame(crop = crop, source_a = src[i], source_b = src[j], shared_grid_years = nrow(m), grids = length(unique(m$GridID)),
      pearson_r = round(stats::cor(m$yield.x, m$yield.y), 3), mean_ratio_a_to_b = round(mean(m$yield.x) / mean(m$yield.y), 3),
      rmsd_kg_ha = round(sqrt(mean((m$yield.x - m$yield.y)^2))),
      rmsd_pct_of_mean = round(100 * sqrt(mean((m$yield.x - m$yield.y)^2)) / mean((m$yield.x + m$yield.y) / 2), 1),
      identical_share = round(mean(abs(m$yield.x - m$yield.y) < 1e-6), 3), stringsAsFactors = FALSE) }
  if (length(xr)) xs_all[[crop]] <- do.call(rbind, xr)
  dup_all[[crop]] <- data.frame(crop = crop, grid_years = length(unique(ca$key)), share_with_multiple_sources = round(mean(nsrc > 1), 3),
                                share_in_repeated_source_records = round(within_dup, 3))

  cat(sprintf("\n=== %s: A R2 %.3f [boot %.3f-%.3f] | A (climate not detrended) %.3f | B0 %.3f | B1 climate increment %.3f (Wald p %s) ===\n",
              crop, fA$r2, ci[1, "r2"], ci[2, "r2"], fA0$r2, f0$r2, incr, format(signif(w1$p, 3))))
  cat(sprintf("    yield CV raw %.3f, detrended %.3f | rain CV %.3f | quality: %d high, %d medium, %d low of %d provinces\n",
              q(pm$cv_raw), q(pm$cv_detrended), q(pm$rain_cv), sum(pm$quality == "high"), sum(pm$quality == "medium"), sum(pm$quality == "low"), nrow(pm)))
}
bind <- function(l) { l <- Filter(Negate(is.null), l); if (!length(l)) NULL else do.call(rbind, lapply(l, function(x) { rownames(x) <- NULL; x })) }
wr <- function(x, f) if (!is.null(x)) utils::write.csv(x, file.path(OUT_DIR, f), row.names = FALSE)
wr(bind(spA), "specA_coefficients.csv"); wr(bind(spB), "specB_coefficients.csv"); wr(bind(cmp), "spec_comparison.csv")
wr(bind(scope_all), "by_scope.csv"); wr(bind(rob_all), "robustness.csv"); wr(bind(iav_all), "interannual_variability.csv")
wr(bind(vp_all), "variance_partition.csv"); wr(bind(dis_all), "disaggregation.csv"); wr(bind(xs_all), "cross_source.csv")
wr(bind(dsrc_all), "disaggregation_by_source.csv"); wr(bind(dup_all), "duplicates.csv"); wr(bind(int_all), "integrity.csv"); wr(bind(qc_all), "quality_classes.csv")
cat("\n->", OUT_DIR, "\n")
