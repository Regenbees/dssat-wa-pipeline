# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R1_02_climate_vs_yield.R
# =============================================================================
# R1_02_climate_vs_yield.R - Results 1 of Report 1: how much of the observed AND the simulated yield is explained
# by growing-season climate, for every crop in every country (and for the whole domain).
#
# Unit of analysis: province-year, the mean over the grid cells of a province that have an observation, a simulated
# yield and climate in that year. Observed and simulated yield therefore rest on exactly the same cells and years.
#   observed   screened as in the observation-quality work (dssat-autocal/scripts/obs_prep_helpers.R):
#              1. drop raw sentinels (non-finite, <= 0, -99, -999); a raw 0 is a missing-data code, not a crop failure
#              2. detrend the raw yield per grid cell (linear, series mean kept; < 4 years left unchanged)
#              3. Tukey fence (1.5 x IQR) per cell on the detrended yield, cells with >= 8 years
#              4. detrend again on the retained records
#   simulated  final simulation (5_w5e5_final_run); non-positive values and the outliers flagged there are dropped,
#              then the same per-cell linear detrending is applied
#
# MODEL A (main text)    actual yield    ~  actual season climate indicators                 OLS, no fixed effects
#   predictors: rain_total, tmean, hot_days, max_dry_spell, co2  (+ rain_first30 for Sorghum and PearlMillet,
#   + srad_mean for Rice and Cassava)
# MODEL B (supplement)   detrended yield ~  season climate ANOMALIES, province fixed effects
#   predictors: rain_total_a (minus long-term mean), tmean_a and co2_a (minus previous 10 years), hot_days and
#   max_dry_spell as actual values (+ rain_first30_a, + srad_mean_a); R2 is the WITHIN-province R2.
# Inference: province-clustered covariance and a Wald F test when a unit has >= 8 provinces (and >= k + 2), otherwise
# the classical OLS F test. A unit is fitted only if it has >= 30 province-years, >= 6 per predictor and >= 10 years.
#
#   Rscript R1_02_climate_vs_yield.R
# Output (transfer/results_report1): matched/<Crop>_cell_year.csv (matched cell-years, used by R1_04 and R1_05),
#   R1_province_year.csv, R1_observation_screening.csv, R1_tableA_actual.csv, R1_tableA_coefficients.csv,
#   R1_tableB_detrended.csv, R1_tableB_coefficients.csv; LaTeX bodies t_actual.tex and t_detrended.tex in REPORT_TABLES.

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R1_00_config.R"))
MIN_N <- 30L; MIN_PER_K <- 6L; MIN_YEARS <- 10L; MIN_G_ROBUST <- 8L
dir.create(REPORT_TABLES, recursive = TRUE, showWarnings = FALSE)
dir.create(file.path(OUT, "matched"), recursive = TRUE, showWarnings = FALSE)

# ---------------------------------------------------------------- observation preparation
sentinel_flag <- function(v) !is.finite(v) | v <= 0 | v %in% c(-99, -999)
flag_outliers <- function(df, val_col, grid_col = "GridID") {
  v <- df[[val_col]]; sen <- sentinel_flag(v); outlier <- sen
  for (g in unique(df[[grid_col]][!sen])) {
    i <- which(df[[grid_col]] == g & !outlier); z <- v[i]; if (length(z) < 8) next
    q <- stats::quantile(z, c(.25, .75), na.rm = TRUE); iqr <- q[2] - q[1]
    outlier[i[z < q[1] - 1.5 * iqr | z > q[2] + 1.5 * iqr]] <- TRUE
  }
  df$outlier <- outlier; df$sentinel <- sen; df
}
detr_raw <- function(df) {
  df$yield <- df$yield_raw
  for (g in split(seq_len(nrow(df)), df$GridID)) {
    if (length(unique(df$Year[g])) < 4) next
    f <- stats::lm(yield_raw ~ Year, data = df[g, ])
    df$yield[g] <- stats::resid(f) + mean(df$yield_raw[g])
  }
  df
}
prep_obs <- function(o0) {
  raw_sen <- sentinel_flag(o0$yield_raw)
  d <- detr_raw(o0[!raw_sen, ]); d <- flag_outliers(d, "yield")
  kept <- detr_raw(d[!d$outlier, setdiff(names(d), c("outlier", "sentinel"))])
  list(kept = kept, n_in = nrow(o0), n_raw_sentinel = sum(raw_sen), n_kept = nrow(kept))
}

