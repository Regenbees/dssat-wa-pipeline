# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-04
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_sowing_check.R
# =============================================================================
# SOWING CHECK of a run with automatic sowing per grid cell (AUTO_CELL_FILE). For every season it tells WHERE in the
# sowing window the crop was sown:
#   first day   sown on the first day of the window: the soil was already wet enough when the window opened, so the date
#               says more about the starting soil water than about the rains
#   inside      sown between the first and the last day: the soil condition was met after the window opened (the wanted case)
#   last day    sown on the last day: almost always FORCED (the soil condition was not met in the window)
#   outside     sown outside the window (should not happen; a sign of a wrong window or file)
#   no sowing   no sowing day in the output (failed season)
# The window of a cell = its calibrated fixed sowing day (from the final W5E5 run), or the FAO date of the sowing file when the
# settings file says center = fao, + win_shift +/- window_half, exactly as apply_auto_cells in hpc_common.R builds it. Also compares the automatic sowing day and the mean yield with the fixed date.
# Reads (no simulation):
#   <run>/w5e5/w5e5/<Crop>/<Crop>_simulated_grid_year.csv.gz         the automatic-sowing W5E5 run (default results_scen_autosow_std)
#   results_finalrun/validation/<Crop>_grid_year_sim_obs.csv         the fixed-date W5E5 run (calibrated sowing day per cell)
#   calibration_db/autoplant/<Crop>_autosow_<choice>_cells.csv       the per-cell settings used by the run
#   Rscript scripts/autoplant_sowing_check.R <package root> [--run=results_scen_autosow_std] [--choice=calib]
#                                            [--crops=Maize,Rice,Sorghum,PearlMillet]
#   for the adaptation run: --run=results_scen_adapt_autosow --choice=adapt
# Writes results_autoplant/sowing_check/<run>/: SOWING_CHECK.txt, sowing_check_seasons_by_crop.csv,
#   sowing_check_by_country.csv, sowing_check_by_setting.csv, sowing_check_cells.csv
suppressPackageStartupMessages(library(data.table))
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
RUN <- opt("run", "results_scen_autosow_std"); CH <- opt("choice", "calib")
CROPS <- strsplit(opt("crops", "Maize,Rice,Sorghum,PearlMillet"), ",")[[1]]
OUT <- file.path(PKG, "results_autoplant", "sowing_check", basename(RUN)); dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
CLS <- c("first day", "inside", "last day", "outside", "no sowing")
pct <- function(x, n) round(100 * x / pmax(n, 1), 1)

seasons <- list(); cells <- list(); txt <- character(0)
say <- function(...) { s <- sprintf(...); txt <<- c(txt, s); cat(s, "\n") }
say("SOWING CHECK of %s (settings: %s choice), %s", RUN, CH, format(Sys.time(), "%Y-%m-%d %H:%M"))
say("Where in the sowing window each W5E5 season (1979-2017) was sown. first day = soil already wet when the window opened;")
say("inside = soil condition met inside the window (the wanted case); last day = forced (condition not met).")

