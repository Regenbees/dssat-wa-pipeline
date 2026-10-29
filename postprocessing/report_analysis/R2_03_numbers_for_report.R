# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R2_03_numbers_for_report.R
# =============================================================================
# R2_03_numbers_for_report.R - turns the outputs of R2_01 into LaTeX macros (tables/numbers_r2.tex) so that every number in the
# text of Report 2 comes from the result tables and not from typing. Macro names: quantity + crop, e.g. \PctMaize, \SigNegRice.
#   Rscript R2_03_numbers_for_report.R

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R2_00_config.R"))
suppressMessages(library(data.table))
M <- character(0)
def <- function(name, val) M <<- c(M, sprintf("\\newcommand{\\%s}{%s}", name, val))
f0 <- function(x) format(round(x), big.mark = ",", trim = TRUE)
f1 <- function(x) sprintf("%.1f", x)
s1 <- function(x) sub("-", "$-$", sprintf("%+.1f", x), fixed = TRUE)    # signed, one decimal
a1 <- function(x) sprintf("%.1f", abs(x))
pc <- function(x) sprintf("%.0f", 100 * x)
lk <- fread(LOOKUP, encoding = "UTF-8")
summ <- list(); ctry <- list()
for (cr in CROPS) {
  G <- fread(file.path(OUT2, sprintf("%s_grid_stats.csv", cr)))[productive == TRUE]
  C <- fread(file.path(OUT2, sprintf("%s_country.csv", cr)))
  MM <- fread(file.path(OUT2, sprintf("%s_member_means.csv", cr)))
  TS <- fread(file.path(OUT2, sprintf("%s_ts_domain.csv", cr)))
  wa <- C[country == "West Africa"]; cc <- C[country != "West Africa" & grids >= 5]
  def(paste0("NGrid", cr), f0(nrow(G)))
  def(paste0("Fac", cr), f0(wa$factual)); def(paste0("Cou", cr), f0(wa$counterfactual)); def(paste0("Diff", cr), f0(abs(wa$diff)))
  def(paste0("Pct", cr), a1(wa$pct)); def(paste0("PctLo", cr), s1(wa$pct_lo)); def(paste0("PctHi", cr), s1(wa$pct_hi))
  def(paste0("PctSigned", cr), s1(wa$pct)); def(paste0("DiffSigned", cr), paste0(if (wa$diff < 0) "$-$" else "+", f0(abs(wa$diff))))
  e <- MM[period == "early", .(m = mean(m)), by = scenario]; pe <- 100 * (e[scenario == "factual", m] / e[scenario == "counterfactual", m] - 1)
  def(paste0("PctEarly", cr), a1(pe))
  # share of productive grids with a significant difference
  sg <- G[p_diff < 0.05]
  def(paste0("SigNeg", cr), pc(mean(G$p_diff < 0.05 & G$diff_recent < 0, na.rm = TRUE))); def(paste0("SigPos", cr), pc(mean(G$p_diff < 0.05 & G$diff_recent > 0, na.rm = TRUE)))
  def(paste0("SigNone", cr), pc(mean(G$p_diff >= 0.05, na.rm = TRUE)))
  def(paste0("GridPLow", cr), s1(quantile(G$pct_recent, .10, na.rm = TRUE))); def(paste0("GridPHigh", cr), s1(quantile(G$pct_recent, .90, na.rm = TRUE)))
  def(paste0("GridMed", cr), s1(median(G$pct_recent, na.rm = TRUE)))
  def(paste0("GridNeg", cr), pc(mean(G$diff_recent < 0, na.rm = TRUE)))
  def(paste0("CVF", cr), pc(mean(G$cv_F, na.rm = TRUE))); def(paste0("CVN", cr), pc(mean(G$cv_N, na.rm = TRUE)))
  def(paste0("LowF", cr), pc(mean(G$low_F, na.rm = TRUE))); def(paste0("LowN", cr), pc(mean(G$low_N, na.rm = TRUE)))
  def(paste0("FailF", cr), f1(100 * mean(G$fail_F_recent, na.rm = TRUE))); def(paste0("FailN", cr), f1(100 * mean(G$fail_N_recent, na.rm = TRUE)))
  # change of the gap over time: first and last ten harvest years of the series
  g10 <- function(y) { a <- TS[year %in% y & scenario == "factual", mean(mean)]; b <- TS[year %in% y & scenario == "counterfactual", mean(mean)]; 100 * (a / b - 1) }
  def(paste0("GapFirst", cr), s1(g10(1961:1970))); def(paste0("GapLast", cr), s1(g10(2009:2018)))
  w <- dcast(TS[, .(year, scenario, mean)], year ~ scenario, value.var = "mean"); w[, d := 100 * (factual / counterfactual - 1)]
  def(paste0("GapSlope", cr), s1(10 * coef(lm(d ~ year, w))[2]))
  # countries
  def(paste0("CtryN", cr), nrow(cc)); def(paste0("CtryNeg", cr), sum(cc$pct_hi < 0)); def(paste0("CtryPos", cr), sum(cc$pct_lo > 0)); def(paste0("CtryZero", cr), sum(cc$pct_lo <= 0 & cc$pct_hi >= 0))
  lo <- cc[which.min(pct)]; hi <- cc[which.max(pct)]
  def(paste0("CtryMinName", cr), lo$country); def(paste0("CtryMin", cr), s1(lo$pct)); def(paste0("CtryMaxName", cr), hi$country); def(paste0("CtryMax", cr), s1(hi$pct))
  # members: share of realization pairs where the factual realization mean is above the counterfactual one is not defined (different runs); use ensemble spread
  r <- MM[period == "recent"]
  def(paste0("EnsSDF", cr), f0(sd(r[scenario == "factual", m]))); def(paste0("EnsSDN", cr), f0(sd(r[scenario == "counterfactual", m])))
  summ[[cr]] <- data.table(crop = cr, grids = nrow(G), fac = wa$factual, cou = wa$counterfactual, pct = wa$pct, lo = wa$pct_lo, hi = wa$pct_hi, early = pe)
}
W <- fread(file.path(OUT2, "w5e5_comparison.csv"))
for (i in seq_len(nrow(W))) { cr <- W$crop[i]; def(paste0("WBias", cr), s1(W$bias_pct[i])); def(paste0("WR", cr), sprintf("%.2f", W$r_grids[i])); def(paste0("WGrids", cr), f0(W$grids[i])) }
def("WBiasMin", s1(min(W$bias_pct))); def("WBiasMax", s1(max(W$bias_pct))); def("WRMin", sprintf("%.2f", min(W$r_grids))); def("WRMax", sprintf("%.2f", max(W$r_grids)))
# agreement with the W5E5 simulation (R2_04) and probability of low and high seasons (R2_05)
AG <- fread(file.path(OUT2, "agreement_metrics.csv"))
for (i in seq_len(nrow(AG))) { cr <- AG$crop[i]
  def(paste0("AgrR", cr), sprintf("%.2f", AG$r_grid[i])); def(paste0("AgrD", cr), sprintf("%.2f", AG$d_grid[i])); def(paste0("AgrBias", cr), s1(AG$bias_pct[i]))
  def(paste0("AgrRmse", cr), f0(AG$rmse_grid[i])); def(paste0("AgrSeriesR", cr), sub("-", "$-$", sprintf("%.2f", AG$r_domain_series[i]), fixed = TRUE))
  def(paste0("AgrSeriesRDet", cr), sub("-", "$-$", sprintf("%.2f", AG$r_domain_series_detrended[i]), fixed = TRUE)) }
for (cr in CROPS) { P <- fread(file.path(OUT2, sprintf("%s_prob_grid.csv", cr)))
  def(paste0("ProbLowF", cr), pc(mean(P$below_p10_F))); def(paste0("ProbMedF", cr), pc(mean(P$above_p50_F))); def(paste0("ProbHighF", cr), pc(mean(P$above_p90_F)))
  def(paste0("ProbLowUp", cr), pc(mean(P$d_below_p10 > 5))); def(paste0("ProbMedDown", cr), pc(mean(P$d_above_p50 < -5))); def(paste0("ProbMedUp", cr), pc(mean(P$d_above_p50 > 5)))
  def(paste0("ProbHighUp", cr), pc(mean(P$d_above_p90 > 5))) }
# overall counts
def("NMembers", "50"); def("YearsRecent", "1990 to 2018"); def("YearsEarly", "1961 to 1989")
writeLines(enc2utf8(M), file.path(R2_TABLES, "numbers_r2.tex"), useBytes = TRUE)
S <- rbindlist(summ); print(S); cat(length(M), "macros written\n")