# ---------------------------------------------------------------- regression helpers
fit_model <- function(y, X, prov, fe) {
  n <- length(y); k <- ncol(X); G <- length(unique(prov))
  if (fe) { yy <- y - stats::ave(y, prov); Z <- apply(X, 2, function(x) x - stats::ave(x, prov)); dfres <- n - k - G; colnames(Z) <- colnames(X) }
  else { yy <- y; Z <- cbind(`(Intercept)` = 1, X); dfres <- n - k - 1 }
  if (dfres < 5) return(NULL)
  XtXi <- tryCatch(solve(crossprod(Z)), error = function(e) NULL); if (is.null(XtXi)) return(NULL)
  b <- as.vector(XtXi %*% crossprod(Z, yy)); names(b) <- colnames(Z); e <- as.vector(yy - Z %*% b)
  sse <- sum(e^2); sst <- if (fe) sum(yy^2) else sum((yy - mean(yy))^2)
  r2 <- 1 - sse / sst; adj <- 1 - (1 - r2) * (if (fe) (n - G) / dfres else (n - 1) / dfres)   # within-R2 for fixed effects
  slope <- if (fe) colnames(Z) else colnames(Z)[-1]
  robust <- G >= max(MIN_G_ROBUST, k + 2L)
  if (robust) {
    sc <- rowsum(Z * e, prov); V <- XtXi %*% crossprod(sc) %*% XtXi * (G / (G - 1)) * ((n - 1) / (n - ncol(Z)))
    se <- sqrt(diag(V)); names(se) <- colnames(Z); tdf <- G - 1
    bs <- b[slope]
    W <- tryCatch(as.numeric(t(bs) %*% solve(V[slope, slope, drop = FALSE]) %*% bs), error = function(e) NA_real_)
    if (is.na(W)) robust <- FALSE else Fp <- stats::pf(W / k, k, G - 1, lower.tail = FALSE)
  }
  if (!robust) {
    s2 <- sse / dfres; se <- sqrt(diag(XtXi) * s2); names(se) <- colnames(Z); tdf <- dfres
    Fp <- stats::pf(((sst - sse) / k) / s2, k, dfres, lower.tail = FALSE)
  }
  p <- 2 * stats::pt(-abs(b / se), df = tdf)
  list(b = b, se = se, p = p, r2 = r2, adj = adj, Fp = Fp, n = n, k = k, G = G, test = if (robust) "cluster" else "classical", slope = slope)
}
stars <- function(p) ifelse(is.na(p), "", ifelse(p < 0.001, "***", ifelse(p < 0.01, "**", ifelse(p < 0.05, "*", ifelse(p < 0.10, ".", "")))))
level <- function(p) ifelse(is.na(p), NA, ifelse(p < 0.001, "p < 0.001", ifelse(p < 0.01, "p < 0.01", ifelse(p < 0.05, "p < 0.05", ifelse(p < 0.10, "p < 0.10", "not significant")))))

LABEL <- c(rain_total = "Rainfall", tmean = "Temperature", hot_days = "Hot days", max_dry_spell = "Dry spell", co2 = "CO2",
           rain_first30 = "Early rain", srad_mean = "Radiation",
           rain_total_a = "Rainfall", tmean_a = "Temperature", co2_a = "CO2", rain_first30_a = "Early rain", srad_mean_a = "Radiation")
