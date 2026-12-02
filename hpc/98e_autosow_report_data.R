# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-24
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/98e_autosow_report_data.R
# =============================================================================
# DATA OF THE AUTOMATIC-SOWING REPORT (Report 5), in one small folder that is copied to the Mac (reports_work/codes/RW_80_*).
# Reads only (no simulation):
#   calibration_db/autoplant/<Crop>_autosow_{calib,adapt}_cells.csv   setting of every automatically sown cell (calibration / adaptation)
#   results_autoplant/<set>/<Crop>/cell/                               choice per cell of the 18-setting tuning, split-sample check
#   inputs/sowing/sowing_window_fao_2026.csv                           FAO sowing date and window of every cell
#   results_finalrun/validation/<Crop>_grid_year_sim_obs.csv           fixed-date W5E5 run with the observed yields
#   database_reports/{standard,autosow_std,adapt_autosow}/<Crop>/<Crop>_grid_year_<scenario>.csv.gz   (column sowing_doy)
# Writes <out> (default database_reports/autosow_report_data):
#   cells.csv            one row per crop and cell: FAO date and window, fixed calibrated sowing day, calibration and adaptation setting
#                        and its window (first and last day, exactly as apply_auto_cells builds it), how the setting was chosen
#   sowing_cells.csv     per crop, run, scenario, period and cell: seasons, sowing day (median, 10/25/75/90th percentile), share of
#                        seasons sown on the first day / inside / on the last day (forced) / outside the window / not sown, mean yield
#   sowing_country_year.csv   per crop, run, scenario, country and year: median and mean sowing day, share sown on the first and the last
#                        day of the window, mean yield (cells and realizations pooled)
#   accuracy.csv         fixed date and automatic sowing against the observed yields (W5E5), all cells and per country
#   factual_counterfactual.csv   factual (historical) against counterfactual (hist-nat) yield of every run, as Table 1 of Report 2
#   tuning/<Crop>_*      copies of the tuning outputs (CELL_AUTOSOW, cell_crossval, cell_assembled_by_zone, CELL_WINDOW_SUMMARY)
#   README.txt
#   Rscript scripts/98e_autosow_report_data.R <PKG_ROOT> [--out=database_reports/autosow_report_data] [--set=window_fao]
suppressMessages(library(data.table))
args <- commandArgs(trailingOnly = TRUE); pos <- args[!startsWith(args, "--")]
getarg <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
PKG <- normalizePath(if (length(pos)) pos[1] else "."); SET <- getarg("set", "window_fao")
OUT <- getarg("out", file.path(PKG, "database_reports", "autosow_report_data")); dir.create(file.path(OUT, "tuning"), recursive = TRUE, showWarnings = FALSE)
DB <- file.path(PKG, "database_reports")
source(file.path(PKG, "R", "pipeline.R")); load_autocal(file.path(PKG, "R"))           # compute_all_metrics()
log_msg <- function(...) { cat(format(Sys.time(), "%H:%M:%S"), sprintf(...), "\n"); flush.console() }
CROPS <- c("Maize", "Rice", "Sorghum", "PearlMillet", "Cassava")
RUNS <- c(standard = "fixed date (calibrated)", autosow_std = "automatic sowing, calibration choice (highest R2)",
          adapt_autosow = "automatic sowing, adaptation choice (highest yield)")
SCEN <- c("w5e5", "historical", "hist-nat")
PER <- list(w5e5 = list(`1979-2017` = 1979:2017), historical = list(`1961-1989` = 1961:1989, `1990-2018` = 1990:2018),
            `hist-nat` = list(`1961-1989` = 1961:1989, `1990-2018` = 1990:2018))
adm <- fread(file.path(PKG, "inputs", "lookup", "grid_admin_lookup.csv"))
fao <- fread(file.path(PKG, "inputs", "sowing", "sowing_window_fao_2026.csv"))

# ---- 1 cells: windows and settings -----------------------------------------------------------------------------------
window_of <- function(center, shift, half) {                  # apply_auto_cells: first clamped to 1..365, last may run into the next year
  p <- center + as.integer(round(shift)); f <- pmax(1L, pmin(365L, p - as.integer(half))); l <- p + as.integer(half)
  list(first = f, last = ifelse(l > 365L, l - 365L, l)) }
