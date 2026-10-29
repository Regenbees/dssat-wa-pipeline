# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R2_01_ensemble_statistics.R
# =============================================================================
# R2_01_ensemble_statistics.R - factual (historical + ssp245) against counterfactual (hist-nat) yield, MIROC, 50 realizations each.
# Reads transfer/database/<Crop>/<Crop>_grid_year_<scenario>.csv. Yield is the simulated yield of the harvest year, a failed season is 0
# and is kept in the means (mean yield includes failures); the frequency of failed seasons is reported separately.
#
# Per crop it writes (transfer/results_report2):
#   <Crop>_grid_stats.csv      per productive grid: ensemble mean factual and counterfactual (recent period and early period), difference,
#                              percent difference, Welch t-test over the 50 + 50 realization means, failure frequency, CV, low-yield frequency
#   <Crop>_ts_domain.csv       per year and scenario: mean over productive grids of the ensemble mean, 5th and 95th percentile over realizations
#   <Crop>_country.csv         per country: factual and counterfactual mean (recent period), difference and 90 % bootstrap interval over realizations
#   <Crop>_member_means.csv    domain mean of every realization (recent and early period) for both scenarios
#   w5e5_comparison.csv        factual ensemble 1979-2017 against the W5E5 final run, per crop
#
#   Rscript R2_01_ensemble_statistics.R [crop1,crop2]

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R2_00_config.R"))
suppressMessages(library(data.table))
args <- commandArgs(trailingOnly = TRUE)
if (length(args)) CROPS <- intersect(CROPS, strsplit(args[1], ",")[[1]])
set.seed(1)
lk <- fread(LOOKUP, encoding = "UTF-8")
cmp <- list()