CODE <- c(Rainfall = "R", Temperature = "T", `Hot days` = "H", `Dry spell` = "D", CO2 = "C", `Early rain` = "E", Radiation = "S")
preds_actual  <- function(cr) c("rain_total", "tmean", "hot_days", "max_dry_spell", "co2", if (cr %in% c("Sorghum", "PearlMillet")) "rain_first30", if (cr %in% c("Rice", "Cassava")) "srad_mean")
preds_anomaly <- function(cr) c("rain_total_a", "tmean_a", "hot_days", "max_dry_spell", "co2_a", if (cr %in% c("Sorghum", "PearlMillet")) "rain_first30_a", if (cr %in% c("Rice", "Cassava")) "srad_mean_a")

# ---------------------------------------------------------------- data
lk <- utils::read.csv(LOOKUP, stringsAsFactors = FALSE)
obs <- utils::read.csv(OBS_FILE, stringsAsFactors = FALSE)
pyears <- list(); prep_log <- list()
for (cr in CROPS) {
  fc <- file.path(OUT, "climate", sprintf("%s_climate_indicators.csv", cr)); if (!file.exists(fc)) { log_msg("%s: run R1_01 first", cr); next }
  clim <- utils::read.csv(fc, stringsAsFactors = FALSE)
  # observed
  o <- obs[obs$Year >= Y0 & obs$Year <= Y1 & obs$Crop == OBS_CROP[[cr]] & !is.na(obs$yield_raw), ]
  pr <- prep_obs(o); k <- pr$kept
  prep_log[[cr]] <- data.frame(crop = cr, records = pr$n_in, raw_sentinel_removed = pr$n_raw_sentinel, records_kept = pr$n_kept)
  cy <- stats::aggregate(cbind(obs_actual = yield_raw, obs_detrended = yield) ~ GridID + Year, data = k, FUN = mean)
  # simulated (final run)
  s <- utils::read.csv(file.path(FINAL_SIM, cr, sprintf("%s_grid_year_sim_obs.csv", cr)), stringsAsFactors = FALSE)
  s <- s[s$Year >= Y0 & s$Year <= Y1 & !s$outlier & is.finite(s$sim) & s$sim > 0, c("GridID", "Year", "sim")]
  names(s)[3] <- "yield_raw"; s <- detr_raw(s)
  sy <- stats::aggregate(cbind(sim_actual = yield_raw, sim_detrended = yield) ~ GridID + Year, data = s, FUN = mean)
  d <- merge(merge(cy, sy, by = c("GridID", "Year")), clim, by = c("GridID", "Year"))
  d$province <- lk$province_unique[match(d$GridID, lk$GridID)]; d$country <- lk$country[match(d$GridID, lk$GridID)]
  d <- d[!is.na(d$province), ]
  utils::write.csv(d[, c("GridID", "Year", "country", "province", "obs_actual", "obs_detrended", "sim_actual", "sim_detrended")],
                   file.path(OUT, "matched", sprintf("%s_cell_year.csv", cr)), row.names = FALSE)
  num <- setdiff(names(d), c("GridID", "Year", "province", "country"))
  a <- stats::aggregate(d[, num], by = list(province = d$province, country = d$country, Year = d$Year), FUN = mean)
  a$cells <- as.vector(table(paste(d$province, d$country, d$Year))[paste(a$province, a$country, a$Year)])
  a$crop <- cr; pyears[[cr]] <- a
  log_msg("%-12s obs records %6d (raw sentinels %5d), matched cell-years %6d -> %5d province-years, %3d provinces", cr, pr$n_in, pr$n_raw_sentinel, nrow(d), nrow(a), length(unique(a$province)))
}
py <- do.call(rbind, pyears)
utils::write.csv(py[, c("crop", "country", "province", "Year", "cells", "obs_actual", "obs_detrended", "sim_actual", "sim_detrended")], file.path(OUT, "R1_province_year.csv"), row.names = FALSE)
utils::write.csv(do.call(rbind, prep_log), file.path(OUT, "R1_observation_screening.csv"), row.names = FALSE)