cells <- list()
for (cr in CROPS) {
  vf <- file.path(PKG, "results_finalrun", "validation", sprintf("%s_grid_year_sim_obs.csv", cr))
  v <- if (file.exists(vf)) fread(vf) else data.table()
  fixed <- if (nrow(v)) v[is.finite(PDOY), .(fixed_doy = as.integer(stats::median(PDOY))), by = GridID] else data.table(GridID = character(0), fixed_doy = integer(0))
  fz <- fao[crop == cr, .(GridID, fao_doy = sowing_doy, fao_first = first_doy, fao_last = last_doy, fao_source = source)]
  x <- merge(adm[, .(GridID, lon, lat, country = country_shp, region)], fixed, by = "GridID", all.x = TRUE)
  x <- merge(x, fz, by = "GridID", all.x = TRUE); x[, crop := cr]
  for (ch in c("calib", "adapt")) {
    f <- file.path(PKG, "calibration_db", "autoplant", sprintf("%s_autosow_%s_cells.csv", cr, ch))
    if (!file.exists(f)) { x[, paste0(ch, c("_auto", "_depth_cm", "_soil_water_pct", "_window_half", "_window_shift", "_first", "_last")) := list(FALSE, NA_real_, NA_real_, NA_real_, NA_real_, NA_integer_, NA_integer_)]; next }
    a <- fread(f); i <- match(x$GridID, a$GridID)
    ctr <- ifelse(tolower(as.character(a$center[i])) == "fao" & is.finite(x$fao_doy), x$fao_doy, x$fixed_doy)
    w <- window_of(ctr, a$win_shift[i], a$window_half[i])
    x[, paste0(ch, "_auto") := !is.na(i)]
    x[, paste0(ch, "_depth_cm") := a$ph2od[i]][, paste0(ch, "_soil_water_pct") := a$ph2ol[i]]
    x[, paste0(ch, "_window_half") := a$window_half[i]][, paste0(ch, "_window_shift") := a$win_shift[i]]
    x[, paste0(ch, "_first") := w$first][, paste0(ch, "_last") := w$last]
  }
  tf <- file.path(PKG, "results_autoplant", SET, cr, "cell", sprintf("CELL_AUTOSOW_%s.csv", cr))
  if (file.exists(tf)) { t <- fread(tf); i <- match(x$GridID, t$GridID)
    x[, calib_chosen_by := t$calib_chosen_by[i]]
    x[, `:=`(tuning_mean_yield_fixed = t$mean_yield_fixed[i], tuning_mean_yield_calib = t$mean_yield_calib[i], tuning_mean_yield_adapt = t$mean_yield_adapt[i])]
    for (k in c("CELL_AUTOSOW_%s.csv", "cell_crossval.csv", "cell_assembled_by_zone.csv", "CELL_WINDOW_SUMMARY.txt")) {
      s <- file.path(dirname(tf), sprintf(k, cr)); if (file.exists(s)) file.copy(s, file.path(OUT, "tuning", sprintf("%s_%s", cr, basename(s))), overwrite = TRUE) }
  }
  cells[[cr]] <- x; log_msg("%-11s cells: %d, automatic (calibration) %d, (adaptation) %d", cr, nrow(x), sum(x$calib_auto), sum(x$adapt_auto))
}
CL <- rbindlist(cells, fill = TRUE); fwrite(CL, file.path(OUT, "cells.csv"))