for (cr in CROPS) {
  t0 <- Sys.time()
  rd <- function(sc) { d <- fread(file.path(DB_DIR, cr, sprintf("%s_grid_year_%s.csv", cr, SCEN[[sc]])), select = c("GridID", "Yield", "gcm", "year"))
                       d[year %in% YEARS_ALL] }
  F <- rd("factual"); N <- rd("counter")
  gcmsF <- sort(unique(F$gcm)); gcmsN <- sort(unique(N$gcm)); grids <- sort(union(unique(F$GridID), unique(N$GridID)))
  log2_msg("%-12s factual %d rows, counterfactual %d rows, %d grids, %d + %d realizations", cr, nrow(F), nrow(N), length(grids), length(gcmsF), length(gcmsN))

  # member x grid period means and failure frequencies
  pm <- function(D, yrs) D[year %in% yrs, .(m = mean(Yield), fail = mean(Yield <= 0)), by = .(gcm, GridID)]
  FR <- pm(F, P_RECENT); NR <- pm(N, P_RECENT); FE <- pm(F, P_EARLY); NE <- pm(N, P_EARLY)

  # ensemble statistics per grid
  agg <- function(P, tag) { x <- P[, .(a = mean(m), b = sd(m), c = mean(fail)), by = GridID]; setnames(x, c("a", "b", "c"), paste0(c("mean_", "sd_", "fail_"), tag)); x }
  G <- Reduce(function(a, b) merge(a, b, by = "GridID", all = TRUE), list(agg(FR, "F_recent"), agg(NR, "N_recent"), agg(FE, "F_early"), agg(NE, "N_early")))
  # Welch t-test over realization means, recent period
  tt <- FR[, .(n_F = .N, mF = mean(m), vF = var(m)), by = GridID]; tn <- NR[, .(n_N = .N, mN = mean(m), vN = var(m)), by = GridID]
  T <- merge(tt, tn, by = "GridID")
  T[, se := sqrt(vF / n_F + vN / n_N)]
  T[, tval := (mF - mN) / se]
  T[, df := (vF / n_F + vN / n_N)^2 / ((vF / n_F)^2 / (n_F - 1) + (vN / n_N)^2 / (n_N - 1))]
  T[, p := 2 * pt(-abs(tval), df)]
  T[!is.finite(p), p := ifelse(abs(mF - mN) < 1e-9, 1, 0)]
  G <- merge(G, T[, .(GridID, p_diff = p)], by = "GridID", all.x = TRUE)
  G[, diff_recent := mean_F_recent - mean_N_recent]
  G[, pct_recent := 100 * diff_recent / mean_N_recent]
  G[, diff_early := mean_F_early - mean_N_early]
  G[, pct_early := 100 * diff_early / mean_N_early]
  G[, productive := mean_N_recent >= MIN_YIELD[[cr]]]

  # interannual variability and low-yield frequency (recent period, per grid, pooled over realizations)
  cvf <- function(D) D[year %in% P_RECENT, .(cv = { m <- mean(Yield); if (m > 0) sd(Yield) / m else NA_real_ }), by = .(gcm, GridID)][, .(cv = mean(cv, na.rm = TRUE)), by = GridID]
  G <- merge(G, setnames(cvf(F), "cv", "cv_F"), by = "GridID", all.x = TRUE); G <- merge(G, setnames(cvf(N), "cv", "cv_N"), by = "GridID", all.x = TRUE)
  thr <- N[year %in% P_RECENT, .(thr = quantile(Yield, 0.10)), by = GridID]    # 10th percentile of the counterfactual yields of the grid
  lowf <- merge(F[year %in% P_RECENT], thr, by = "GridID")[, .(low_F = mean(Yield <= thr)), by = GridID]
  lown <- merge(N[year %in% P_RECENT], thr, by = "GridID")[, .(low_N = mean(Yield <= thr)), by = GridID]
  G <- merge(G, lowf, by = "GridID", all.x = TRUE); G <- merge(G, lown, by = "GridID", all.x = TRUE)
  G[, c("lon", "lat", "country") := .(lk$lon[match(GridID, lk$GridID)], lk$lat[match(GridID, lk$GridID)], lk$country[match(GridID, lk$GridID)])]
  fwrite(G, file.path(OUT2, sprintf("%s_grid_stats.csv", cr)))
  prod_ids <- G[productive == TRUE, GridID]

  # domain time series (productive grids)
  ts1 <- function(D, sc) { x <- D[GridID %in% prod_ids, .(y = mean(Yield)), by = .(gcm, year)]
                           x[, .(scenario = sc, mean = mean(y), p05 = quantile(y, .05), p95 = quantile(y, .95), min = min(y), max = max(y)), by = year] }
  ts <- rbind(ts1(F, "factual"), ts1(N, "counterfactual")); ts[, crop := cr]
  fwrite(ts, file.path(OUT2, sprintf("%s_ts_domain.csv", cr)))

  # realization means (domain, productive grids)
  mm <- rbind(FR[GridID %in% prod_ids, .(period = "recent", scenario = "factual", m = mean(m)), by = gcm], NR[GridID %in% prod_ids, .(period = "recent", scenario = "counterfactual", m = mean(m)), by = gcm],
              FE[GridID %in% prod_ids, .(period = "early", scenario = "factual", m = mean(m)), by = gcm], NE[GridID %in% prod_ids, .(period = "early", scenario = "counterfactual", m = mean(m)), by = gcm])
  mm[, crop := cr]; fwrite(mm, file.path(OUT2, sprintf("%s_member_means.csv", cr)))

  # country level: mean over productive grids of the country, per realization; difference with bootstrap over realizations
  ctry <- function(P, sc) { x <- P[GridID %in% prod_ids]; x[, country := lk$country[match(GridID, lk$GridID)]]; x[, .(m = mean(m)), by = .(gcm, country)][, scenario := sc][] }
  cF <- ctry(FR, "factual"); cN <- ctry(NR, "counterfactual")
  rows <- list()
  for (u in c(sort(unique(cF$country)), "West Africa")) {
    f <- if (u == "West Africa") mm[scenario == "factual" & period == "recent", m] else cF[country == u, m]
    n <- if (u == "West Africa") mm[scenario == "counterfactual" & period == "recent", m] else cN[country == u, m]
    if (length(f) < 10 || length(n) < 10) next
    bs <- replicate(1000, { a <- mean(sample(f, replace = TRUE)); b <- mean(sample(n, replace = TRUE)); 100 * (a - b) / b })
    rows[[length(rows) + 1L]] <- data.frame(crop = cr, country = u, grids = if (u == "West Africa") length(prod_ids) else sum(lk$country[match(prod_ids, lk$GridID)] == u),
                                            factual = mean(f), counterfactual = mean(n), diff = mean(f) - mean(n), pct = 100 * (mean(f) - mean(n)) / mean(n),
                                            pct_lo = unname(quantile(bs, 0.05)), pct_hi = unname(quantile(bs, 0.95)), stringsAsFactors = FALSE)
  }
  fwrite(do.call(rbind, rows), file.path(OUT2, sprintf("%s_country.csv", cr)))

  # factual ensemble against the W5E5 final run (1979-2017), per grid
  w <- fread(file.path(FINAL_SIM, cr, sprintf("%s_grid_year_sim_obs.csv", cr)), select = c("GridID", "Year", "sim", "outlier"))
  w <- w[Year >= 1979 & Year <= 2017, .(w5e5 = mean(sim)), by = GridID]
  fm <- F[year >= 1979 & year <= 2017, .(miroc = mean(Yield)), by = GridID]
  x <- merge(w, fm, by = "GridID"); x <- x[GridID %in% prod_ids]
  cmp[[cr]] <- data.table(crop = cr, grids = nrow(x), w5e5_mean = mean(x$w5e5), miroc_factual_mean = mean(x$miroc), bias_pct = 100 * (mean(x$miroc) - mean(x$w5e5)) / mean(x$w5e5),
                          r_grids = cor(x$w5e5, x$miroc))
  log2_msg("%-12s done in %.1f min | productive grids %d | domain mean factual %.0f, counterfactual %.0f kg/ha (%+.1f %%)", cr, as.numeric(difftime(Sys.time(), t0, units = "mins")),
           length(prod_ids), mean(mm[scenario == "factual" & period == "recent", m]), mean(mm[scenario == "counterfactual" & period == "recent", m]),
           100 * (mean(mm[scenario == "factual" & period == "recent", m]) / mean(mm[scenario == "counterfactual" & period == "recent", m]) - 1))
}
fwrite(rbindlist(cmp), file.path(OUT2, "w5e5_comparison.csv"))
log2_msg("done")
