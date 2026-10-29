# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R1_03_numbers_for_report.R
# =============================================================================
# R1_03_numbers_for_report.R - turns the outputs of R1_02, R1_04 and R1_05 into LaTeX macros (numbers_r1.tex) so that
# every number in the Results text of Report 1 comes from the tables and not from typing.
# Macro names: A or B (model) + O or S (observed or simulated) + quantity, for example \AOMedR, \BSDomMaize.
#   Rscript R1_03_numbers_for_report.R

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R1_00_config.R"))
rd <- function(f) utils::read.csv(file.path(OUT, f), stringsAsFactors = FALSE)
A <- rd("R1_tableA_actual.csv"); B <- rd("R1_tableB_detrended.csv"); CA <- rd("R1_tableA_coefficients.csv"); CB <- rd("R1_tableB_coefficients.csv")
SC <- rd("R1_observation_screening.csv"); PY <- rd("R1_province_year.csv")
M <- character(0)
def <- function(name, val) M <<- c(M, sprintf("\\newcommand{\\%s}{%s}", name, val))
f2 <- function(x) sprintf("%.2f", x); f0 <- function(x) format(round(x), big.mark = ",", trim = TRUE)

for (pre in c("A", "B")) for (ser in c("Observed", "Simulated")) {
  p <- paste0(pre, substr(ser, 1, 1))
  t <- (if (pre == "A") A else B); t <- t[t$series == ser, ]; cf <- (if (pre == "A") CA else CB); cf <- cf[cf$series == ser & cf$country != "All countries", ]
  cc <- t[t$country != "All countries", ]; fit <- cc[cc$fitted, ]
  def(paste0(p, "UnitsData"), nrow(cc)); def(paste0(p, "UnitsFit"), nrow(fit)); def(paste0(p, "UnitsSig"), sum(fit$F_p < 0.05)); def(paste0(p, "UnitsSigHi"), sum(fit$F_p < 0.001))
  def(paste0(p, "MedR"), f2(stats::median(fit$R2))); def(paste0(p, "MedAdj"), f2(stats::median(fit$adj_R2)))
  def(paste0(p, "MinR"), f2(min(fit$R2))); def(paste0(p, "MaxR"), f2(max(fit$R2)))
  if (pre == "A") {
    def(paste0(p, "MedNoCO"), f2(stats::median(fit$R2_without_co2, na.rm = TRUE)))
    def(paste0(p, "MedFE"), f2(stats::median(fit$R2_within_fe, na.rm = TRUE))); def(paste0(p, "MedFENoCO"), f2(stats::median(fit$R2_within_fe_without_co2, na.rm = TRUE)))
    def(paste0(p, "UnitsNoCoOverTwenty"), sum(fit$R2_without_co2 > 0.20, na.rm = TRUE))
  }
  for (cr in CROPS) {
    g <- fit[fit$crop == cr, ]; d <- t[t$crop == cr & t$country == "All countries", ]
    def(paste0(p, "Fit", cr), nrow(g)); def(paste0(p, "Sig", cr), sum(g$F_p < 0.05))
    def(paste0(p, "Med", cr), f2(stats::median(g$R2))); def(paste0(p, "Min", cr), f2(min(g$R2))); def(paste0(p, "Max", cr), f2(max(g$R2)))
    def(paste0(p, "Dom", cr), f2(d$R2))
    if (pre == "A") { def(paste0(p, "MedNoCO", cr), f2(stats::median(g$R2_without_co2, na.rm = TRUE))); def(paste0(p, "DomNoCO", cr), f2(d$R2_without_co2)) }
  }
  for (lab in unique(cf$label)) {
    h <- cf[cf$label == lab, ]; nm <- gsub("[^A-Za-z]", "", lab)
    def(paste0(p, nm, "Sig"), sum(h$p < 0.05)); def(paste0(p, nm, "Pos"), sum(h$p < 0.05 & h$estimate > 0)); def(paste0(p, nm, "Neg"), sum(h$p < 0.05 & h$estimate < 0)); def(paste0(p, nm, "N"), nrow(h))
  }
}
# simulated minus observed, unit by unit
for (pre in c("A", "B")) {
  t <- if (pre == "A") A else B
  o <- t[t$series == "Observed" & t$fitted & t$country != "All countries", ]; s <- t[t$series == "Simulated" & t$fitted & t$country != "All countries", ]
  m <- merge(o, s, by = c("crop", "country"), suffixes = c("_o", "_s"))
  def(paste0(pre, "SimHigher"), sum(m$R2_s > m$R2_o)); def(paste0(pre, "UnitsPaired"), nrow(m))
  def(paste0(pre, "MedDiff"), f2(stats::median(m$R2_s - m$R2_o)))
}
for (cr in CROPS) { g <- PY[PY$crop == cr, ]; def(paste0("PYN", cr), f0(nrow(g))); def(paste0("PYProv", cr), length(unique(g$province))); def(paste0("PYCtry", cr), length(unique(g$country))) }
def("PYNAll", f0(nrow(PY)))
def("ScreenRecords", f0(sum(SC$records))); def("ScreenZeros", f0(sum(SC$raw_sentinel_removed))); def("ScreenKept", f0(sum(SC$records_kept)))
def("ScreenZeroPct", sprintf("%.1f", 100 * sum(SC$raw_sentinel_removed) / sum(SC$records)))

