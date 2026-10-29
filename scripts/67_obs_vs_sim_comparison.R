# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/67_obs_vs_sim_comparison.R
# =============================================================================
# OBSERVED vs SIMULATED YIELD AGAINST CLIMATE (2026-10-06). Local. Same treatment
# of both series, on the same province-year cells (grid-years that have an
# observation, a simulation and climate indicators):
#   Spec A   detrended yield anomaly ~ detrended climate anomalies
#   Spec B0  actual yield ~ actual climate (pooled)
#   Spec B1  actual yield ~ actual climate + province effects + common year trend
# Simulated yields are those of the per-province best run written by
# hpc_rasterize_best.R --by=region (results/rasters_region/<Crop>/<Crop>_grid_year.csv).
# The simulation is cleaned with the same rule as the observations (sentinel, zero,
# per-grid Tukey fence); the variant "zeros kept" keeps simulated crop failures.
# A province is (country, admin-1); duplicated admin-1 names carry the country.
#
#   Rscript scripts/67_obs_vs_sim_comparison.R [PKG_ROOT] [crops]
#     [--ind-dir=<PKG_ROOT>/climate] [--sim-dir=<PKG_ROOT>/results/rasters_region]
#     [--out=<ind-dir>/obs_vs_sim] [--min-grids=3] [--min-years=8] [--boot=1000] [--seed=1]

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
PKG_ROOT <- if (length(pos) >= 1) normalizePath(pos[1]) else normalizePath(file.path(this_dir, "..", "..", "hpc_pik"))
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
IND_DIR <- getarg("ind-dir", file.path(PKG_ROOT, "climate"))
SIM_DIR <- getarg("sim-dir", file.path(PKG_ROOT, "results", "rasters_region"))
OUT_DIR <- getarg("out", file.path(IND_DIR, "obs_vs_sim"))
MIN_GRIDS <- as.integer(getarg("min-grids", "3")); MIN_YEARS <- as.integer(getarg("min-years", "8"))
NBOOT <- as.integer(getarg("boot", "1000")); set.seed(as.integer(getarg("seed", "1")))
dir.create(OUT_DIR, recursive = TRUE, showWarnings = FALSE)

Y0 <- 1979L; Y1 <- 2017L
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum"); if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
OBS_CROP <- c(Maize = "Maize", Rice = "Rice", Cassava = "Cassava", PearlMillet = "Millet", Sorghum = "Sorghum")
PRED <- list(Maize = c("rain_total", "max_dry_spell", "tmean", "hot_days"),
             Sorghum = c("rain_total", "max_dry_spell", "rain_first30", "tmean"),
             PearlMillet = c("rain_total", "max_dry_spell", "rain_first30", "tmean"),
             Rice = c("rain_total", "max_dry_spell", "tmean", "hot_days", "srad_mean"),
             Cassava = c("rain_total", "max_dry_spell", "tmean", "srad_mean"))
UNIT <- list(rain_total = c("100 mm", 100), max_dry_spell = c("1 day", 1), rain_first30 = c("10 mm", 10),
             tmean = c("1 C", 1), hot_days = c("10 days", 10), srad_mean = c("1 MJ m-2 d-1", 1))

