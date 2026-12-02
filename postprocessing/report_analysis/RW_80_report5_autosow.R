# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-24
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : reports_work/codes/RW_80_report5_autosow.R
# =============================================================================
# REPORT 5, AUTOMATIC SOWING: figures, tables and number macros, from the folder written on the cluster by
# scripts/98e_autosow_report_data.R (database_reports/autosow_report_data, copied to ~/ClusterSync/autosow_report_data).
#   R5_fig1_windows        FAO sowing date, first and last day of the sowing window, half-width of the window (calibration choice)
#   R5_fig2_settings       soil-water condition of every cell: depth, soil water, how the setting was chosen
#   R5_fig3_sowing_dates   fixed calibrated date and the median automatic sowing date (W5E5, Historical, Hist-nat) and the difference
#   R5_fig4_position       where in the window the seasons were sown (first day, inside, last day = forced), W5E5
#   R5_fig5_spread         year-to-year spread of the automatic sowing date (interquartile range)
#   R5_fig6_timeseries     median sowing date of West Africa per year
#   R5_fig7_climate_shift  Historical minus Hist-nat, and 1990-2018 minus 1961-1989 (Historical)
#   R5_fig8_adaptation     adaptation choice (highest yield): its sowing date and the yield change against the fixed date
#   tables/t_r5_*.tex, t_r5_*.csv and tables/numbers_r5.tex
#   cd reports_work/codes && Rscript RW_80_report5_autosow.R       (WA_AUTOSOW_DATA=<folder> to read another copy)
source("RW_00_config.R")
AD <- env("WA_AUTOSOW_DATA", path.expand("~/ClusterSync/autosow_report_data"))
for (f in c("cells.csv", "sowing_cells.csv", "sowing_country_year.csv")) if (!file.exists(file.path(AD, f))) stop("missing ", file.path(AD, f), ": run 98e_autosow_report_data.R on the cluster and copy the folder")
R5 <- file.path(WORK, "reports", "Report 5"); RF <- file.path(R5, "figures"); RT <- file.path(R5, "tables")
for (d in c(RF, RT)) dir.create(d, recursive = TRUE, showWarnings = FALSE)
CR <- c("Maize", "Rice", "Sorghum", "PearlMillet")                  # crops with automatic sowing (cassava keeps its fixed date)
CL <- fread(file.path(AD, "cells.csv"), encoding = "UTF-8"); S <- fread(file.path(AD, "sowing_cells.csv")); Y <- fread(file.path(AD, "sowing_country_year.csv"), encoding = "UTF-8")
SIM <- unique(S[run == "autosow_std", .(crop, GridID)])                    # cells that are simulated (the crop's domain)
CL <- merge(CL, SIM, by = c("crop", "GridID")); S <- S[paste(crop, GridID) %in% paste(CL$crop, CL$GridID)]
A <- if (file.exists(file.path(AD, "accuracy.csv"))) fread(file.path(AD, "accuracy.csv"), encoding = "UTF-8") else NULL
S <- merge(S, CL[, .(crop, GridID, lon, lat, country, calib_auto, adapt_auto, fixed_doy)], by = c("crop", "GridID"))
cty <- load_map(); xlim <- range(CL$lon) + c(-0.5, 0.5); ylim <- range(CL$lat) + c(-0.5, 0.5)
fig <- function(p, name, w, h) { f <- save_fig(p, name, w, h); invisible(file.copy(f, file.path(RF, basename(f)), overwrite = TRUE)) }
cap <- function(txt) plot_annotation(caption = paste(strwrap(txt, 190), collapse = "\n"), theme = theme(plot.caption = element_text(family = FONT, size = 7, hjust = 0)))
fmt1 <- function(v) ifelse(is.finite(v), formatC(v, format = "f", digits = 1), "--")
fmt0 <- function(v) ifelse(is.finite(v), formatC(round(v), format = "d", big.mark = ","), "--")
sgn <- function(v, k = 1) ifelse(!is.finite(v), "--", ifelse(v < 0, paste0("$-$", formatC(abs(v), format = "f", digits = k, big.mark = ",")), paste0("+", formatC(v, format = "f", digits = k, big.mark = ","))))
f2 <- function(v) ifelse(is.finite(v), formatC(v, format = "f", digits = 2), "--")
lab_dm <- function(j) ifelse(is.finite(j), format(as.Date(round(j) - 1, origin = "2001-01-01"), "%d %b"), "--")