# ---- 2 sowing days and yields of the three runs ----------------------------------------------------------------------
q <- function(v, p) as.numeric(stats::quantile(v, p, names = FALSE, na.rm = TRUE))
sow <- list(); cy <- list(); acc <- list()
for (cr in CROPS) for (rn in names(RUNS)) for (sc in SCEN) {
  f <- file.path(DB, rn, cr, sprintf("%s_grid_year_%s.csv.gz", cr, sc))
  if (!file.exists(f) && file.exists(sub("\\.gz$", "", f))) f <- sub("\\.gz$", "", f)          # a table unpacked by hand (plain .csv) is read as well
  if (!file.exists(f)) { log_msg("  missing %s", f); next }
  has_sd <- "sowing_doy" %in% names(fread(f, nrows = 0)); x <- CL[crop == cr]
  if (!has_sd && rn != "standard") { log_msg("  %s has no sowing_doy (rebuild with 98_build_report_database.R)", f); next }
  d <- fread(f, select = c("GridID", "Yield", "gcm", "year", if (has_sd) "sowing_doy"), showProgress = FALSE)
  if (!has_sd) d[, sowing_doy := x$fixed_doy[match(GridID, x$GridID)]]           # fixed date: the calibrated day of the cell, the same every year
  ch <- if (rn == "adapt_autosow") "adapt" else "calib"
  i <- match(d$GridID, x$GridID)
  auto <- if (rn == "standard") rep(FALSE, nrow(d)) else x[[paste0(ch, "_auto")]][i] %in% TRUE
  f1 <- x[[paste0(ch, "_first")]][i]; l1 <- x[[paste0(ch, "_last")]][i]
  sd <- d$sowing_doy
  pos <- ifelse(!is.finite(sd), "not_sown", ifelse(!auto, "fixed", ifelse(sd == f1, "first_day", ifelse(sd == l1, "last_day",
           ifelse((l1 >= f1 & sd > f1 & sd < l1) | (l1 < f1 & (sd > f1 | sd < l1)), "inside", "outside")))))
  d[, pos := pos][, country := x$country[i]]
  for (pn in names(PER[[sc]])) {
    z <- d[year %in% PER[[sc]][[pn]]]; if (!nrow(z)) next
    s <- z[, .(seasons = .N, sow_median = q(sowing_doy, .5), sow_p10 = q(sowing_doy, .1), sow_p25 = q(sowing_doy, .25), sow_p75 = q(sowing_doy, .75),
               sow_p90 = q(sowing_doy, .9), pct_first_day = 100 * mean(pos == "first_day"), pct_inside = 100 * mean(pos == "inside"),
               pct_last_day = 100 * mean(pos == "last_day"), pct_outside = 100 * mean(pos == "outside"), pct_not_sown = 100 * mean(pos == "not_sown"),
               pct_fixed = 100 * mean(pos == "fixed"), mean_yield = mean(pmax(Yield, 0), na.rm = TRUE), pct_failed = 100 * mean(!is.finite(Yield) | Yield <= 0)), by = GridID]
    sow[[length(sow) + 1L]] <- s[, `:=`(crop = cr, run = rn, scenario = sc, period = pn)]
  }
  agg_cy <- function(z) z[, .(sow_median = q(sowing_doy, .5), sow_mean = mean(sowing_doy, na.rm = TRUE), pct_first_day = 100 * mean(pos == "first_day"),
                               pct_last_day = 100 * mean(pos == "last_day"), pct_auto = 100 * mean(!pos %in% c("fixed", "not_sown")),
                               mean_yield = mean(pmax(Yield, 0), na.rm = TRUE), cells = uniqueN(GridID))]
  cy[[length(cy) + 1L]] <- rbind(d[!is.na(country), agg_cy(.SD), by = .(country, year)], d[, agg_cy(.SD), by = year][, country := "West Africa"], fill = TRUE)[
                                 , `:=`(crop = cr, run = rn, scenario = sc)]
  if (sc == "w5e5" && rn != "adapt_autosow" && file.exists(file.path(PKG, "results_finalrun", "validation", sprintf("%s_grid_year_sim_obs.csv", cr)))) {
    v <- fread(file.path(PKG, "results_finalrun", "validation", sprintf("%s_grid_year_sim_obs.csv", cr)))
    for (ob in c("obs_detrended", "obs_actual")) {
      m <- merge(d[, .(GridID, year, sim = Yield, country)], v[outlier == FALSE & is.finite(get(ob)), .(GridID, year = Year, obs = get(ob))], by = c("GridID", "year"))
      m <- m[is.finite(sim) & sim > 0]
      met <- function(z) { if (nrow(z) < 8) return(NULL); k <- compute_all_metrics(z$sim, z$obs)
        data.table(pairs = nrow(z), R2 = k[["r2"]], r = k[["r"]], d = k[["d_index"]], nRMSE = k[["nrmse"]], PBIAS = k[["pbias"]], NSE = k[["nse"]],
                   mean_sim = mean(z$sim), mean_obs = mean(z$obs)) }
      a <- met(m); if (!is.null(a)) acc[[length(acc) + 1L]] <- cbind(crop = cr, run = rn, observed = ob, country = "West Africa", a)
      for (ct in sort(unique(m$country))) { a <- met(m[country == ct]); if (!is.null(a)) acc[[length(acc) + 1L]] <- cbind(crop = cr, run = rn, observed = ob, country = ct, a) }
    }
  }
  log_msg("%-11s %-13s %-10s %9d seasons", cr, rn, sc, nrow(d)); rm(d); invisible(gc())
}
fwrite(rbindlist(sow, fill = TRUE), file.path(OUT, "sowing_cells.csv"))
fwrite(rbindlist(cy, fill = TRUE), file.path(OUT, "sowing_country_year.csv"))
if (length(acc)) fwrite(rbindlist(acc, fill = TRUE), file.path(OUT, "accuracy.csv"))

