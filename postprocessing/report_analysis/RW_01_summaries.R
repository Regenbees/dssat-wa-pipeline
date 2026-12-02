# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : reports_work/codes/RW_01_summaries.R
# =============================================================================
# Reads every report database once (database_reports/<run>/<Crop>/<Crop>_grid_year_<scenario>.csv.gz) and writes the
# compact summaries that all figures of Reports 2, 3 and 4 use (summaries/):
#   cell_<run>_<Crop>_<scen>.csv.gz     per realization (gcm) and cell: mean yield and failure share of the recent period
#                                       (1990-2018), the early period (1961-1989) and 1979-2017; interannual CV (recent)
#   domain_year_<run>_<Crop>_<scen>.csv per realization and harvest year: mean yield over productive cells, per country and West Africa
#   dist_<run>_<Crop>_<scen>.csv        histogram of seasonal yields (productive cells, recent period; W5E5 1979-2017), per country
#                                       and West Africa, pooled over realizations
#   productive_cells.csv                productive cells per crop (standard run, hist-nat ensemble mean of the recent period >= MIN_YIELD)
# Yield of a failed season is 0 and stays in the means. Existing files are kept unless --force.
#
#   LANG=en_US.UTF-8 Rscript RW_01_summaries.R [--force] [--runs=standard,co2_284]

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1])) else getwd() })
source(file.path(.sd, "RW_00_config.R"))
args <- commandArgs(trailingOnly = TRUE); FORCE <- "--force" %in% args
sel <- sub("^--runs=", "", grep("^--runs=", args, value = TRUE)); runs <- if (length(sel)) strsplit(sel, ",")[[1]] else RUNS
lk <- lookup()[, .(GridID, country)]

# productive cells from the standard hist-nat ensemble
pf <- file.path(SUMM, "productive_cells.csv")
if (!file.exists(pf) || FORCE) {
  P <- rbindlist(lapply(CROPS, function(cr) {
    d <- fread(db_file("standard", cr, "hist-nat"), select = c("GridID", "Yield", "gcm", "year"))[year %in% P_RECENT]
    m <- d[, .(m = mean(Yield)), by = .(gcm, GridID)][, .(mean_histnat_recent = mean(m)), by = GridID]
    m[, `:=`(crop = cr, productive = mean_histnat_recent >= MIN_YIELD[[cr]])]; m }))
  fwrite(P, pf); log_msg("productive cells: %s", paste(sprintf("%s %d", CROPS, sapply(CROPS, function(cr) P[crop == cr, sum(productive)])), collapse = ", "))
}
PROD <- fread(pf)

for (run in runs) for (cr in CROPS) for (sc in SCENS) {
  f <- db_file(run, cr, sc); if (!file.exists(f)) next
  tag <- sprintf("%s_%s_%s", run, cr, sc)
  outs <- file.path(SUMM, c(sprintf("cell_%s.csv.gz", tag), sprintf("domain_year_%s.csv", tag), sprintf("dist_%s.csv", tag)))
  if (all(file.exists(outs)) && !FORCE) next
  d <- fread(f, select = c("GridID", "Yield", "gcm", "year"))
  w5 <- sc == "w5e5"
  # 1 per realization and cell
  C <- d[, .(m_recent = if (w5) NA_real_ else mean(Yield[year %in% P_RECENT]),
             fail_recent = if (w5) NA_real_ else mean(Yield[year %in% P_RECENT] <= 0),
             m_early = if (w5) NA_real_ else mean(Yield[year %in% P_EARLY]),
             m_7917 = mean(Yield[year %in% P_W5E5]),
             fail_7917 = mean(Yield[year %in% P_W5E5] <= 0),
             cv_recent = { y <- if (w5) Yield[year %in% P_W5E5] else Yield[year %in% P_RECENT]; m <- mean(y); if (is.finite(m) && m > 0) sd(y) / m else NA_real_ }),
         by = .(gcm, GridID)]
  fwrite(C, outs[1])
  # 2 country and domain series over productive cells
  pc <- PROD[crop == cr & productive == TRUE, GridID]
  dp <- merge(d[GridID %in% pc], lk, by = "GridID")
  Y <- rbind(dp[, .(yield = mean(Yield), cells = .N), by = .(gcm, country, year)],
             dp[, .(yield = mean(Yield), cells = .N, country = "West Africa"), by = .(gcm, year)])
  fwrite(Y, outs[2])
  # 3 distribution of seasonal yields
  yrs <- if (w5) P_W5E5 else P_RECENT
  b <- BIN[[cr]]; dp <- dp[year %in% yrs]; dp[, bin := floor(Yield / b) * b]
  H <- rbind(dp[, .(n = .N), by = .(country, bin)], dp[, .(n = .N, country = "West Africa"), by = bin])
  fwrite(H, outs[3])
  log_msg("%-14s %-12s %-10s %9d rows, %3d gcm", run, cr, sc, nrow(d), uniqueN(d$gcm))
  rm(d, dp); invisible(gc())
}
log_msg("done")