# ---- classes ------------------------------------------------------------------------------------------------------------
dstart <- as.integer(format(as.Date(sprintf("2001-%02d-%02d", rep(1:12, each = 2), rep(c(1, 16), 12))), "%j"))
date_classes <- function(v) { r <- range(v, na.rm = TRUE); br <- dstart[dstart >= max(1, r[1] - 15) & dstart <= r[2]]
  if (!length(br) || br[1] > r[1]) br <- c(max(1, r[1]), br); br <- unique(c(br, 367))
  lb <- sprintf("%s to %s", lab_dm(head(br, -1)), lab_dm(pmin(365, tail(br, -1) - 1))); if (tail(br, 1) == 367) lb[length(lb)] <- sprintf("%s or later", lab_dm(br[length(br) - 1]))
  list(br = br, lab = lb, pal = grDevices::hcl.colors(length(lb), "YlGnBu", rev = TRUE)) }
cut_c <- function(v, cl) factor(as.character(cut(v, cl$br, labels = cl$lab, right = FALSE)), levels = cl$lab)
mk_scale <- function(lab, pal) scale_fill_manual(values = setNames(pal, lab), limits = lab, drop = FALSE, na.value = "grey85")
LB_S <- c("< -20", "-20 to -10", "-10 to -3", "-3 to 3", "3 to 10", "10 to 20", "> 20"); BR_S <- c(-Inf, -20, -10, -3, 3, 10, 20, Inf)
PAL_S <- c("#2166AC", "#67A9CF", "#D1E5F0", "#F7F7F7", "#FDDBC7", "#EF8A62", "#B2182B")
LB_s <- c("< -5", "-5 to -2", "-2 to -0.5", "-0.5 to 0.5", "0.5 to 2", "2 to 5", "> 5"); BR_s <- c(-Inf, -5, -2, -0.5, 0.5, 2, 5, Inf)
cut_s <- function(v, br = BR_S, lb = LB_S) factor(as.character(cut(v, br, labels = lb, right = FALSE)), levels = lb)
LB_P <- c("0 to 10", "10 to 25", "25 to 50", "50 to 75", "75 to 90", "90 to 100"); BR_P <- c(-Inf, 10, 25, 50, 75, 90, Inf); PAL_P <- grDevices::hcl.colors(6, "Purples", rev = TRUE)
LB_I <- c("< 3", "3 to 7", "7 to 14", "14 to 21", "21 to 35", "> 35"); BR_I <- c(-Inf, 3, 7, 14, 21, 35, Inf); PAL_I <- grDevices::hcl.colors(6, "Oranges", rev = TRUE)
GREY <- "fixed date"

# =========================================================================================================================
# Figure 1: sowing windows of the calibration choice
x1 <- CL[crop %in% CR]
SPIN <- 50L                                                       # SPINUP_DAYS of the runs: the season starts 50 days before the window opens, not before 1 January
x1[, sdate := ifelse(calib_auto, pmax(1L, as.integer(calib_first) - SPIN), NA_integer_)]
cl_d <- date_classes(c(x1$sdate, x1$fao_doy, x1$calib_first, x1$calib_last[x1$calib_last >= x1$calib_first]))
LB_H <- c("+/- 10 days", "+/- 20 days", "+/- 25 days", GREY); PAL_H <- c("#C7E9C0", "#74C476", "#006D2C", "grey80")
x1[, `:=`(c_sd = cut_c(sdate, cl_d), c_fao = cut_c(fao_doy, cl_d), c_first = cut_c(ifelse(calib_auto, calib_first, NA), cl_d), c_last = cut_c(ifelse(calib_auto, calib_last, NA), cl_d),
          c_half = factor(ifelse(calib_auto, sprintf("+/- %d days", as.integer(calib_window_half)), GREY), levels = LB_H))]