for (cr in CROPS) {
  fa <- file.path(PKG, RUN, "w5e5", "w5e5", cr, sprintf("%s_simulated_grid_year.csv.gz", cr))
  ff <- file.path(PKG, "results_finalrun", "validation", sprintf("%s_grid_year_sim_obs.csv", cr))
  fc <- file.path(PKG, "calibration_db", "autoplant", sprintf("%s_autosow_%s_cells.csv", cr, CH))
  miss <- c(fa, ff, fc)[!file.exists(c(fa, ff, fc))]
  if (length(miss)) { say(""); say("%s: skipped, file(s) missing: %s", cr, paste(miss, collapse = ", ")); next }
  A <- fread(fa, showProgress = FALSE); F0 <- fread(ff, showProgress = FALSE); S <- fread(fc)
  need <- c("GridID", "Year", "sim", "PDOY")
  if (!all(need %in% names(A))) { say("%s: %s lacks column(s) %s", cr, fa, paste(setdiff(need, names(A)), collapse = ", ")); next }
  # calibrated fixed sowing day of each cell (one value per cell in the fixed run; the median guards against odd rows)
  fx <- F0[is.finite(PDOY), .(fixed_doy = as.integer(stats::median(PDOY)), fixed_yield = mean(pmax(0, sim), na.rm = TRUE),
                              country = country[1], region = region[1]), by = GridID]
  w <- merge(S, fx, by = "GridID", all.x = TRUE)
  nofix <- sum(!is.finite(w$fixed_doy)); w <- w[is.finite(fixed_doy)]
  # window centre (2026-11-05): column center = fao -> the FAO date of the sowing file, else the calibrated fixed date
  w[, centre_doy := fixed_doy]
  if ("center" %in% names(w) && any(tolower(w$center) == "fao")) {
    sw <- fread(file.path(PKG, "inputs", "sowing", Sys.getenv("SOWING_FILE", "sowing_window_fao_2026.csv")))[crop == cr, .(GridID, fao_doy = as.integer(sowing_doy))]
    w <- merge(w, sw, by = "GridID", all.x = TRUE)
    w[tolower(center) == "fao" & is.finite(fao_doy), centre_doy := fao_doy]
  }
  w[, `:=`(first = pmax(1L, pmin(365L, centre_doy + as.integer(round(win_shift)) - as.integer(window_half))),
           width = 2L * as.integer(window_half))]
  # seasons of the cells sown automatically (cells not in the settings file keep their fixed date and are left out)
  a <- A[GridID %in% w$GridID, .(GridID, Year, sim = pmax(0, as.numeric(sim)), PDOY = suppressWarnings(as.numeric(PDOY)))]
  a <- a[, .(sim = max(sim), PDOY = PDOY[which.max(sim)]), by = .(GridID, Year)]   # one season per cell and year
  a <- merge(a, w[, .(GridID, first, width, fixed_doy, ph2od, ph2ol, window_half, country, region)], by = "GridID")
  a[, off := (as.integer(round(PDOY)) - first) %% 365L]                            # days after the window opened (handles the year end)
  a[, cls := fifelse(!is.finite(PDOY) | PDOY <= 0, "no sowing", fifelse(off == 0L, "first day", fifelse(off == width, "last day",
                     fifelse(off < width, "inside", "outside"))))]
  a[, shift := fifelse(cls == "no sowing", NA_real_, ((as.integer(round(PDOY)) - fixed_doy + 182L) %% 365L) - 182L)]  # auto minus fixed day
  a[, crop := cr]
  n <- nrow(a); tb <- table(factor(a$cls, levels = CLS))
  say(""); say("=== %s: %d cells sown automatically, %d seasons ===", cr, uniqueN(a$GridID), n)
  if (nofix) say("  %d cells of the settings file have no fixed-date sowing day in the final run - left out", nofix)
  say("  %s", paste(sprintf("%s %.1f %%", CLS, pct(as.numeric(tb), n)), collapse = " | "))
  say("  sowing day, automatic minus fixed date: median %+.0f days, middle half %+.0f to %+.0f days",
      stats::median(a$shift, na.rm = TRUE), stats::quantile(a$shift, .25, na.rm = TRUE), stats::quantile(a$shift, .75, na.rm = TRUE))
  yc <- merge(a[, .(auto_yield = mean(sim)), by = GridID], fx[, .(GridID, fixed_yield)], by = "GridID")
  say("  mean yield, automatic against fixed date: %+.1f %% (all cells together)", 100 * (sum(yc$auto_yield) / sum(yc$fixed_yield) - 1))
  # by setting: does a deeper check sow on the first day more often (wet starting soil)?
  bs <- a[, c(.(seasons = .N), as.list(pct(as.numeric(table(factor(cls, levels = CLS))), .N))), by = .(ph2od, ph2ol, window_half)]
  names(bs)[5:(4 + length(CLS))] <- CLS; setorder(bs, ph2od, ph2ol, window_half)
  say("  by setting (depth cm, soil water %%, +/- days): share of seasons, %%")
  for (i in seq_len(nrow(bs))) say("    %2g cm, %2g %%, +/-%2g d  %6d seasons | first day %5.1f | inside %5.1f | last day %5.1f",
                                   bs$ph2od[i], bs$ph2ol[i], bs$window_half[i], bs$seasons[i], bs$`first day`[i], bs$inside[i], bs$`last day`[i])
  bc <- a[, c(.(cells = uniqueN(GridID), seasons = .N), as.list(pct(as.numeric(table(factor(cls, levels = CLS))), .N)),
             .(median_shift_days = stats::median(shift, na.rm = TRUE))), by = country]
  names(bc)[4:(3 + length(CLS))] <- CLS; setorder(bc, -`last day`)
  say("  countries with the most forced sowing (last day), %%:")
  for (i in seq_len(min(6, nrow(bc)))) say("    %-15s %4d cells | first day %5.1f | inside %5.1f | last day %5.1f | shift %+.0f d",
                                           bc$country[i], bc$cells[i], bc$`first day`[i], bc$inside[i], bc$`last day`[i], bc$median_shift_days[i])
  seasons[[cr]] <- data.table(crop = cr, cells = uniqueN(a$GridID), seasons = n, t(setNames(pct(as.numeric(tb), n), CLS)),
                              median_shift_days = stats::median(a$shift, na.rm = TRUE),
                              yield_change_pct = round(100 * (sum(yc$auto_yield) / sum(yc$fixed_yield) - 1), 1))
  bs[, crop := cr]; bc[, crop := cr]
  cl <- a[, c(.(country = country[1], region = region[1], ph2od = ph2od[1], ph2ol = ph2ol[1], window_half = window_half[1], seasons = .N),
              as.list(pct(as.numeric(table(factor(cls, levels = CLS))), .N)), .(median_shift_days = stats::median(shift, na.rm = TRUE))), by = GridID]
  names(cl)[8:(7 + length(CLS))] <- CLS; cl <- merge(cl, yc, by = "GridID"); cl[, crop := cr]
  cells[[cr]] <- list(cell = cl, set = bs, cty = bc)
}

