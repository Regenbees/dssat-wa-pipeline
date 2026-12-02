# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-02
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : reports_work/codes/RW_70_sowing_maps.R
# =============================================================================
# SOWING-DATE MAPS of the runs with automatic sowing: for every grid cell the MEDIAN sowing day over many seasons, read from
# the column sowing_doy of the report databases (98_build_report_database.R, 2026-11-02 or later).
#   Figure 1 (fig_sowing_median): one row per crop; columns W5E5 (1979-2017), Historical and Hist-nat (1990-2018, median over
#            all years and the 50 realizations) and the shift Historical minus Hist-nat (days; the median over realizations of
#            each realization's median shift is not needed: both medians use the same years and cells)
#   Figure 2 (fig_sowing_spread): year-to-year spread of the sowing day (interquartile range, days), W5E5 and Historical
#   Table  t_sowing_median_by_country.csv: median sowing day per crop, country and scenario, and the shift
# Cassava keeps its fixed planting date (no automatic planting) and is shown only if WA_SOW_CASSAVA=1.
#   WA_SOW_RUN=autosow_std  (run of the report database; adapt_autosow for the adaptation run)
#   cd reports_work/codes && Rscript RW_70_sowing_maps.R
source("RW_00_config.R")
RUN <- env("WA_SOW_RUN", "autosow_std")
CR <- c("Maize", "Rice", "Sorghum", "PearlMillet", if (env("WA_SOW_CASSAVA", "0") == "1") "Cassava")
SC <- c(w5e5 = "W5E5 (1979-2017)", historical = "Historical (1990-2018)", `hist-nat` = "Hist-nat (1990-2018)")
YRS <- list(w5e5 = P_W5E5, historical = P_RECENT, `hist-nat` = P_RECENT)
L <- lookup(); cty <- load_map(); xlim <- range(L$lon) + c(-0.5, 0.5); ylim <- range(L$lat) + c(-0.5, 0.5)
cc <- intersect(c("country", "country_shp"), names(L))[1]

# ---- per cell: median and interquartile range of the sowing day ------------------------------------------------------
cell <- list()
for (cr in CR) for (s in names(SC)) {
  f <- db_file(RUN, cr, s); if (!file.exists(f)) { log_msg("missing %s", f); next }
  hd <- names(fread(f, nrows = 0)); if (!"sowing_doy" %in% hd) { log_msg("%s has no sowing_doy column: rebuild it with 98_build_report_database.R", f); next }
  d <- fread(f, select = c("GridID", "year", "sowing_doy"))[year %in% YRS[[s]] & is.finite(sowing_doy)]
  cell[[paste(cr, s)]] <- d[, .(med = as.numeric(stats::median(sowing_doy)), iqr = as.numeric(diff(stats::quantile(sowing_doy, c(.25, .75), names = FALSE))), n = .N), by = GridID][, `:=`(crop = cr, scen = s)]
  log_msg("%s %s: %d cells", cr, s, nrow(cell[[paste(cr, s)]]))
}
if (!length(cell)) stop("no sowing days found for run ", RUN, " in ", DB)
C <- rbindlist(cell); C <- merge(C, L[, c("GridID", "lon", "lat", cc), with = FALSE], by = "GridID")
fwrite(C, file.path(TABS, sprintf("sowing_cells_%s.csv", RUN)))

# classes: half-month steps of the calendar for the median, symmetric day classes for the shift, days for the spread
dstart <- as.integer(format(as.Date(sprintf("2001-%02d-%02d", rep(1:12, each = 2), rep(c(1, 16), 12))), "%j"))
lab_dm <- function(j) format(as.Date(j - 1, origin = "2001-01-01"), "%d %b")
rng <- range(C$med, na.rm = TRUE); br <- dstart[dstart >= max(1, rng[1] - 15) & dstart <= rng[2]]; br <- unique(c(br, 366))
LB_M <- sprintf("%s to %s", lab_dm(head(br, -1)), lab_dm(pmin(365, tail(br, -1) - 1)))
if (tail(br, 1) == 366) LB_M[length(LB_M)] <- sprintf("%s or later", lab_dm(br[length(br) - 1]))
PAL_M <- grDevices::hcl.colors(length(LB_M), "YlGnBu", rev = TRUE)
C[, cm := factor(as.character(cut(med, br, labels = LB_M, right = FALSE)), levels = LB_M)]
BR_S <- c(-Inf, -10, -5, -2, 2, 5, 10, Inf); LB_S <- c("< -10", "-10 to -5", "-5 to -2", "-2 to 2", "2 to 5", "5 to 10", "> 10")
PAL_S <- c("#2166AC", "#67A9CF", "#D1E5F0", "#F7F7F7", "#FDDBC7", "#EF8A62", "#B2182B")
BR_I <- c(-Inf, 1, 3, 6, 10, 15, Inf); LB_I <- c("< 1", "1 to 3", "3 to 6", "6 to 10", "10 to 15", "> 15"); PAL_I <- grDevices::hcl.colors(6, "Oranges", rev = TRUE)
C[, ci := factor(as.character(cut(iqr, BR_I, labels = LB_I, right = FALSE)), levels = LB_I)]