rows <- lapply(seq_along(CR), function(k) { z <- x1[crop == CR[k]]; t <- function(s) if (k == 1) s
  list(map_panel(z, "c_sd", mk_scale(cl_d$lab, cl_d$pal), cty, xlim, ylim, t("Simulation start (SDATE)"), CROP_LAB[[CR[k]]]),
       map_panel(z, "c_fao", mk_scale(cl_d$lab, cl_d$pal), cty, xlim, ylim, t("FAO sowing date")),
       map_panel(z, "c_first", mk_scale(cl_d$lab, cl_d$pal), cty, xlim, ylim, t("Window opens")),
       map_panel(z, "c_last", mk_scale(cl_d$lab, cl_d$pal), cty, xlim, ylim, t("Window closes (forced sowing)")),
       legend_panel(cl_d$lab, cl_d$pal),
       map_panel(z, "c_half", mk_scale(LB_H, PAL_H), cty, xlim, ylim, t("Half-width of the window")), legend_panel(LB_H, PAL_H)) })
fig(map_grid(rows, c(1, 1, 1, 1, 0.55, 1, 0.45)) + cap("Simulation start and sowing window of every grid cell (calibration choice): the window is centred on the FAO sowing date and open for the chosen half-width on either side; each season starts 50 days before the window opens (1 January at the earliest). Grey: fixed sowing date, season starting on 1 January (irrigated rice)."),
    "R5_fig1_windows", 12.4, 1.6 * length(CR) + 0.5)

# Figure 2: soil-water condition
LB_DP <- c("5 cm", "10 cm", GREY); PAL_DP <- c("#9ECAE1", "#08519C", "grey80")
LB_W <- c("10 %", "20 %", "40 %", GREY); PAL_W <- c("#FEE6CE", "#FD8D3C", "#A63603", "grey80")
LB_B <- c("cell: highest R2", "province: highest R2", "most frequent", GREY); PAL_B <- c("#1B7837", "#A6DBA0", "#C2A5CF", "grey80")
x1[, `:=`(c_dep = factor(ifelse(calib_auto, sprintf("%d cm", as.integer(calib_depth_cm)), GREY), levels = LB_DP),
          c_sw = factor(ifelse(calib_auto, sprintf("%d %%", as.integer(calib_soil_water_pct)), GREY), levels = LB_W),
          c_by = factor(ifelse(calib_auto & !is.na(calib_chosen_by), calib_chosen_by, GREY), levels = LB_B))]
rows <- lapply(seq_along(CR), function(k) { z <- x1[crop == CR[k]]; t <- function(s) if (k == 1) s
  list(map_panel(z, "c_dep", mk_scale(LB_DP, PAL_DP), cty, xlim, ylim, t("Depth checked"), CROP_LAB[[CR[k]]]), legend_panel(LB_DP, PAL_DP),
       map_panel(z, "c_sw", mk_scale(LB_W, PAL_W), cty, xlim, ylim, t("Soil water needed")), legend_panel(LB_W, PAL_W),
       map_panel(z, "c_by", mk_scale(LB_B, PAL_B), cty, xlim, ylim, t("Setting chosen by")), legend_panel(LB_B, PAL_B)) })
fig(map_grid(rows, c(1, 0.4, 1, 0.4, 1, 0.62)) + cap("Sowing condition of every grid cell (calibration choice): sow on the first day of the window on which the soil water over the top 5 or 10 cm reaches 10, 20 or 40 % of the available water."),
    "R5_fig2_settings", 10.2, 1.6 * length(CR) + 0.5)