# ---------------------------------------------------------------- fits
run_set <- function(model, ycols, predf, fe) {
  rows <- list(); cfs <- list()
  for (cr in CROPS) {
    preds <- predf(cr)
    a <- py[py$crop == cr, ]; a <- a[stats::complete.cases(a[, c(unname(ycols), preds)]), ]
    units <- c(sort(unique(a$country)), "All countries")
    for (u in units) {
      b <- if (u == "All countries") a else a[a$country == u, ]
      if (!nrow(b)) next
      n <- nrow(b); G <- length(unique(b$province)); ny <- length(unique(b$Year)); k <- length(preds)
      ok <- n >= MIN_N && n >= MIN_PER_K * k && ny >= MIN_YEARS
      for (ser in names(ycols)) {
        ycol <- ycols[[ser]]; f <- NULL; f0 <- NULL; fe1 <- NULL; fe0 <- NULL
        if (ok) {
          keep <- preds[apply(b[, preds, drop = FALSE], 2, stats::sd) > 0]
          f <- fit_model(b[[ycol]], as.matrix(b[, keep, drop = FALSE]), b$province, fe)
          nc <- setdiff(keep, c("co2", "co2_a"))   # CO2 rises with time, so in the actual-value model it also carries the yield trend
          f0 <- if (length(nc) < length(keep) && length(nc) >= 1) fit_model(b[[ycol]], as.matrix(b[, nc, drop = FALSE]), b$province, fe) else NULL
          if (!fe && G >= 2) {   # province fixed effects added: within-province R2 with and without CO2
            fe1 <- fit_model(b[[ycol]], as.matrix(b[, keep, drop = FALSE]), b$province, TRUE)
            fe0 <- if (length(nc) >= 1) fit_model(b[[ycol]], as.matrix(b[, nc, drop = FALSE]), b$province, TRUE) else NULL
          }
        }
        r <- data.frame(model = model, series = ser, crop = cr, country = u, provinces = G, n = n, years = ny, predictors = k, fitted = !is.null(f),
                        R2 = if (!is.null(f)) f$r2 else NA_real_, adj_R2 = if (!is.null(f)) f$adj else NA_real_, F_p = if (!is.null(f)) f$Fp else NA_real_,
                        test = if (!is.null(f)) f$test else NA_character_,
                        R2_without_co2 = if (!is.null(f0)) f0$r2 else NA_real_,
                        R2_within_fe = if (!is.null(fe1)) fe1$r2 else NA_real_, R2_within_fe_without_co2 = if (!is.null(fe0)) fe0$r2 else NA_real_, stringsAsFactors = FALSE)
        r$significance <- stars(r$F_p); r$level <- level(r$F_p)
        if (!is.null(f)) {
          s <- f$slope; sg <- s[f$p[s] < 0.05]
          r$significant_predictors <- if (length(sg)) paste(sprintf("%s (%s)%s", LABEL[sg], ifelse(f$b[sg] > 0, "+", "-"), stars(f$p[sg])), collapse = "; ") else "none"
          r$codes <- if (length(sg)) paste(sprintf("%s%s", CODE[LABEL[sg]], ifelse(f$b[sg] > 0, "+", "-")), collapse = " ") else "none"
          cfs[[length(cfs) + 1L]] <- data.frame(model = model, series = ser, crop = cr, country = u, predictor = s, label = LABEL[s], estimate = f$b[s], se = f$se[s], p = f$p[s], stringsAsFactors = FALSE)
        } else { r$significant_predictors <- ""; r$codes <- "" }
        rows[[length(rows) + 1L]] <- r
      }
    }
  }
  list(tab = do.call(rbind, rows), coef = do.call(rbind, cfs))
}
A <- run_set("A_actual", c(Observed = "obs_actual", Simulated = "sim_actual"), preds_actual, FALSE)
B <- run_set("B_detrended_anomaly", c(Observed = "obs_detrended", Simulated = "sim_detrended"), preds_anomaly, TRUE)
utils::write.csv(A$tab, file.path(OUT, "R1_tableA_actual.csv"), row.names = FALSE)
utils::write.csv(A$coef, file.path(OUT, "R1_tableA_coefficients.csv"), row.names = FALSE)
utils::write.csv(B$tab, file.path(OUT, "R1_tableB_detrended.csv"), row.names = FALSE)
utils::write.csv(B$coef, file.path(OUT, "R1_tableB_coefficients.csv"), row.names = FALSE)