# ---- time series (R1_04): "Reported" (grid-level observations aggregated) and FAOSTAT, each against the simulation
f <- file.path(OUT, "R1_timeseries_metrics.csv")
if (file.exists(f)) {
  ts <- utils::read.csv(f, stringsAsFactors = FALSE)
  for (ref in c("Reported", "FAOSTAT", "Reported vs FAOSTAT")) {
    tag <- c(Reported = "TS", FAOSTAT = "FA", `Reported vs FAOSTAT` = "RF")[[ref]]
    w <- ts[ts$unit == "West Africa" & ts$reference == ref, ]
    for (i in seq_len(nrow(w))) { cr <- w$crop[i]
      def(paste0(tag, "r", cr), f2(w$r[i])); def(paste0(tag, "rdet", cr), f2(w$r_detrended[i])); def(paste0(tag, "d", cr), f2(w$d[i])); def(paste0(tag, "nrmse", cr), sprintf("%.0f", w$nrmse[i]))
      def(paste0(tag, "years", cr), w$years[i]); def(paste0(tag, "refMean", cr), f0(w$obs_mean[i])); def(paste0(tag, "simMean", cr), f0(w$sim_mean[i]))
      def(paste0(tag, "pbias", cr), sprintf("%.0f", w$pbias[i])); def(paste0(tag, "refCV", cr), sprintf("%.0f", w$obs_cv[i])); def(paste0(tag, "simCV", cr), sprintf("%.0f", w$sim_cv[i])) }
    cn <- ts[ts$unit != "West Africa" & ts$reference == ref, ]
    def(paste0(tag, "ctryN"), nrow(cn)); def(paste0(tag, "ctryRpos"), sum(cn$r > 0, na.rm = TRUE)); def(paste0(tag, "ctryRsig"), sum(cn$r > 0 & cn$p < 0.05, na.rm = TRUE))
    def(paste0(tag, "ctryMedR"), f2(stats::median(cn$r, na.rm = TRUE))); def(paste0(tag, "ctryMedD"), f2(stats::median(cn$d, na.rm = TRUE)))
    for (cr in CROPS) { g <- cn[cn$crop == cr, ]; def(paste0(tag, "ctryMedR", cr), f2(stats::median(g$r, na.rm = TRUE))); def(paste0(tag, "ctryMedD", cr), f2(stats::median(g$d, na.rm = TRUE))); def(paste0(tag, "ctryN", cr), nrow(g)) }
  }
}

# ---- mean yield maps and box plots (R1_07) and calibrated parameters (R1_08)
f <- file.path(OUT, "R1_mean_yield_summary.csv")
if (file.exists(f)) {
  my <- utils::read.csv(f, stringsAsFactors = FALSE)
  for (i in seq_len(nrow(my))) { cr <- my$crop[i]
    def(paste0("MYcells", cr), f0(my$cells[i])); def(paste0("MYobsMean", cr), f0(my$obs_mean[i])); def(paste0("MYsimMean", cr), f0(my$sim_mean[i]))
    def(paste0("MYobsMed", cr), f0(my$obs_median[i])); def(paste0("MYsimMed", cr), f0(my$sim_median[i])); def(paste0("MYdiffMed", cr), sprintf("%.0f", my$diff_median_pct[i]))
    def(paste0("MYwithin", cr), sprintf("%.0f", my$share_within_25pct[i])); def(paste0("MYr", cr), f2(my$r_cells[i]))
    def(paste0("MYobsQa", cr), f0(my$obs_q1[i])); def(paste0("MYobsQb", cr), f0(my$obs_q3[i])); def(paste0("MYsimQa", cr), f0(my$sim_q1[i])); def(paste0("MYsimQb", cr), f0(my$sim_q3[i])) }
}
f <- file.path(OUT, "R1_calibrated_parameters_by_unit.csv")
if (file.exists(f)) {
  cp <- utils::read.csv(f, stringsAsFactors = FALSE, encoding = "UTF-8")
  for (cr in CROPS) {
    x <- cp[cp$crop == cr & !duplicated(cp$region[cp$crop == cr]), ]
    x <- cp[cp$crop == cr, ]; x <- x[!duplicated(x$region), ]
    lim <- if (cr == "Cassava") 20 else 30
    def(paste0("CPunits", cr), nrow(x)); def(paste0("CPoffMed", cr), sprintf("%.0f", stats::median(x$sow_offset, na.rm = TRUE)))
    def(paste0("CPoffBound", cr), sprintf("%.0f", 100 * mean(abs(x$sow_offset) >= lim, na.rm = TRUE))); def(paste0("CPoffLim", cr), lim)
    def(paste0("CPnfMed", cr), f2(stats::median(x$fert_factor, na.rm = TRUE)))
    def(paste0("CPnfLow", cr), sprintf("%.0f", 100 * mean(x$fert_factor <= 0.75, na.rm = TRUE))); def(paste0("CPnfHigh", cr), sprintf("%.0f", 100 * mean(x$fert_factor >= 1.25, na.rm = TRUE)))
  }
}