# Figure 3: sowing dates
W <- S[crop %in% CR & run == "autosow_std"]
med <- function(rn, sc, pr) S[run == rn & scenario == sc & period == pr, .(crop, GridID, v = sow_median)]
D3 <- merge(CL[crop %in% CR, .(crop, GridID, lon, lat, calib_auto, fixed_doy)], med("autosow_std", "w5e5", "1979-2017")[, .(crop, GridID, w5 = v)], by = c("crop", "GridID"), all.x = TRUE)
D3 <- merge(D3, med("autosow_std", "historical", "1990-2018")[, .(crop, GridID, hi = v)], by = c("crop", "GridID"), all.x = TRUE)
D3 <- merge(D3, med("autosow_std", "hist-nat", "1990-2018")[, .(crop, GridID, hn = v)], by = c("crop", "GridID"), all.x = TRUE)
D3[, diff := ifelse(calib_auto, w5 - fixed_doy, NA)]
cl3 <- date_classes(unlist(D3[, .(fixed_doy, w5, hi, hn)]))
D3[, `:=`(c_fx = cut_c(fixed_doy, cl3), c_w5 = cut_c(w5, cl3), c_hi = cut_c(hi, cl3), c_hn = cut_c(hn, cl3), c_d = cut_s(diff))]
rows <- lapply(seq_along(CR), function(k) { z <- D3[crop == CR[k]]; t <- function(s) if (k == 1) s; sc <- mk_scale(cl3$lab, cl3$pal)
  list(map_panel(z, "c_fx", sc, cty, xlim, ylim, t("Fixed date (calibrated)"), CROP_LAB[[CR[k]]]), map_panel(z, "c_w5", sc, cty, xlim, ylim, t("Automatic, W5E5")),
       map_panel(z, "c_hi", sc, cty, xlim, ylim, t("Automatic, Historical")), map_panel(z, "c_hn", sc, cty, xlim, ylim, t("Automatic, Hist-nat")),
       legend_panel(cl3$lab, cl3$pal), map_panel(z, "c_d", mk_scale(LB_S, PAL_S), cty, xlim, ylim, t("Automatic W5E5\nminus fixed (days)")), legend_panel(LB_S, PAL_S)) })
fig(map_grid(rows, c(1, 1, 1, 1, 0.55, 1, 0.42)) + cap("Median sowing date per grid cell: fixed calibrated date and automatic sowing (W5E5 1979-2017; MIROC6 Historical and Hist-nat 1990-2018, 50 realizations). Grey in the difference: cells with a fixed date (irrigated rice)."),
    "R5_fig3_sowing_dates", 12.4, 1.6 * length(CR) + 0.5)

# Figure 4: position in the window (W5E5, calibration choice)
P4 <- W[scenario == "w5e5" & calib_auto == TRUE]
P4[, `:=`(c_first = cut_s(pct_first_day, BR_P, LB_P), c_in = cut_s(pct_inside, BR_P, LB_P), c_last = cut_s(pct_last_day, BR_P, LB_P))]
rows <- lapply(seq_along(CR), function(k) { z <- P4[crop == CR[k]]; t <- function(s) if (k == 1) s; sc <- mk_scale(LB_P, PAL_P)
  list(map_panel(z, "c_first", sc, cty, xlim, ylim, t("Sown on the first day"), CROP_LAB[[CR[k]]]), map_panel(z, "c_in", sc, cty, xlim, ylim, t("Sown inside the window")),
       map_panel(z, "c_last", sc, cty, xlim, ylim, t("Sown on the last day (forced)")), legend_panel(LB_P, PAL_P)) })
fig(map_grid(rows, c(1, 1, 1, 0.45)) + cap("Share of seasons (%) by the day of sowing within the window, W5E5 1979-2017, automatic sowing (calibration choice)."),
    "R5_fig4_position", 8.2, 1.6 * length(CR) + 0.5)

# Figure 5: spread between years
S5 <- S[crop %in% CR & run == "autosow_std" & calib_auto == TRUE & period %in% c("1979-2017", "1990-2018") & scenario %in% c("w5e5", "historical")]
S5[, c_i := cut_s(sow_p75 - sow_p25, BR_I, LB_I)]
rows <- lapply(seq_along(CR), function(k) { t <- function(s) if (k == 1) s; sc <- mk_scale(LB_I, PAL_I)
  list(map_panel(S5[crop == CR[k] & scenario == "w5e5"], "c_i", sc, cty, xlim, ylim, t("W5E5, 1979-2017"), CROP_LAB[[CR[k]]]),
       map_panel(S5[crop == CR[k] & scenario == "historical"], "c_i", sc, cty, xlim, ylim, t("Historical, 1990-2018")), legend_panel(LB_I, PAL_I)) })
fig(map_grid(rows, c(1, 1, 0.45)) + cap("Year-to-year spread of the automatic sowing date: interquartile range (days) per grid cell."), "R5_fig5_spread", 5.6, 1.6 * length(CR) + 0.5)