sentinel_flag <- function(v) !is.finite(v) | v <= 0 | v %in% c(-99, -999)
flag_outliers <- function(df, val_col, grid_col = "GridID", keep_zero = FALSE) {   # same rule as hpc_common.R
  v <- df[[val_col]]; sen <- if (keep_zero) (!is.finite(v) | v %in% c(-99, -999)) else sentinel_flag(v); outlier <- sen
  if (!keep_zero) for (g in unique(df[[grid_col]][!sen])) {
    i <- which(df[[grid_col]] == g & !outlier); z <- v[i]
    if (length(z) < 8) next
    q <- stats::quantile(z, c(.25, .75), na.rm = TRUE); iqr <- q[2] - q[1]
    outlier[i[z < q[1] - 1.5 * iqr | z > q[2] + 1.5 * iqr]] <- TRUE
  }
  df$outlier <- outlier; df
}
cr_fit <- function(y, X, cl) {
  X <- cbind(`(Intercept)` = 1, X); n <- nrow(X); k <- ncol(X)
  XtXi <- tryCatch(solve(crossprod(X)), error = function(e) NULL); if (is.null(XtXi)) return(NULL)
  b <- as.vector(XtXi %*% crossprod(X, y)); names(b) <- colnames(X)
  e <- as.vector(y - X %*% b); sc <- rowsum(X * e, cl); G <- nrow(sc)
  V <- XtXi %*% crossprod(sc) %*% XtXi * (G / (G - 1)) * ((n - 1) / (n - k)); dimnames(V) <- list(names(b), names(b)); se <- sqrt(diag(V))
  list(b = b, se = se, V = V, p = 2 * stats::pt(-abs(b / se), df = max(G - 1, 1)), r2 = 1 - sum(e^2) / sum((y - mean(y))^2), rss = sum(e^2), n = n, G = G)
}
wald <- function(f, nm) { b <- f$b[nm]; V <- f$V[nm, nm, drop = FALSE]; W <- as.numeric(t(b) %*% solve(V) %*% b); q <- length(nm); list(F = W / q, p = stats::pf(W / q, q, max(f$G - 1, 1), lower.tail = FALSE)) }
detrend_cols <- function(df, cols) {
  for (g in split(seq_len(nrow(df)), df$GridID)) {
    if (length(unique(df$Year[g])) < 4) next
    for (cc in cols) { x <- df[[cc]][g]; if (anyNA(x) || stats::sd(x) == 0) next; df[[cc]][g] <- stats::resid(stats::lm(x ~ df$Year[g])) + mean(x) }
  }
  df
}
lag1 <- function(yr, v) { o <- order(yr); yr <- yr[o]; v <- v[o]; i <- which(diff(yr) == 1); if (length(i) < 6) return(NA_real_); stats::cor(v[i], v[i + 1]) }
qs <- function(x) c(n = length(x), mean = mean(x), sd = stats::sd(x), min = min(x), p05 = unname(stats::quantile(x, .05)), p25 = unname(stats::quantile(x, .25)),
                    median = stats::median(x), p75 = unname(stats::quantile(x, .75)), p95 = unname(stats::quantile(x, .95)), max = max(x))