# ---- 3 factual against counterfactual yield, as Table 1 of Report 2 (R2_01_ensemble_statistics.R) ---------------------
# per realization and grid the mean seasonal yield of 1990-2018 (recent) and 1961-1989 (early); productive grids = counterfactual ensemble
# mean of the recent period >= 100 kg/ha (cassava 1000) in the same run; West African mean of every realization over the productive grids;
# difference with a 90 % bootstrap interval over realizations; Welch t test per grid over the 50 + 50 realization means (p < 0.05)
MINY <- c(Maize = 100, Rice = 100, Sorghum = 100, PearlMillet = 100, Cassava = 1000)
cf <- list(); set.seed(1)
for (cr in CROPS) for (rn in names(RUNS)) {
  ff <- function(sc) { f <- file.path(DB, rn, cr, sprintf("%s_grid_year_%s.csv.gz", cr, sc)); if (!file.exists(f) && file.exists(sub("\\.gz$", "", f))) f <- sub("\\.gz$", "", f)
    if (file.exists(f)) fread(f, select = c("GridID", "Yield", "gcm", "year"), showProgress = FALSE)[year %in% 1961:2018] else NULL }
  Fa <- ff("historical"); Na <- ff("hist-nat"); if (is.null(Fa) || is.null(Na)) next
  pm <- function(D, yrs) D[year %in% yrs, .(m = mean(Yield)), by = .(gcm, GridID)]
  FR <- pm(Fa, 1990:2018); NR <- pm(Na, 1990:2018); FE <- pm(Fa, 1961:1989); NE <- pm(Na, 1961:1989); rm(Fa, Na); invisible(gc())
  prod <- NR[, .(mN = mean(m)), by = GridID][mN >= MINY[[cr]], GridID]
  dm <- function(P) P[GridID %in% prod, .(m = mean(m)), by = gcm]$m
  f <- dm(FR); n <- dm(NR); fe <- dm(FE); ne <- dm(NE)
  bs <- replicate(1000, { a <- mean(sample(f, replace = TRUE)); b <- mean(sample(n, replace = TRUE)); 100 * (a - b) / b })
  tt <- merge(FR[GridID %in% prod, .(nF = .N, mF = mean(m), vF = var(m)), by = GridID], NR[GridID %in% prod, .(nN = .N, mN = mean(m), vN = var(m)), by = GridID], by = "GridID")
  tt[, se := sqrt(vF / nF + vN / nN)][, df := (vF / nF + vN / nN)^2 / ((vF / nF)^2 / (nF - 1) + (vN / nN)^2 / (nN - 1))]
  tt[, p := 2 * pt(-abs((mF - mN) / se), df)][!is.finite(p), p := ifelse(abs(mF - mN) < 1e-9, 1, 0)]
  cf[[length(cf) + 1L]] <- data.table(crop = cr, run = rn, productive_grids = length(prod), factual = mean(f), counterfactual = mean(n), diff = mean(f) - mean(n),
    pct = 100 * (mean(f) - mean(n)) / mean(n), pct_lo = unname(quantile(bs, 0.05)), pct_hi = unname(quantile(bs, 0.95)),
    pct_early = 100 * (mean(fe) - mean(ne)) / mean(ne), pct_grids_lower = 100 * mean(tt$p < 0.05 & tt$mF < tt$mN), pct_grids_higher = 100 * mean(tt$p < 0.05 & tt$mF > tt$mN),
    realizations_factual = length(f), realizations_counterfactual = length(n))
  log_msg("%-11s %-13s factual vs counterfactual: %d productive grids, %+.1f %%", cr, rn, length(prod), cf[[length(cf)]]$pct)
}
if (length(cf)) fwrite(rbindlist(cf), file.path(OUT, "factual_counterfactual.csv"))

writeLines(c(sprintf("Data of the automatic-sowing report, built %s by scripts/98e_autosow_report_data.R (tuning set %s)", format(Sys.time(), "%F %T"), SET),
  "runs: standard = fixed calibrated date; autosow_std = automatic sowing, setting per cell with the highest R2 against observations;",
  "      adapt_autosow = automatic sowing, setting per cell with the highest mean yield. Cassava and irrigated rice keep the fixed date.",
  "sowing position: first_day / inside / last_day (forced, PLANT=F) / outside the cell's window; fixed = cell with a fixed date; not_sown = no sowing day.",
  "periods: W5E5 1979-2017; MIROC6 historical and hist-nat 1961-1989 and 1990-2018, 50 realizations pooled. Days are days of the year."),
  file.path(OUT, "README.txt"))
log_msg("done: %s (%s)", OUT, paste(list.files(OUT), collapse = ", "))