# Figure 6: West Africa per year: mean sowing date of the automatically sown cells and share of forced seasons
T6 <- Y[country == "West Africa" & crop %in% CR & ((run == "autosow_std") | (run == "standard" & scenario == "w5e5"))]
yv6 <- if ("sow_mean" %in% names(T6)) "sow_mean" else "sow_median"
T6[, line := fifelse(run == "standard", "Fixed date (W5E5)", paste0("Automatic, ", SCEN_LAB[scenario]))]
T6[, crop_lab := factor(CROP_LAB[crop], levels = CROP_LAB[CR])]
col6 <- c("Fixed date (W5E5)" = "grey45", "Automatic, W5E5" = "#1B7837", "Automatic, Historical" = "#B2182B", "Automatic, Hist-nat" = "#2166AC")
p6a <- ggplot(T6, aes(year, .data[[yv6]], colour = line)) + geom_line(linewidth = 0.45) + facet_wrap(~crop_lab, nrow = 1, scales = "free_y") +
  scale_colour_manual(values = col6, limits = names(col6), name = NULL) +
  scale_y_continuous(breaks = function(l) unique(round(pretty(l))), labels = function(v) lab_dm(v)) +
  labs(x = NULL, y = if (yv6 == "sow_mean") "Mean sowing date" else "Median sowing date") + theme_rw()
p6 <- p6a
if ("pct_last_day" %in% names(T6)) {
  p6b <- ggplot(T6[run != "standard"], aes(year, 100 * pct_last_day / pmax(pct_auto, 1e-9), colour = line)) + geom_line(linewidth = 0.45) +
    facet_wrap(~crop_lab, nrow = 1) + scale_colour_manual(values = col6, limits = names(col6), name = NULL) + labs(x = "Harvest year", y = "Forced sowing (% of seasons)") + theme_rw()
  p6 <- (p6a + theme(legend.position = "top")) / (p6b + theme(legend.position = "none"))
}
fig(p6 + cap("West Africa per year: mean sowing date of all simulated cells and share of the automatically sown seasons that were forced on the last day of the window. MIROC6: 50 realizations pooled."),
    "R5_fig6_timeseries", 10.2, if ("pct_last_day" %in% names(T6)) 5.6 else 3.2)

# Figure 7: climate signal in the sowing date
mk <- function(rn, sc, pr) S[crop %in% CR & run == rn & scenario == sc & period == pr & calib_auto == TRUE, .(crop, GridID, lon, lat, v = sow_median)]
H7 <- merge(mk("autosow_std", "historical", "1990-2018"), mk("autosow_std", "hist-nat", "1990-2018")[, .(crop, GridID, n = v)], by = c("crop", "GridID"))[, d_hn := v - n]
E7 <- merge(mk("autosow_std", "historical", "1990-2018"), mk("autosow_std", "historical", "1961-1989")[, .(crop, GridID, e = v)], by = c("crop", "GridID"))[, d_re := v - e]
H7[, c := cut_s(d_hn, BR_s, LB_s)]; E7[, c := cut_s(d_re, BR_s, LB_s)]
rows <- lapply(seq_along(CR), function(k) { t <- function(s) if (k == 1) s; sc <- mk_scale(LB_s, PAL_S)
  list(map_panel(H7[crop == CR[k]], "c", sc, cty, xlim, ylim, t("Historical minus Hist-nat\n1990-2018"), CROP_LAB[[CR[k]]]),
       map_panel(E7[crop == CR[k]], "c", sc, cty, xlim, ylim, t("Historical: 1990-2018\nminus 1961-1989")), legend_panel(LB_s, PAL_S)) })
fig(map_grid(rows, c(1, 1, 0.45)) + cap("Change of the median automatic sowing date (days; positive = later). MIROC6, 50 realizations pooled."), "R5_fig7_climate_shift", 5.6, 1.6 * length(CR) + 0.5)