source(file.path(this_dir, "obs_prep_helpers.R"))
obs_all <- utils::read.csv(file.path(PKG_ROOT, "inputs", "obs", "observations_dedup_detrended.csv"), stringsAsFactors = FALSE)
adm <- utils::read.csv(file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
u <- unique(adm[, c("country_shp", "region")]); dupn <- u$region[duplicated(u$region)]
adm$province <- ifelse(adm$region %in% dupn, paste0(adm$region, " (", adm$country_shp, ")"), adm$region)
prov_of <- function(g) adm$province[match(g, adm$GridID)]; ctry_of <- function(g) adm$country_shp[match(g, adm$GridID)]

# simulated grid-year series with raw (sr) and detrended (sdt) yield
sim_series <- function(sm, keep_zero = FALSE) {
  sm$v <- sm$sim; sm <- flag_outliers(sm, "v", keep_zero = keep_zero); sm <- sm[!sm$outlier, c("GridID", "Year", "sim")]
  s <- stats::aggregate(sim ~ GridID + Year, data = sm, FUN = mean); names(s)[3] <- "sr"; s$sdt <- s$sr
  detrend_cols(s, "sdt")
}
build_cells <- function(og, s, ind, preds) {
  d <- merge(merge(og, s, by = c("GridID", "Year")), ind[, c("GridID", "Year", preds)], by = c("GridID", "Year"))
  for (p in preds) d[[paste0(p, "_d")]] <- d[[p]]
  d <- detrend_cols(d, paste0(preds, "_d"))
  d$province <- prov_of(d$GridID); d$country <- ctry_of(d$GridID); d <- d[!is.na(d$province), ]
  if (nrow(d) < 50) return(NULL)
  d$ng <- stats::ave(seq_len(nrow(d)), d$province, d$country, d$Year, FUN = length)
  a <- stats::aggregate(d[, c("yd", "yr", "sdt", "sr", "ng", preds, paste0(preds, "_d"))], by = list(province = d$province, country = d$country, Year = d$Year), FUN = mean)
  a <- a[a$ng >= MIN_GRIDS, ]; ny <- table(a$province); a <- a[a$province %in% names(ny)[ny >= MIN_YEARS], ]
  a$region_rain <- stats::ave(a$rain_total, a$province, FUN = mean)
  a[stats::complete.cases(a[, c("yd", "yr", "sdt", "sr", preds, paste0(preds, "_d"))]), ]
}
# design matrices for both series
design <- function(cells, preds) {
  Xz <- sapply(preds, function(p) { x <- cells[[paste0(p, "_d")]] - stats::ave(cells[[paste0(p, "_d")]], cells$province); x / stats::sd(x) }); colnames(Xz) <- preds
  dm <- function(x) x - stats::ave(x, cells$province)
  Xw <- sapply(preds, function(p) dm(cells[[p]])); colnames(Xw) <- preds
  list(Xz = Xz, Xr = as.matrix(cells[, preds, drop = FALSE]), Xw = Xw, tw = dm(cells$Year),
       yA = list(obs = cells$yd / stats::ave(cells$yd, cells$province) - 1, sim = cells$sdt / stats::ave(cells$sdt, cells$province) - 1),
       yr = list(obs = cells$yr, sim = cells$sr), yw = list(obs = dm(cells$yr), sim = dm(cells$sr)), cl = cells$province)
}
r2fast <- function(y, X) { f <- stats::lm.fit(cbind(1, X), y); 1 - sum(f$residuals^2) / sum((y - mean(y))^2) }
rss_fast <- function(y, X) sum(stats::lm.fit(cbind(1, X), y)$residuals^2)
stats_for <- function(D, ii) {   # A R2, B0 R2, B1 increment for obs and sim on row index ii
  out <- c()
  for (s in c("obs", "sim")) {
    a <- r2fast(D$yA[[s]][ii], D$Xz[ii, , drop = FALSE]); b0 <- r2fast(D$yr[[s]][ii], D$Xr[ii, , drop = FALSE])
    yw <- D$yw[[s]][ii]; r0 <- rss_fast(yw, cbind(D$tw[ii])); r1 <- rss_fast(yw, cbind(D$Xw[ii, , drop = FALSE], D$tw[ii])); tss <- sum((D$yr[[s]][ii] - mean(D$yr[[s]][ii]))^2)
    out <- c(out, stats::setNames(c(a, b0, (r0 - r1) / tss), paste0(c("A", "B0", "B1inc"), "_", s)))
  }
  out
}

res <- list(); coefs <- list(); ranges <- list(); agree <- list(); provs <- list(); zones <- list(); robust <- list(); intr <- list()
for (crop in CROPS) {
  preds <- PRED[[crop]]
  fi <- file.path(IND_DIR, sprintf("%s_climate_indicators.csv", crop)); fs <- file.path(SIM_DIR, crop, sprintf("%s_grid_year.csv", crop))
  if (!file.exists(fi) || !file.exists(fs)) { message(crop, ": missing indicators or simulated grid-year file, skipping"); next }
  ind <- utils::read.csv(fi, stringsAsFactors = FALSE); sm <- utils::read.csv(fs, stringsAsFactors = FALSE); sm <- sm[sm$Year >= Y0 & sm$Year <= Y1, c("GridID", "Year", "sim")]
  o <- obs_all[obs_all$Year >= Y0 & obs_all$Year <= Y1 & obs_all$Crop == OBS_CROP[[crop]] & !is.na(obs_all$yield_raw), ]
  o <- prep_obs(o)$kept   # raw zeros dropped BEFORE detrending, then re-detrended from the raw yield
  og <- stats::aggregate(cbind(yd = yield, yr = yield_raw) ~ GridID + Year, data = o, FUN = mean)
  s <- sim_series(sm); s_kz <- sim_series(sm, keep_zero = TRUE)
  cells <- build_cells(og, s, ind, preds); cells_kz <- build_cells(og, s_kz, ind, preds)
  if (is.null(cells)) { message(crop, ": too few matched cells"); next }
  nprov <- length(unique(cells$province)); message(sprintf("%s: %d province-year cells, %d provinces (sim %d grid-years kept of %d)", crop, nrow(cells), nprov, nrow(s), nrow(sm)))
  D <- design(cells, preds); n <- nrow(cells)

  # ---- explained variance, bootstrap, differences
  pt <- stats_for(D, seq_len(n)); idx <- split(seq_len(n), cells$province); pn <- names(idx)
  bs <- t(replicate(NBOOT, stats_for(D, unlist(idx[sample(pn, length(pn), replace = TRUE)], use.names = FALSE))))
  bs <- cbind(bs, A_diff = bs[, "A_sim"] - bs[, "A_obs"], B0_diff = bs[, "B0_sim"] - bs[, "B0_obs"], B1inc_diff = bs[, "B1inc_sim"] - bs[, "B1inc_obs"])
  pt <- c(pt, A_diff = unname(pt["A_sim"] - pt["A_obs"]), B0_diff = unname(pt["B0_sim"] - pt["B0_obs"]), B1inc_diff = unname(pt["B1inc_sim"] - pt["B1inc_obs"]))
  ci <- apply(bs, 2, stats::quantile, c(.025, .975), na.rm = TRUE)
  r <- data.frame(crop = crop, cells = n, provinces = nprov, stringsAsFactors = FALSE)
  for (k in colnames(bs)) { r[[k]] <- round(pt[[k]], 4); r[[paste0(k, "_lo")]] <- round(ci[1, k], 4); r[[paste0(k, "_hi")]] <- round(ci[2, k], 4) }
  fA <- lapply(c("obs", "sim"), function(s) cr_fit(D$yA[[s]], D$Xz, D$cl)); names(fA) <- c("obs", "sim")
  r$A_wald_p_obs <- signif(wald(fA$obs, preds)$p, 3); r$A_wald_p_sim <- signif(wald(fA$sim, preds)$p, 3)
  f1o <- cr_fit(D$yw$obs, cbind(D$Xw, trend = D$tw), D$cl); f1s <- cr_fit(D$yw$sim, cbind(D$Xw, trend = D$tw), D$cl)
  r$B1_wald_p_obs <- signif(wald(f1o, preds)$p, 3); r$B1_wald_p_sim <- signif(wald(f1s, preds)$p, 3)
  # zeros-kept variant (Spec A and B0 on its own cell set)
  if (!is.null(cells_kz)) { Dk <- design(cells_kz, preds); pk <- stats_for(Dk, seq_len(nrow(cells_kz))); r$A_sim_zeros_kept <- round(pk[["A_sim"]], 4); r$B0_sim_zeros_kept <- round(pk[["B0_sim"]], 4); r$B1inc_sim_zeros_kept <- round(pk[["B1inc_sim"]], 4) }
  res[[crop]] <- r

  # ---- coefficients Spec A, obs vs sim, with stacked difference test
  X <- D$Xz; Xs <- rbind(cbind(X, X * 0), cbind(X, X)); colnames(Xs) <- c(preds, paste0(preds, ":sim")); Xs <- cbind(Xs, sim = rep(c(0, 1), each = n))
  st <- cr_fit(c(D$yA$obs, D$yA$sim), Xs, c(D$cl, D$cl))
  sdx <- vapply(preds, function(p) stats::sd(cells[[paste0(p, "_d")]] - stats::ave(cells[[paste0(p, "_d")]], cells$province)), 0)
  uv <- vapply(preds, function(p) as.numeric(UNIT[[p]][2]), 0); ul <- vapply(preds, function(p) UNIT[[p]][1], "")
  cf <- do.call(rbind, lapply(c("obs", "sim"), function(s) { f <- fA[[s]]
    data.frame(crop = crop, series = s, predictor = preds, std_beta = round(f$b[preds], 4), se_cluster = round(f$se[preds], 4), p_cluster = signif(f$p[preds], 3),
               ci_lo = round(f$b[preds] - 1.96 * f$se[preds], 4), ci_hi = round(f$b[preds] + 1.96 * f$se[preds], 4),
               effect_pct_per_unit = round(100 * f$b[preds] / sdx * uv, 2), unit = ul, sim_minus_obs = round(st$b[paste0(preds, ":sim")], 4), p_difference = signif(st$p[paste0(preds, ":sim")], 3), stringsAsFactors = FALSE) }))
  rownames(cf) <- NULL; coefs[[crop]] <- cf

  # ---- yield ranges (matched grid-years, raw yield) and sim over all grid-years
  gm <- merge(merge(og, s, by = c("GridID", "Year")), ind[, c("GridID", "Year")], by = c("GridID", "Year"))
  rg <- rbind(data.frame(crop = crop, level = "matched grid-years", series = "observed", t(qs(gm$yr))), data.frame(crop = crop, level = "matched grid-years", series = "simulated", t(qs(gm$sr))),
              data.frame(crop = crop, level = "province-year cells", series = "observed", t(qs(cells$yr))), data.frame(crop = crop, level = "province-year cells", series = "simulated", t(qs(cells$sr))),
              data.frame(crop = crop, level = "all simulated grid-years", series = "simulated", t(qs(s$sr))))
  ranges[[crop]] <- rg

  # ---- agreement metrics
  pm <- stats::aggregate(cbind(yr, sr) ~ province, data = cells, FUN = mean); sl <- stats::coef(stats::lm(sr ~ yr, pm))
  rmse <- function(a, b) sqrt(mean((a - b)^2)); mae <- function(a, b) mean(abs(a - b))
  pv <- do.call(rbind, lapply(split(seq_len(n), cells$province), function(i) { z <- cells[i, ]; ya <- z$yd / mean(z$yd) - 1; sa <- z$sdt / mean(z$sdt) - 1
    ok <- length(i) >= 12
    fo <- if (ok) { m <- stats::lm(ya ~ rain_total_d + tmean_d, data = z); s1 <- summary(m); c(s1$r.squared, stats::pf(s1$fstatistic[1], s1$fstatistic[2], s1$fstatistic[3], lower.tail = FALSE)) } else c(NA, NA)
    fsm <- if (ok) { m <- stats::lm(sa ~ rain_total_d + tmean_d, data = z); s1 <- summary(m); c(s1$r.squared, stats::pf(s1$fstatistic[1], s1$fstatistic[2], s1$fstatistic[3], lower.tail = FALSE)) } else c(NA, NA)
    data.frame(province = z$province[1], country = z$country[1], crop = crop, n_years = length(i), mean_obs = mean(z$yr), mean_sim = mean(z$sr), ratio_sim_obs = mean(z$sr) / mean(z$yr),
               r_anom = if (length(i) >= 8) stats::cor(ya, sa) else NA, sd_ratio = stats::sd(sa) / stats::sd(ya), cv_obs = stats::sd(z$yd) / mean(z$yd), cv_sim = stats::sd(z$sdt) / mean(z$sdt),
               lag1_obs = lag1(z$Year, z$yd), lag1_sim = lag1(z$Year, z$sdt), fitR2_obs = fo[1], fitp_obs = fo[2], fitR2_sim = fsm[1], fitp_sim = fsm[2], stringsAsFactors = FALSE) }))
  pv$fitq_obs <- NA_real_; pv$fitq_sim <- NA_real_
  pv$fitq_obs[!is.na(pv$fitp_obs)] <- stats::p.adjust(pv$fitp_obs[!is.na(pv$fitp_obs)], "BH"); pv$fitq_sim[!is.na(pv$fitp_sim)] <- stats::p.adjust(pv$fitp_sim[!is.na(pv$fitp_sim)], "BH")
  provs[[crop]] <- pv
  yoA <- D$yA$obs; ysA <- D$yA$sim
  agree[[crop]] <- data.frame(crop = crop, provinces = nprov, cells = n,
    mean_obs = mean(cells$yr), mean_sim = mean(cells$sr), bias_kg_ha = mean(cells$sr - cells$yr), mean_ratio_sim_obs = mean(cells$sr) / mean(cells$yr),
    rmse_cells = rmse(cells$sr, cells$yr), mae_cells = mae(cells$sr, cells$yr), r_cells = stats::cor(cells$sr, cells$yr),
    r_province_means = stats::cor(pm$sr, pm$yr), slope_province_means = unname(sl[2]), rmse_province_means = rmse(pm$sr, pm$yr), mae_province_means = mae(pm$sr, pm$yr), bias_province_means = mean(pm$sr - pm$yr),
    prov_ratio_median = stats::median(pv$ratio_sim_obs), prov_ratio_q25 = unname(stats::quantile(pv$ratio_sim_obs, .25)), prov_ratio_q75 = unname(stats::quantile(pv$ratio_sim_obs, .75)),
    share_prov_within_25pct = mean(abs(pv$ratio_sim_obs - 1) <= 0.25), r_anomaly_pooled = stats::cor(yoA, ysA), r2_anomaly = stats::cor(yoA, ysA)^2,
    r_anomaly_prov_median = stats::median(pv$r_anom, na.rm = TRUE), share_prov_r_positive = mean(pv$r_anom > 0, na.rm = TRUE), share_prov_r_above_03 = mean(pv$r_anom > 0.3, na.rm = TRUE),
    sd_ratio_median = stats::median(pv$sd_ratio, na.rm = TRUE), cv_obs_median = stats::median(pv$cv_obs), cv_sim_median = stats::median(pv$cv_sim),
    lag1_obs_median = stats::median(pv$lag1_obs, na.rm = TRUE), lag1_sim_median = stats::median(pv$lag1_sim, na.rm = TRUE),
    prov_fit_tested = sum(!is.na(pv$fitp_obs)), obs_fit_p05 = sum(pv$fitp_obs < 0.05, na.rm = TRUE), sim_fit_p05 = sum(pv$fitp_sim < 0.05, na.rm = TRUE),
    obs_fit_q10 = sum(pv$fitq_obs < 0.10, na.rm = TRUE), sim_fit_q10 = sum(pv$fitq_sim < 0.10, na.rm = TRUE), stringsAsFactors = FALSE)

  # ---- by rainfall zone
  zt <- stats::quantile(unique(cells[, c("province", "region_rain")])$region_rain, c(1 / 3, 2 / 3)); cells$zone <- cut(cells$region_rain, c(-Inf, zt, Inf), labels = c("dry", "mid", "wet"))
  zones[[crop]] <- do.call(rbind, lapply(levels(cells$zone), function(z) { ii <- which(cells$zone == z); Dz <- design(cells[ii, ], preds)
    st2 <- stats_for(Dz, seq_len(length(ii))); data.frame(crop = crop, zone = z, cells = length(ii), provinces = length(unique(cells$province[ii])), A_obs = round(st2[["A_obs"]], 4), A_sim = round(st2[["A_sim"]], 4), B0_obs = round(st2[["B0_obs"]], 4), B0_sim = round(st2[["B0_sim"]], 4), stringsAsFactors = FALSE) }))
  write.csv(cells, file.path(OUT_DIR, sprintf("%s_cells.csv", crop)), row.names = FALSE)

  cat(sprintf("\n=== %s: Spec A R2 obs %.3f sim %.3f | B0 obs %.3f sim %.3f | B1 increment obs %.4f sim %.4f | mean obs %.0f sim %.0f | anomaly r %.2f (province median %.2f) ===\n",
              crop, pt[["A_obs"]], pt[["A_sim"]], pt[["B0_obs"]], pt[["B0_sim"]], pt[["B1inc_obs"]], pt[["B1inc_sim"]], mean(cells$yr), mean(cells$sr), stats::cor(yoA, ysA), stats::median(pv$r_anom, na.rm = TRUE)))
}
bind <- function(l) { l <- Filter(Negate(is.null), l); if (!length(l)) NULL else { x <- do.call(rbind, l); rownames(x) <- NULL; x } }
wr <- function(x, f) if (!is.null(x)) write.csv(x, file.path(OUT_DIR, f), row.names = FALSE)
wr(bind(res), "spec_compare.csv"); wr(bind(coefs), "coef_compare.csv"); wr(bind(ranges), "yield_ranges.csv"); wr(bind(agree), "agreement.csv")
wr(bind(provs), "province_compare.csv"); wr(bind(zones), "zone_compare.csv")
cat("\n->", OUT_DIR, "\n")