# ---- calibration accuracy (R1_08) and simulated mean yield in all cells (R1_09)
f <- file.path(OUT, "R1_calibrated_parameters_by_unit.csv")
if (file.exists(f)) {
  cp <- utils::read.csv(f, stringsAsFactors = FALSE, encoding = "UTF-8")
  for (cr in CROPS) { x <- cp[cp$crop == cr, ]; x <- x[!duplicated(x$region), ]
    def(paste0("CAd", cr), f2(stats::median(x$d, na.rm = TRUE))); def(paste0("CAr", cr), f2(stats::median(x$r, na.rm = TRUE)))
    def(paste0("CAnrmse", cr), sprintf("%.0f", stats::median(x$nRMSE, na.rm = TRUE))); def(paste0("CAdHalf", cr), sprintf("%.0f", 100 * mean(x$d > 0.5, na.rm = TRUE)))
    def(paste0("CArNeg", cr), sprintf("%.0f", 100 * mean(x$r < 0, na.rm = TRUE))) }
}
f <- file.path(OUT, "R1_simulated_mean_all_cells_summary.csv")
if (file.exists(f)) {
  sa <- utils::read.csv(f, stringsAsFactors = FALSE)
  for (i in seq_len(nrow(sa))) { cr <- sa$crop[i]
    def(paste0("SAcells", cr), f0(sa$cells_simulated[i])); def(paste0("SAobs", cr), f0(sa$cells_with_reported_yield[i])); def(paste0("SAnoobs", cr), f0(sa$cells_without_reported_yield[i]))
    def(paste0("SAmed", cr), f0(sa$median_all[i])); def(paste0("SAqa", cr), f0(sa$q1_all[i])); def(paste0("SAqb", cr), f0(sa$q3_all[i])); def(paste0("SAmedNo", cr), f0(sa$median_without_reported[i])) }
}

# ---- grid-level significance (R1_10)
f <- file.path(OUT, "R1_grid_significance_summary.csv")
if (file.exists(f)) {
  gsm <- utils::read.csv(f, stringsAsFactors = FALSE)
  for (i in seq_len(nrow(gsm))) { x <- gsm[i, ]; tag <- paste0("GS", x$model, substr(x$series, 1, 1))
    def(paste0(tag, "n", x$crop), f0(x$grids)); def(paste0(tag, "pfive", x$crop), sprintf("%.0f", x$p05)); def(paste0(tag, "pone", x$crop), sprintf("%.0f", x$p01))
    def(paste0(tag, "pthou", x$crop), sprintf("%.0f", x$p001)); def(paste0(tag, "rsq", x$crop), f2(x$median_R2)); def(paste0(tag, "yrs", x$crop), sprintf("%.0f", x$median_years)) }
}
f <- file.path(OUT, "R1_cell_metrics_summary.csv")
if (file.exists(f)) {
  cm <- utils::read.csv(f, stringsAsFactors = FALSE)
  for (i in seq_len(nrow(cm))) { cr <- cm$crop[i]
    def(paste0("CMcells", cr), f0(cm$cells[i])); def(paste0("CMd", cr), f2(cm$d_median[i])); def(paste0("CMr", cr), f2(cm$r_median[i])); def(paste0("CMnrmse", cr), sprintf("%.0f", cm$nrmse_median[i]))
    def(paste0("CMrpos", cr), sprintf("%.0f", cm$r_positive_pct[i])) }
  def("CMminYears", cm$min_years[1])
}
writeLines(M, file.path(REPORT_TABLES, "numbers_r1.tex"))
log_msg("wrote %d macros to %s", length(M), file.path(REPORT_TABLES, "numbers_r1.tex"))