# Figure 8: adaptation choice
ym <- function(rn) S[crop %in% CR & run == rn & scenario == "w5e5" & period == "1979-2017", .(crop, GridID, y = mean_yield, s = sow_median)]
A8 <- merge(CL[crop %in% CR, .(crop, GridID, lon, lat, adapt_auto)], ym("adapt_autosow")[, .(crop, GridID, ya = y, sa = s)], by = c("crop", "GridID"))
A8 <- merge(A8, ym("autosow_std")[, .(crop, GridID, yc = y, sc = s)], by = c("crop", "GridID"), all.x = TRUE)
A8 <- merge(A8, ym("standard")[, .(crop, GridID, yf = as.numeric(y))], by = c("crop", "GridID"), all.x = TRUE)
A8[, `:=`(c_s = cut_c(as.numeric(ifelse(adapt_auto, sa, NA)), cl3), c_d = cut_s(as.numeric(ifelse(adapt_auto, sa - sc, NA))),
          c_ga = cut_g(as.numeric(ifelse(yf > 0, 100 * (ya - yf) / yf, NA))), c_gc = cut_g(as.numeric(ifelse(yf > 0, 100 * (yc - yf) / yf, NA))))]
LBG <- LB_G[1:7]; PALG <- PAL_G[1:7]
rows <- lapply(seq_along(CR), function(k) { z <- A8[crop == CR[k]]; t <- function(s) if (k == 1) s
  list(map_panel(z, "c_s", mk_scale(cl3$lab, cl3$pal), cty, xlim, ylim, t("Sowing date, adaptation"), CROP_LAB[[CR[k]]]), legend_panel(cl3$lab, cl3$pal),
       map_panel(z, "c_d", mk_scale(LB_S, PAL_S), cty, xlim, ylim, t("Sowing date: adaptation\nminus calibration (days)")), legend_panel(LB_S, PAL_S),
       map_panel(z, "c_gc", mk_scale(LBG, PALG), cty, xlim, ylim, t("Yield change (%)\ncalibration choice vs fixed")),
       map_panel(z, "c_ga", mk_scale(LBG, PALG), cty, xlim, ylim, t("Yield change (%)\nadaptation choice vs fixed")), legend_panel(LBG, PALG)) })
fig(map_grid(rows, c(1, 0.55, 1, 0.42, 1, 1, 0.42)) + cap("Adaptation choice (sowing setting with the highest mean yield of each cell) against the calibration choice and the fixed date, W5E5 1979-2017, median sowing date and mean yield."),
    "R5_fig8_adaptation", 12.4, 1.6 * length(CR) + 0.5)

