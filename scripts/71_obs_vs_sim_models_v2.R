# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/71_obs_vs_sim_models_v2.R
# =============================================================================
# OBSERVED vs SIMULATED YIELD vs CLIMATE, version 2 (2026-10-06), following the review
# comments on the first comparison report. Same province-year cells for every model.
#
# Two model forms, each with two variable sets, each fitted for observed AND simulated yield:
#   ACTUAL   yield (kg/ha)                    ~ actual climate values (no detrending, no anomalies)
#   ANOMALY  yield / mean of previous 5 years - 1  ~ rainfall minus its long-term mean, temperature
#            and CO2 minus the mean of the previous 10 years; dry spells and hot days actual
#   SEASON set  whole-season rainfall, temperature, heat days, longest dry spell, CO2 (+ first-30-day
#               rainfall for sorghum and pearl millet, + radiation for rice and cassava)
#   STAGE  set  rainfall and temperature in the vegetative and reproductive stage (cassava: establishment
#               and bulking), heat days and longest dry spell in the reproductive stage, CO2 (+ extras)
# Province-year cell = mean over the grid cells that have an observation, a simulation and climate (>= 3
# cells; >= 8 years per province). The yield anomaly needs >= 3 of the previous 5 years in that province.
# Observations: raw zeros dropped before detrending, Tukey fence on the detrended value (obs_prep_helpers.R);
# the raw yield is then used. Simulation: zeros / non-physical / per-cell outliers removed (same rule).
#
#   Rscript scripts/71_obs_vs_sim_models_v2.R [PKG_ROOT] [crops] [--clim-dir=...] [--sim-dir=...] [--out=...] [--boot=1000]

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
PKG_ROOT <- if (length(pos) >= 1) normalizePath(pos[1]) else normalizePath(file.path(this_dir, "..", "..", "hpc_pik"))
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
CLIM_DIR <- getarg("clim-dir", file.path(PKG_ROOT, "climate_v2")); SIM_DIR <- getarg("sim-dir", file.path(PKG_ROOT, "results", "rasters_region"))
OUT_DIR <- getarg("out", file.path(PKG_ROOT, "climate_v2", "obs_vs_sim")); NBOOT <- as.integer(getarg("boot", "1000")); set.seed(1)
MIN_GRIDS <- 3L; MIN_YEARS <- 8L; PREV_N <- 5L; PREV_MIN <- 3L
dir.create(OUT_DIR, recursive = TRUE, showWarnings = FALSE)
Y0 <- 1979L; Y1 <- 2017L
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum"); if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
OBS_CROP <- c(Maize = "Maize", Rice = "Rice", Cassava = "Cassava", PearlMillet = "Millet", Sorghum = "Sorghum")

sentinel_flag <- function(v) !is.finite(v) | v <= 0 | v %in% c(-99, -999)
flag_outliers <- function(df, val_col, grid_col = "GridID", keep_zero = FALSE) {
  v <- df[[val_col]]; sen <- if (keep_zero) (!is.finite(v) | v %in% c(-99, -999)) else sentinel_flag(v); outlier <- sen
  if (!keep_zero) for (g in unique(df[[grid_col]][!sen])) { i <- which(df[[grid_col]] == g & !outlier); z <- v[i]; if (length(z) < 8) next
    q <- stats::quantile(z, c(.25, .75), na.rm = TRUE); iqr <- q[2] - q[1]; outlier[i[z < q[1] - 1.5 * iqr | z > q[2] + 1.5 * iqr]] <- TRUE }
  df$outlier <- outlier; df$sentinel <- sen; df
}
source(file.path(this_dir, "obs_prep_helpers.R"))
cr_fit <- function(y, X, cl) {
  X <- cbind(`(Intercept)` = 1, X); n <- nrow(X); k <- ncol(X)
  XtXi <- tryCatch(solve(crossprod(X)), error = function(e) NULL); if (is.null(XtXi)) return(NULL)
  b <- as.vector(XtXi %*% crossprod(X, y)); names(b) <- colnames(X); e <- as.vector(y - X %*% b); sc <- rowsum(X * e, cl); G <- nrow(sc)
  V <- XtXi %*% crossprod(sc) %*% XtXi * (G / (G - 1)) * ((n - 1) / (n - k)); dimnames(V) <- list(names(b), names(b)); se <- sqrt(diag(V))
  list(b = b, se = se, V = V, p = 2 * stats::pt(-abs(b / se), df = max(G - 1, 1)), r2 = 1 - sum(e^2) / sum((y - mean(y))^2), n = n, G = G)
}
wald <- function(f, nm) { b <- f$b[nm]; V <- f$V[nm, nm, drop = FALSE]; W <- as.numeric(t(b) %*% solve(V) %*% b); q <- length(nm); stats::pf(W / q, q, max(f$G - 1, 1), lower.tail = FALSE) }
r2fast <- function(y, X) { f <- stats::lm.fit(cbind(1, X), y); 1 - sum(f$residuals^2) / sum((y - mean(y))^2) }
lag1 <- function(yr, v) { o <- order(yr); yr <- yr[o]; v <- v[o]; i <- which(diff(yr) == 1); if (length(i) < 6) return(NA_real_); stats::cor(v[i], v[i + 1]) }
willmott <- function(p, o) 1 - sum((p - o)^2) / sum((abs(p - mean(o)) + abs(o - mean(o)))^2)
qs <- function(x) c(n = length(x), mean = mean(x), sd = stats::sd(x), min = min(x), p05 = unname(stats::quantile(x, .05)), p25 = unname(stats::quantile(x, .25)), median = stats::median(x), p75 = unname(stats::quantile(x, .75)), p95 = unname(stats::quantile(x, .95)), max = max(x))