if (length(seasons)) {
  st <- rbindlist(seasons, fill = TRUE); fwrite(st, file.path(OUT, "sowing_check_seasons_by_crop.csv"))
  fwrite(rbindlist(lapply(cells, `[[`, "cty"), fill = TRUE), file.path(OUT, "sowing_check_by_country.csv"))
  fwrite(rbindlist(lapply(cells, `[[`, "set"), fill = TRUE), file.path(OUT, "sowing_check_by_setting.csv"))
  fwrite(rbindlist(lapply(cells, `[[`, "cell"), fill = TRUE), file.path(OUT, "sowing_check_cells.csv"))
  say(""); say("=== SUMMARY (share of seasons, %%) ===")
  for (i in seq_len(nrow(st))) say("  %-12s first day %5.1f | inside %5.1f | last day (forced) %5.1f | outside %4.1f | no sowing %4.1f | shift %+4.0f d | yield %+5.1f %%",
                                   st$crop[i], st$`first day`[i], st$inside[i], st$`last day`[i], st$outside[i], st$`no sowing`[i],
                                   st$median_shift_days[i], st$yield_change_pct[i])
  say(""); say("How to read it:")
  say("  first day above about 30 %%: many dates follow the wet starting soil, not the rains (check the depth rows above:")
  say("    a 10 cm check is the usual cause). inside should be the largest share. last day above about 50 %% in a country:")
  say("    there the automatic sowing works mostly like a fixed date at the end of the window. outside should be 0.")
} else say("no crop could be checked")
writeLines(txt, file.path(OUT, "SOWING_CHECK.txt"))
cat("written:", OUT, "\n")