# =========================================================================================================================
# Tables and numbers
nm <- character(0); put <- function(k, v) nm <<- c(nm, sprintf("\\newcommand{\\%s}{%s}", k, v))
pc <- function(v, lev) 100 * mean(v == lev, na.rm = TRUE)
t1 <- character(0); t2 <- character(0); t3 <- character(0); t4 <- character(0); csv <- list()
for (cr in CR) { k <- gsub("[^A-Za-z]", "", cr); z <- x1[crop == cr & calib_auto == TRUE]; n_all <- nrow(x1[crop == cr])
  # settings
  t1 <- c(t1, sprintf("%s & %s & %s & %s & %s & %s & %s & %s & %s & %s & %s \\\\", CROP_LAB[[cr]], fmt0(nrow(z)), fmt0(pc(z$calib_depth_cm, 5)), fmt0(pc(z$calib_depth_cm, 10)),
     fmt0(pc(z$calib_soil_water_pct, 10)), fmt0(pc(z$calib_soil_water_pct, 20)), fmt0(pc(z$calib_soil_water_pct, 40)),
     fmt0(pc(z$calib_window_half, 10)), fmt0(pc(z$calib_window_half, 20)), fmt0(pc(z$calib_window_half, 25)), fmt0(pc(z$calib_chosen_by, "cell: highest R2"))))
  put(paste0("RvSdateJan", k), fmt0(100 * mean(z$sdate == 1L, na.rm = TRUE))); put(paste0("RvSdate", k), lab_dm(stats::median(z$sdate, na.rm = TRUE)))
  put(paste0("RvCells", k), fmt0(nrow(z))); put(paste0("RvCellsAll", k), fmt0(n_all)); put(paste0("RvByCell", k), fmt0(pc(z$calib_chosen_by, "cell: highest R2")))
  # sowing dates and positions
  d <- D3[crop == cr & calib_auto == TRUE]; w <- P4[crop == cr]
  sh <- H7[crop == cr, mean(d_hn, na.rm = TRUE)]; re <- E7[crop == cr, mean(d_re, na.rm = TRUE)]
  t2 <- c(t2, sprintf("%s & %s & %s & %s & %s & %s & %s & %s & %s & %s \\\\", CROP_LAB[[cr]], lab_dm(stats::median(d$fixed_doy, na.rm = TRUE)), lab_dm(stats::median(d$w5, na.rm = TRUE)),
     lab_dm(stats::median(d$hi, na.rm = TRUE)), lab_dm(stats::median(d$hn, na.rm = TRUE)), sgn(stats::median(d$diff, na.rm = TRUE), 0), sgn(sh, 1),
     fmt0(mean(w$pct_first_day)), fmt0(mean(w$pct_inside)), fmt0(mean(w$pct_last_day))))
  put(paste0("RvFirst", k), fmt0(mean(w$pct_first_day))); put(paste0("RvInside", k), fmt0(mean(w$pct_inside))); put(paste0("RvForced", k), fmt0(mean(w$pct_last_day)))
  put(paste0("RvDiffFixed", k), sgn(stats::median(d$diff, na.rm = TRUE), 0)); put(paste0("RvShiftHN", k), sgn(sh, 1)); put(paste0("RvShiftRE", k), sgn(re, 1))
  put(paste0("RvDateWfive", k), lab_dm(stats::median(d$w5, na.rm = TRUE))); put(paste0("RvDateFixed", k), lab_dm(stats::median(d$fixed_doy, na.rm = TRUE)))
  put(paste0("RvIQR", k), fmt0(S5[crop == cr & scenario == "w5e5", mean(sow_p75 - sow_p25, na.rm = TRUE)]))
  put(paste0("RvIQRzero", k), fmt0(S5[crop == cr & scenario == "w5e5", 100 * mean(sow_p75 - sow_p25 == 0, na.rm = TRUE)]))
  # accuracy
  g <- function(rn, col) if (is.null(A)) NA_real_ else A[crop == cr & run == rn & observed == "obs_detrended" & country == "West Africa"][[col]][1]
  cvf <- file.path(AD, "tuning", sprintf("%s_cell_crossval.csv", cr)); cv <- if (file.exists(cvf)) fread(cvf) else NULL
  hd <- function(ver) if (is.null(cv)) NA_real_ else mean(cv$d[cv$version == ver], na.rm = TRUE)
  t3 <- c(t3, sprintf("%s & %s & %s & %s & %s & %s & %s & %s & %s \\\\", CROP_LAB[[cr]], fmt0(g("autosow_std", "pairs")),
     f2(g("standard", "R2")), f2(g("standard", "d")), sgn(g("standard", "PBIAS")),
     f2(g("autosow_std", "R2")), f2(g("autosow_std", "d")), sgn(g("autosow_std", "PBIAS")),
     sprintf("%s / %s", f2(hd("fixed date")), f2(hd("auto per cell (held-out)")))))
  for (rn in c("standard", "autosow_std")) for (mtr in c("R2", "d")) put(sprintf("Rv%s%s%s", if (rn == "standard") "Fix" else "Auto", gsub("2", "two", mtr), k), f2(g(rn, mtr)))
  put(paste0("RvHoldFix", k), f2(hd("fixed date"))); put(paste0("RvHoldAuto", k), f2(hd("auto per cell (held-out)")))
  # yields
  yv <- function(rn, sc, pr) S[crop == cr & run == rn & scenario == sc & period == pr, mean(mean_yield, na.rm = TRUE)]
  r <- c(fw = yv("standard", "w5e5", "1979-2017"), cw = yv("autosow_std", "w5e5", "1979-2017"), aw = yv("adapt_autosow", "w5e5", "1979-2017"),
         fh = yv("standard", "historical", "1990-2018"), ch = yv("autosow_std", "historical", "1990-2018"), ah = yv("adapt_autosow", "historical", "1990-2018"))
  p <- function(a, b) 100 * (r[[a]] - r[[b]]) / r[[b]]
  t4 <- c(t4, sprintf("%s & %s & %s & %s & %s & %s & %s & %s & %s & %s & %s \\\\", CROP_LAB[[cr]], fmt0(r[["fw"]]), fmt0(r[["cw"]]), fmt0(r[["aw"]]), sgn(p("cw", "fw")), sgn(p("aw", "fw")),
     fmt0(r[["fh"]]), fmt0(r[["ch"]]), fmt0(r[["ah"]]), sgn(p("ch", "fh")), sgn(p("ah", "fh"))))
  put(paste0("RvYcalW", k), sgn(p("cw", "fw"))); put(paste0("RvYadaW", k), sgn(p("aw", "fw"))); put(paste0("RvYcalH", k), sgn(p("ch", "fh"))); put(paste0("RvYadaH", k), sgn(p("ah", "fh")))
  csv[[cr]] <- data.table(crop = cr, cells_auto = nrow(z), fixed_median = stats::median(d$fixed_doy, na.rm = TRUE), auto_w5e5_median = stats::median(d$w5, na.rm = TRUE),
    shift_hist_minus_histnat = sh, pct_first = mean(w$pct_first_day), pct_inside = mean(w$pct_inside), pct_forced = mean(w$pct_last_day),
    yield_fixed_w5e5 = r[["fw"]], yield_calib_w5e5 = r[["cw"]], yield_adapt_w5e5 = r[["aw"]])
}
put("RvCellsCassava", fmt0(nrow(CL[crop == "Cassava"])))
# factual against counterfactual yield, as Table 1 of Report 2 (automatic sowing; last column: the same difference with the fixed date)
cff <- file.path(AD, "factual_counterfactual.csv"); t6 <- character(0)
if (file.exists(cff)) { CF <- fread(cff)
  for (cr in c(CR, "Cassava")) { z <- CF[crop == cr & run == "autosow_std"]; fx <- CF[crop == cr & run == "standard"]; if (!nrow(z)) next; k <- gsub("[^A-Za-z]", "", cr)
    t6 <- c(t6, sprintf("%s%s & %s & %s & %s & %s & %s (%s, %s) & %s & %s & %s & %s \\\\", CROP_LAB[[cr]], if (cr == "Cassava") "$^{a}$" else "",
      fmt0(z$productive_grids), fmt0(z$factual), fmt0(z$counterfactual), sgn(z$diff, 0), sgn(z$pct), sgn(z$pct_lo), sgn(z$pct_hi), sgn(z$pct_early),
      fmt0(z$pct_grids_lower), fmt0(z$pct_grids_higher), if (nrow(fx)) sgn(fx$pct) else "--"))
    put(paste0("RvCF", k), sgn(z$pct)); put(paste0("RvCFfix", k), if (nrow(fx)) sgn(fx$pct) else "--") }
  fwrite(CF, file.path(RT, "t_r5_factual_counterfactual.csv"))
} else for (cr in c(CR, "Cassava")) { k <- gsub("[^A-Za-z]", "", cr); put(paste0("RvCF", k), "--"); put(paste0("RvCFfix", k), "--") }
writeLines(t6, file.path(RT, "t_r5_cf.tex"))
writeLines(t1, file.path(RT, "t_r5_settings.tex")); writeLines(t2, file.path(RT, "t_r5_sowing.tex")); writeLines(t3, file.path(RT, "t_r5_accuracy.tex")); writeLines(t4, file.path(RT, "t_r5_yield.tex"))
fwrite(rbindlist(csv), file.path(RT, "t_r5_summary.csv"))
# appendix: median automatic sowing date and difference to the fixed date by country (W5E5)
C5 <- merge(D3[calib_auto == TRUE], CL[, .(crop, GridID, country)], by = c("crop", "GridID"))[, .(w5 = stats::median(w5, na.rm = TRUE), df = stats::median(diff, na.rm = TRUE), n = .N), by = .(country, crop)]
ct <- sort(unique(C5$country)); t5 <- character(0)
for (c0 in ct) t5 <- c(t5, paste0(c0, " & ", paste(vapply(CR, function(cr) { z <- C5[country == c0 & crop == cr]; if (!nrow(z)) "--" else sprintf("%s (%s)", lab_dm(z$w5), sgn(z$df, 0)) }, ""), collapse = " & "), " \\\\"))
writeLines(t5, file.path(RT, "t_r5_country.tex")); fwrite(C5, file.path(RT, "t_r5_country.csv"))
writeLines(c("% numbers for Report 5 (RW_80_report5_autosow.R) - do not edit by hand", nm), file.path(RT, "numbers_r5.tex"))
log_msg("Report 5: %d figures, tables and %d numbers in %s", length(list.files(RF)), length(nm), R5)