# ---------------------------------------------------------------- LaTeX tables: countries in rows, crops in columns
CROP_ORDER <- c("Maize", "Rice", "Sorghum", "PearlMillet", "Cassava")
tex_esc <- function(x) gsub("&", "\\\\&", gsub("_", "\\\\_", x))
cell <- function(r, bold = FALSE) {
  if (!nrow(r)) return("--")
  if (!r$fitted) return(if (bold) "\\textbf{n.f.}" else "n.f.")
  st <- if (r$significance == "") "$^{\\mathrm{ns}}$" else if (r$significance == ".") "$^{.}$" else paste0("$^{", r$significance, "}$")
  b <- if (bold) "\\bfseries " else ""
  sprintf("\\begin{tabular}[c]{@{}c@{}}%s%.2f%s\\\\{\\tiny %s%s}\\end{tabular}", b, r$R2, st, b, r$codes)
}
make_tex <- function(tab, file) {
  units <- c(sort(setdiff(unique(tab$country), "All countries")), "All countries")
  L <- character(0)
  for (u in units) {
    cells <- character(0)
    for (cr in CROP_ORDER) for (ser in c("Observed", "Simulated"))
      cells <- c(cells, cell(tab[tab$country == u & tab$crop == cr & tab$series == ser, ], bold = (u == "All countries")))
    lab <- if (u == "All countries") paste0("\\textbf{", tex_esc(u), "}") else tex_esc(u)
    L <- c(L, sprintf("%s & %s \\\\", lab, paste(cells, collapse = " & ")), "\\hline")
  }
  L[length(L)] <- paste0(L[length(L)], "%")   # no stray space before \end{tabular}
  writeLines(enc2utf8(L), file, useBytes = TRUE)
}
make_tex(A$tab, file.path(REPORT_TABLES, "t_actual.tex"))
make_tex(B$tab, file.path(REPORT_TABLES, "t_detrended.tex"))

# ---------------------------------------------------------------- console summary
smry <- function(t, nm) {
  for (ser in c("Observed", "Simulated")) {
    f <- t[t$series == ser & t$fitted & t$country != "All countries", ]
    cat(sprintf("\n%s | %s: %d units fitted; significant (p<0.05): %d; median R2 %.3f, median adj R2 %.3f\n", nm, ser, nrow(f), sum(f$F_p < 0.05), stats::median(f$R2), stats::median(f$adj_R2)))
    for (cr in CROPS) { g <- f[f$crop == cr, ]; if (nrow(g)) cat(sprintf("  %-12s fitted %2d, significant %2d, R2 median %.3f range %.3f-%.3f\n", cr, nrow(g), sum(g$F_p < 0.05), stats::median(g$R2), min(g$R2), max(g$R2))) }
    d <- t[t$series == ser & t$country == "All countries" & t$fitted, ]; if (nrow(d)) print(d[, c("crop", "provinces", "n", "R2", "adj_R2", "F_p")], row.names = FALSE)
  }
}
smry(A$tab, "MODEL A actual ~ actual climate"); smry(B$tab, "MODEL B detrended ~ anomalies (province FE, within R2)")
log_msg("done")