adm <- utils::read.csv(file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
u <- unique(adm[, c("country_shp", "region")]); dupn <- u$region[duplicated(u$region)]
adm$province <- ifelse(adm$region %in% dupn, paste0(adm$region, " (", adm$country_shp, ")"), adm$region)
prov_of <- function(g) adm$province[match(g, adm$GridID)]; ctry_of <- function(g) adm$country_shp[match(g, adm$GridID)]
obs_all <- utils::read.csv(file.path(PKG_ROOT, "inputs", "obs", "observations_dedup_detrended.csv"), stringsAsFactors = FALSE)

extras <- function(cr, anom) { e <- character(0); if (cr %in% c("Sorghum", "PearlMillet")) e <- c(e, if (anom) "rain_first30_a" else "rain_first30"); if (cr %in% c("Rice", "Cassava")) e <- c(e, if (anom) "srad_mean_a" else "srad_mean"); e }
SETS <- function(cr) list(
  actual_season = c("rain_total", "tmean", "hot_days", "max_dry_spell", "co2", extras(cr, FALSE)),
  actual_stage = c("rain_veg", "rain_rep", "tmean_veg", "tmean_rep", "hot_rep", "dry_rep", "co2", extras(cr, FALSE)),
  anomaly_season = c("rain_total_a", "tmean_a", "hot_days", "max_dry_spell", "co2_a", extras(cr, TRUE)),
  anomaly_stage = c("rain_veg_a", "rain_rep_a", "tmean_veg_a", "tmean_rep_a", "hot_rep", "dry_rep", "co2_a", extras(cr, TRUE)))
UNITS <- c(rain_total = "mm", rain_first30 = "mm", rain_veg = "mm", rain_rep = "mm", tmean = "C", tmean_veg = "C", tmean_rep = "C", hot_days = "days", hot_rep = "days", max_dry_spell = "days", dry_rep = "days", co2 = "ppm", srad_mean = "MJ/m2/d")
unit_of <- function(v) UNITS[[sub("_a$", "", v)]]

prev_mean <- function(yr, y) vapply(seq_along(y), function(j) { m <- yr >= yr[j] - PREV_N & yr < yr[j]; if (sum(m) >= PREV_MIN) mean(y[m]) else NA_real_ }, 0)

res <- list(); coefs <- list(); effs <- list(); ranges <- list(); agree <- list(); provs <- list(); zones <- list(); lagz <- list()
for (crop in CROPS) {
  fc <- file.path(CLIM_DIR, sprintf("%s_climate_v2.csv", crop)); fs <- file.path(SIM_DIR, crop, sprintf("%s_grid_year.csv", crop))
  if (!file.exists(fc) || !file.exists(fs)) { message(crop, ": missing climate v2 or simulated file"); next }
  clim <- utils::read.csv(fc, stringsAsFactors = FALSE); sm <- utils::read.csv(fs, stringsAsFactors = FALSE); sm <- sm[sm$Year >= Y0 & sm$Year <= Y1, c("GridID", "Year", "sim")]
  o <- obs_all[obs_all$Year >= Y0 & obs_all$Year <= Y1 & obs_all$Crop == OBS_CROP[[crop]] & !is.na(obs_all$yield_raw), ]; o <- prep_obs(o)$kept
  og <- stats::aggregate(yield_raw ~ GridID + Year, data = o, FUN = mean); names(og)[3] <- "yr"
  clean_sim <- function(keep_zero) { s <- sm; s$v <- s$sim; s <- flag_outliers(s, "v", keep_zero = keep_zero); s <- s[!s$outlier, ]; x <- stats::aggregate(sim ~ GridID + Year, data = s, FUN = mean); names(x)[3] <- "sr"; x }
  s_all <- clean_sim(FALSE); s_kz <- clean_sim(TRUE)
  sets <- SETS(crop); allv <- unique(unlist(sets)); cvars <- allv
  build <- function(s) {
    d <- merge(merge(og, s, by = c("GridID", "Year")), clim[, c("GridID", "Year", cvars)], by = c("GridID", "Year"))
    d$province <- prov_of(d$GridID); d$country <- ctry_of(d$GridID); d <- d[!is.na(d$province), ]
    d$ng <- stats::ave(seq_len(nrow(d)), d$province, d$country, d$Year, FUN = length)
    a <- stats::aggregate(d[, c("yr", "sr", "ng", cvars)], by = list(province = d$province, country = d$country, Year = d$Year), FUN = mean)
    a <- a[a$ng >= MIN_GRIDS, ]; a <- a[order(a$province, a$Year), ]
    a$pm_obs <- NA_real_; a$pm_sim <- NA_real_
    for (p in unique(a$province)) { i <- which(a$province == p); a$pm_obs[i] <- prev_mean(a$Year[i], a$yr[i]); a$pm_sim[i] <- prev_mean(a$Year[i], a$sr[i]) }
    a$ya <- a$yr / a$pm_obs - 1; a$sa <- a$sr / a$pm_sim - 1
    a <- a[stats::complete.cases(a[, c("yr", "sr", "ya", "sa", cvars)]) & is.finite(a$ya) & is.finite(a$sa), ]
    ny <- table(a$province); a <- a[a$province %in% names(ny)[ny >= MIN_YEARS], ]
    a$region_rain <- stats::ave(a$rain_total, a$province, FUN = mean); a
  }
  cells <- build(s_all); cells_kz <- build(s_kz)
  if (nrow(cells) < 100) { message(crop, ": too few cells"); next }
  nprov <- length(unique(cells$province)); n <- nrow(cells)
  message(sprintf("%s: %d province-year cells, %d provinces, %d to %d", crop, n, nprov, min(cells$Year), max(cells$Year)))
  write.csv(cells, file.path(OUT_DIR, sprintf("%s_cells.csv", crop)), row.names = FALSE)
  cl <- cells$province

  for (nm in names(sets)) {
    preds <- sets[[nm]]; form <- sub("_.*", "", nm); st <- sub(".*_", "", nm)
    X <- as.matrix(cells[, preds, drop = FALSE]); sdx <- apply(X, 2, stats::sd); Xz <- sweep(sweep(X, 2, colMeans(X)), 2, sdx, "/")
    yo <- if (form == "actual") cells$yr else cells$ya; ys <- if (form == "actual") cells$sr else cells$sa
    fo <- cr_fit(yo, X, cl); fsim <- cr_fit(ys, X, cl); fzo <- cr_fit(yo, Xz, cl); fzs <- cr_fit(ys, Xz, cl)
    idx <- split(seq_len(n), cl); pn <- names(idx)
    bs <- t(replicate(NBOOT, { ii <- unlist(idx[sample(pn, length(pn), replace = TRUE)], use.names = FALSE); c(r2fast(yo[ii], X[ii, , drop = FALSE]), r2fast(ys[ii], X[ii, , drop = FALSE])) }))
    dif <- bs[, 2] - bs[, 1]; q <- function(v) unname(stats::quantile(v, c(.025, .975), na.rm = TRUE))
    res[[paste(crop, nm)]] <- data.frame(crop = crop, form = form, set = st, n_predictors = length(preds), cells = n, provinces = nprov,
      R2_obs = fo$r2, R2_obs_lo = q(bs[, 1])[1], R2_obs_hi = q(bs[, 1])[2], R2_sim = fsim$r2, R2_sim_lo = q(bs[, 2])[1], R2_sim_hi = q(bs[, 2])[2],
      R2_diff = fsim$r2 - fo$r2, R2_diff_lo = q(dif)[1], R2_diff_hi = q(dif)[2], wald_p_obs = wald(fo, preds), wald_p_sim = wald(fsim, preds), max_vif = max(vapply(seq_along(preds), function(j) 1 / (1 - summary(stats::lm(X[, j] ~ X[, -j, drop = FALSE]))$r.squared), 0)), stringsAsFactors = FALSE)
    # stacked difference test on standardised coefficients
    Xs <- rbind(cbind(Xz, Xz * 0), cbind(Xz, Xz)); colnames(Xs) <- c(preds, paste0(preds, ":sim")); Xs <- cbind(Xs, sim = rep(c(0, 1), each = n))
    ysd <- c(scale(yo)[, 1], scale(ys)[, 1]); stt <- cr_fit(ysd, Xs, c(cl, cl))
    zo <- cr_fit(scale(yo)[, 1], Xz, cl); zs <- cr_fit(scale(ys)[, 1], Xz, cl)
    cf <- do.call(rbind, lapply(c("obs", "sim"), function(s) { f <- if (s == "obs") fo else fsim; z <- if (s == "obs") zo else zs
      data.frame(crop = crop, form = form, set = st, series = s, predictor = preds, unit = vapply(preds, unit_of, ""), beta = f$b[preds], se = f$se[preds], p = f$p[preds],
                 std_beta = z$b[preds], std_lo = z$b[preds] - 1.96 * z$se[preds], std_hi = z$b[preds] + 1.96 * z$se[preds], p_std = z$p[preds],
                 std_diff = stt$b[paste0(preds, ":sim")], p_diff = stt$p[paste0(preds, ":sim")], sd_x = sdx[preds], stringsAsFactors = FALSE) })); rownames(cf) <- NULL
    coefs[[paste(crop, nm)]] <- cf
    # plain-language effects for the ANOMALY season model
    if (nm == "anomaly_season") {
      mean_of <- function(v) mean(cells[[v]]); eff <- list()
      for (v in preds) { b <- function(s) cf[cf$series == s & cf$predictor == v, ]
        base <- sub("_a$", "", v)
        if (grepl("^rain", base)) { raw <- mean(cells[[v]] * 0 + clim[[base]][match(paste(cells$Year), paste(clim$Year))], na.rm = TRUE); raw <- mean(clim[[base]], na.rm = TRUE); delta <- -0.10 * raw; lab <- sprintf("10%% less %s (about %.0f mm)", ifelse(base == "rain_total", "seasonal rainfall than the long-term mean", "first-30-day rainfall than the long-term mean"), abs(delta)) }
        else if (base == "tmean") { delta <- 1; lab <- "1 C warmer than the previous decade" }
        else if (base == "hot_days") { delta <- 10; lab <- "10 more days above 35 C" }
        else if (base == "max_dry_spell") { delta <- 10; lab <- "a 10 day longer dry spell" }
        else if (base == "co2") { delta <- 10; lab <- "10 ppm more CO2 than the previous decade" }
        else if (base == "srad_mean") { delta <- 1; lab <- "1 MJ/m2/day more radiation than the long-term mean" } else next
        eff[[v]] <- data.frame(crop = crop, predictor = v, change = lab, delta = delta, obs_pct = 100 * b("obs")$beta * delta, sim_pct = 100 * b("sim")$beta * delta, p_obs = b("obs")$p, p_sim = b("sim")$p, p_diff = b("obs")$p_diff, stringsAsFactors = FALSE) }
      effs[[crop]] <- do.call(rbind, eff)
    }
  }

  # ---- zeros kept variant (anomaly / season)
  pr <- sets$anomaly_season
  if (nrow(cells_kz) > 100) { Xk <- as.matrix(cells_kz[, pr, drop = FALSE]); res[[paste(crop, "kz")]] <- data.frame(crop = crop, form = "anomaly", set = "season_zeros_kept", n_predictors = length(pr), cells = nrow(cells_kz), provinces = length(unique(cells_kz$province)),
      R2_obs = r2fast(cells_kz$ya, Xk), R2_sim = r2fast(cells_kz$sa, Xk), stringsAsFactors = FALSE) }

  # ---- ranges
  gm <- merge(merge(og, s_all, by = c("GridID", "Year")), clim[, c("GridID", "Year")], by = c("GridID", "Year"))
  pm <- stats::aggregate(cbind(yr, sr) ~ province, data = cells, FUN = mean)
  ranges[[crop]] <- rbind(data.frame(crop = crop, level = "matched grid-years", series = "observed", t(qs(gm$yr))), data.frame(crop = crop, level = "matched grid-years", series = "simulated", t(qs(gm$sr))),
                          data.frame(crop = crop, level = "province-year cells", series = "observed", t(qs(cells$yr))), data.frame(crop = crop, level = "province-year cells", series = "simulated", t(qs(cells$sr))),
                          data.frame(crop = crop, level = "province long-term means", series = "observed", t(qs(pm$yr))), data.frame(crop = crop, level = "province long-term means", series = "simulated", t(qs(pm$sr))))

  # ---- province table and agreement
  core <- c("rain_total_a", "tmean_a", "max_dry_spell")
  pv <- do.call(rbind, lapply(split(seq_len(n), cl), function(i) { z <- cells[i, ]; ok <- length(i) >= 12
    fit <- function(y) { if (!ok) return(c(NA, NA, NA)); m <- stats::lm(stats::reformulate(core, "y"), data = cbind(z, y = y)); s <- summary(m); c(s$adj.r.squared, s$r.squared, stats::pf(s$fstatistic[1], s$fstatistic[2], s$fstatistic[3], lower.tail = FALSE)) }
    fo2 <- fit(z$ya); fs2 <- fit(z$sa); rm <- sqrt(mean((z$sr - z$yr)^2))
    data.frame(province = z$province[1], country = z$country[1], crop = crop, n_years = length(i), year_first = min(z$Year), year_last = max(z$Year), mean_obs = mean(z$yr), mean_sim = mean(z$sr), ratio_sim_obs = mean(z$sr) / mean(z$yr),
               r = if (length(i) >= 5) stats::cor(z$sr, z$yr) else NA, d = willmott(z$sr, z$yr), nRMSE = rm / mean(z$yr), MAE = mean(abs(z$sr - z$yr)), r_anom = if (length(i) >= 8) stats::cor(z$ya, z$sa) else NA, sd_ratio = stats::sd(z$sa) / stats::sd(z$ya),
               cv_obs = stats::sd(z$yr) / mean(z$yr), cv_sim = stats::sd(z$sr) / mean(z$sr), lag1_obs = lag1(z$Year, z$ya), lag1_sim = lag1(z$Year, z$sa),
               adjR2_obs = fo2[1], R2_obs = fo2[2], p_obs = fo2[3], adjR2_sim = fs2[1], R2_sim = fs2[2], p_sim = fs2[3], stringsAsFactors = FALSE) }))
  pv$q_obs <- NA_real_; pv$q_sim <- NA_real_
  pv$q_obs[!is.na(pv$p_obs)] <- stats::p.adjust(pv$p_obs[!is.na(pv$p_obs)], "BH"); pv$q_sim[!is.na(pv$p_sim)] <- stats::p.adjust(pv$p_sim[!is.na(pv$p_sim)], "BH")
  provs[[crop]] <- pv
  slp <- stats::coef(stats::lm(sr ~ yr, pm))[2]
  agree[[crop]] <- data.frame(crop = crop, provinces = nprov, cells = n, median_years_per_province = stats::median(pv$n_years), mean_obs = mean(cells$yr), mean_sim = mean(cells$sr), ratio = mean(cells$sr) / mean(cells$yr),
    r_cells = stats::cor(cells$sr, cells$yr), d_cells = willmott(cells$sr, cells$yr), nRMSE_cells = sqrt(mean((cells$sr - cells$yr)^2)) / mean(cells$yr), MAE_cells = mean(abs(cells$sr - cells$yr)),
    r_prov_means = stats::cor(pm$sr, pm$yr), d_prov_means = willmott(pm$sr, pm$yr), nRMSE_prov_means = sqrt(mean((pm$sr - pm$yr)^2)) / mean(pm$yr), slope_prov_means = unname(slp),
    d_prov_median = stats::median(pv$d, na.rm = TRUE), r_prov_median = stats::median(pv$r, na.rm = TRUE), nRMSE_prov_median = stats::median(pv$nRMSE, na.rm = TRUE),
    share_within_25 = mean(abs(pv$ratio_sim_obs - 1) <= 0.25), r_anom_pooled = stats::cor(cells$ya, cells$sa), r_anom_prov_median = stats::median(pv$r_anom, na.rm = TRUE),
    share_r_pos = mean(pv$r_anom > 0, na.rm = TRUE), share_r_above_03 = mean(pv$r_anom > 0.3, na.rm = TRUE), sd_ratio_median = stats::median(pv$sd_ratio, na.rm = TRUE),
    cv_obs_median = stats::median(pv$cv_obs), cv_sim_median = stats::median(pv$cv_sim), lag1_obs_median = stats::median(pv$lag1_obs, na.rm = TRUE), lag1_sim_median = stats::median(pv$lag1_sim, na.rm = TRUE),
    fit_tested = sum(!is.na(pv$p_obs)), obs_p05 = sum(pv$p_obs < 0.05, na.rm = TRUE), sim_p05 = sum(pv$p_sim < 0.05, na.rm = TRUE), obs_q10 = sum(pv$q_obs < 0.10, na.rm = TRUE), sim_q10 = sum(pv$q_sim < 0.10, na.rm = TRUE),
    median_adjR2_obs = stats::median(pv$adjR2_obs, na.rm = TRUE), median_adjR2_sim = stats::median(pv$adjR2_sim, na.rm = TRUE), stringsAsFactors = FALSE)

  # ---- rainfall zones, anomaly/season and actual/season
  zt <- stats::quantile(unique(cells[, c("province", "region_rain")])$region_rain, c(1 / 3, 2 / 3)); cells$zone <- cut(cells$region_rain, c(-Inf, zt, Inf), labels = c("dry", "mid", "wet"))
  zones[[crop]] <- do.call(rbind, lapply(levels(cells$zone), function(zz) { z <- cells[cells$zone == zz, ]; Xa <- as.matrix(z[, sets$anomaly_season, drop = FALSE]); Xb <- as.matrix(z[, sets$actual_season, drop = FALSE])
    data.frame(crop = crop, zone = zz, cells = nrow(z), provinces = length(unique(z$province)), anomaly_obs = r2fast(z$ya, Xa), anomaly_sim = r2fast(z$sa, Xa), actual_obs = r2fast(z$yr, Xb), actual_sim = r2fast(z$sr, Xb), stringsAsFactors = FALSE) }))
  b1 <- res[[paste(crop, "anomaly_season")]]; b2 <- res[[paste(crop, "actual_season")]]
  cat(sprintf("\n=== %s (%d cells, %d provinces) ===\n  ANOMALY season R2 obs %.3f sim %.3f | stage obs %.3f sim %.3f\n  ACTUAL  season R2 obs %.3f sim %.3f | stage obs %.3f sim %.3f\n  yield anomaly correlation obs-sim %.2f | mean ratio %.2f | d %.2f\n",
              crop, n, nprov, b1$R2_obs, b1$R2_sim, res[[paste(crop, "anomaly_stage")]]$R2_obs, res[[paste(crop, "anomaly_stage")]]$R2_sim, b2$R2_obs, b2$R2_sim, res[[paste(crop, "actual_stage")]]$R2_obs, res[[paste(crop, "actual_stage")]]$R2_sim,
              stats::cor(cells$ya, cells$sa), mean(cells$sr) / mean(cells$yr), willmott(cells$sr, cells$yr)))
}
bind <- function(l) { l <- Filter(Negate(is.null), l); if (!length(l)) NULL else { x <- dplyr_free <- do.call(rbind, lapply(l, function(z) { rownames(z) <- NULL; z })); x } }
bind2 <- function(l) { l <- Filter(Negate(is.null), l); cols <- unique(unlist(lapply(l, names))); do.call(rbind, lapply(l, function(z) { for (cc in setdiff(cols, names(z))) z[[cc]] <- NA; z[, cols] })) }
wr <- function(x, f) if (!is.null(x)) write.csv(x, file.path(OUT_DIR, f), row.names = FALSE)
wr(bind2(res), "models.csv"); wr(bind(coefs), "coefficients.csv"); wr(bind(effs), "effects.csv"); wr(bind(ranges), "yield_ranges.csv"); wr(bind(agree), "agreement.csv"); wr(bind(provs), "province_table.csv"); wr(bind(zones), "zones.csv")
cat("\n->", OUT_DIR, "\n")