# ---- figure 1: median sowing date and the shift -----------------------------------------------------------------------
sc_m <- scale_fill_manual(values = setNames(PAL_M, LB_M), limits = LB_M, drop = FALSE)
sc_s <- scale_fill_manual(values = setNames(PAL_S, LB_S), limits = LB_S, drop = FALSE)
rows <- list(); shift <- list()
for (k in seq_along(CR)) {
  cr <- CR[k]; pan <- list()
  for (j in seq_along(SC)) { x <- C[crop == cr & scen == names(SC)[j]]; pan[[j]] <- map_panel(x, "cm", sc_m, cty, xlim, ylim, if (k == 1) SC[[j]], if (j == 1) CROP_LAB[[cr]]) }
  h <- merge(C[crop == cr & scen == "historical", .(GridID, lon, lat, mh = med)], C[crop == cr & scen == "hist-nat", .(GridID, mn = med)], by = "GridID")
  h[, d := mh - mn][, cs := factor(as.character(cut(d, BR_S, labels = LB_S, right = FALSE)), levels = LB_S)]
  shift[[cr]] <- h[, .(crop = cr, GridID, shift_days = d)]
  rows[[k]] <- c(pan, list(legend_panel(LB_M, PAL_M), map_panel(h, "cs", sc_s, cty, xlim, ylim, if (k == 1) "Shift (days)"), legend_panel(LB_S, PAL_S)))
}
p1 <- map_grid(rows, c(1, 1, 1, 0.62, 1, 0.42)) + plot_annotation(caption = sprintf(
  "Median sowing date per grid cell over all seasons (MIROC6: all years and 50 realizations); shift = Historical minus Hist-nat. Run %s.", RUN),
  theme = theme(plot.caption = element_text(family = FONT, size = 7, hjust = 0)))
save_fig(p1, sprintf("fig_sowing_median_%s", RUN), 9.2, 1.55 * length(CR) + 0.5)

# ---- figure 2: year-to-year spread -------------------------------------------------------------------------------------
sc_i <- scale_fill_manual(values = setNames(PAL_I, LB_I), limits = LB_I, drop = FALSE)
rows2 <- lapply(seq_along(CR), function(k) { cr <- CR[k]
  c(lapply(c("w5e5", "historical"), function(s) map_panel(C[crop == cr & scen == s], "ci", sc_i, cty, xlim, ylim, if (k == 1) SC[[s]], if (s == "w5e5") CROP_LAB[[cr]])),
    list(legend_panel(LB_I, PAL_I))) })
p2 <- map_grid(rows2, c(1, 1, 0.42)) + plot_annotation(caption = "Spread of the sowing day between years: interquartile range (days) per grid cell.",
  theme = theme(plot.caption = element_text(family = FONT, size = 7, hjust = 0)))
save_fig(p2, sprintf("fig_sowing_spread_%s", RUN), 5.0, 1.55 * length(CR) + 0.5)

# ---- table by country ---------------------------------------------------------------------------------------------------
setnames(C, cc, "country")
T <- dcast(C[, .(median_doy = round(stats::median(med))), by = .(crop, country, scen)], crop + country ~ scen, value.var = "median_doy")
S <- rbindlist(shift); S <- merge(S, C[scen == "historical", .(GridID, crop, country)], by = c("GridID", "crop"))
T <- merge(T, S[, .(mean_shift_days = round(mean(shift_days, na.rm = TRUE), 1)), by = .(crop, country)], by = c("crop", "country"), all.x = TRUE)
for (s in intersect(names(SC), names(T))) T[[paste0(s, "_date")]] <- ifelse(is.na(T[[s]]), NA, lab_dm(T[[s]]))
fwrite(T, file.path(TABS, sprintf("t_sowing_median_by_country_%s.csv", RUN)))
log_msg("done: %d crops, run %s", length(unique(C$crop)), RUN)
