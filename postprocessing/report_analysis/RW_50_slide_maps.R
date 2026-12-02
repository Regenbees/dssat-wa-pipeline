# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : reports_work/codes/RW_50_slide_maps.R
# =============================================================================
# Wide map layouts for slides (16:9): crops across, effects or measures down, one legend per row, Google Sans text.
# Reads the tables written by RW_30 and RW_40 and the Report 2 grid statistics. Output figures_review/slide_*.png.
#   LANG=en_US.UTF-8 Rscript RW_50_slide_maps.R

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1])) else getwd() })
source(file.path(.sd, "RW_00_config.R"))
FONT <- "Google Sans"
cty <- load_map(); lk <- lookup(); xlim <- range(lk$lon) + c(-0.5, 0.5); ylim <- range(lk$lat) + c(-0.5, 0.5)
sp <- function(x, var, scale, title = NULL, ylab = NULL) map_panel(x, var, scale, cty, xlim, ylim, title, ylab) +
  theme(text = element_text(family = FONT), plot.title = element_text(family = FONT, size = 10, face = "bold", hjust = 0.5),
        axis.title.y = element_text(family = FONT, size = 9.5, face = "bold", angle = 90))
lp <- function(levels, pal) legend_panel(levels, pal) + theme(legend.text = element_text(family = FONT, size = 7.5))
cap <- function(s) plot_annotation(caption = s, theme = theme(plot.caption = element_text(family = FONT, size = 8, hjust = 0, colour = "grey30")))
scD <- scale_fill_manual(values = setNames(PAL_D, LB_D), limits = LB_D, drop = FALSE, na.translate = FALSE)
slide_save <- function(p, name, w = 12.5, h = 5.9) save_fig(p, name, w, h)
grid_rows <- function(rows) map_grid(rows, c(rep(1, length(CROPS)), 0.55))

# ---- Report 2: difference factual minus counterfactual (one row) and absolute yield (factual) -------------------------
R2 <- file.path(WORK, "r2_stage", "transfer", "results_report2")
G2 <- rbindlist(lapply(CROPS, function(cr) { x <- fread(file.path(R2, sprintf("%s_grid_stats.csv", cr)))[productive == TRUE]; x[, crop := cr] }))
G2 <- merge(G2[, setdiff(names(G2), c("lon", "lat")), with = FALSE], lk[, .(GridID, lon, lat)], by = "GridID")
r_diff <- lapply(seq_along(CROPS), function(k) { x <- copy(G2[crop == CROPS[k]]); x[, cl := cut_d(pct_recent, p_diff < 0.05)]
  sp(x, "cl", scD, CROP_LAB[[CROPS[k]]], if (k == 1) "Difference (%)") })
slide_save(grid_rows(list(c(r_diff, list(lp(LB_D, PAL_D)))) ) +
  cap("Factual (historical) minus counterfactual (hist-nat) mean yield, % of counterfactual; MIROC6, 50 + 50 realizations, 1990-2018; grey: not significant."),
  "slide_R2_difference", 12.5, 3.3)

# ---- Report 3: total, climate, CO2 effects ---------------------------------------------------------------------------
G3 <- fread(file.path(TABS, "R3_cell_decomposition.csv"))
eff <- list(c("pct_total", "p_total", "Total change (%)"), c("pct_climate", "p_climate", "Climate effect (%)"), c("pct_co2", "p_co2", "CO2 effect (%)"))
rows <- lapply(seq_along(eff), function(i) c(lapply(seq_along(CROPS), function(k) { x <- copy(G3[crop == CROPS[k]]); x[, cl := cut_d(get(eff[[i]][1]), get(eff[[i]][2]) < 0.05)]
  sp(x, "cl", scD, if (i == 1) CROP_LAB[[CROPS[k]]], if (k == 1) eff[[i]][3]) }), list(lp(LB_D, PAL_D))))
slide_save(grid_rows(rows) + cap("Total = historical minus hist-nat; climate effect = historicalLowCO2 (284 ppm CO2) minus hist-nat; CO2 effect = historical minus historicalLowCO2. MIROC6, 1990-2018; grey: not significant."),
           "slide_R3_decomposition", 12.5, 6.0)

# ---- Report 4: measures (historical, W5E5) ---------------------------------------------------------------------------
G4 <- fread(file.path(TABS, "R4_cell_adaptation.csv"))
MEAS <- c(adapt_irr = "Irrigation", adapt_fert_L2 = "Nitrogen", adapt_both_L2 = "Irrigation + nitrogen")
LBU <- c(LB_G, "unchanged"); PALU <- c(PAL_G, "#E8DFC8"); scU <- scale_fill_manual(values = setNames(PALU, LBU), limits = LBU, drop = FALSE, na.translate = FALSE)
for (sc in c("historical", "w5e5")) {
  rows <- lapply(seq_along(MEAS), function(i) c(lapply(seq_along(CROPS), function(k) { x <- copy(G4[crop == CROPS[k] & scen == sc & run == names(MEAS)[i]])
    x[, cl := factor(ifelse(abs(d) < 1e-6, "unchanged", as.character(cut_g(pct, p < 0.05))), levels = LBU)]
    sp(x, "cl", scU, if (i == 1) CROP_LAB[[CROPS[k]]], if (k == 1) MEAS[[i]]) }), list(lp(LBU, PALU))))
  slide_save(grid_rows(rows) + cap(if (sc == "w5e5") "Change in mean yield against the calibrated management (%), W5E5, 1979-2017." else
             "Change in mean yield against the calibrated management (%), MIROC6 historical, 1990-2018, 50 realizations (paired); grey: not significant; unchanged: rice provinces already irrigated."),
             paste0("slide_R4_measures_", sc), 12.5, 6.0)
}

# ---- Report 4: best sowing date ---------------------------------------------------------------------------------------
B <- fread(file.path(TABS, "R4_cell_best_sowing.csv"))
LB_S <- c("-20", "-10", "0 (calibrated)", "+10", "+20"); PAL_S <- c("#8C510A", "#D8B365", "#F5F5F5", "#5AB4AC", "#01665E")
LB_B <- c("0 to 5", "5 to 10", "10 to 20", "20 to 50", "> 50"); PAL_B <- c("#F7F7F7", "#D1E5F0", "#92C5DE", "#4393C3", "#2166AC")
r1 <- lapply(seq_along(CROPS), function(k) { x <- copy(B[crop == CROPS[k]]); x[, cs := factor(LB_S[match(best, c(-20, -10, 0, 10, 20))], levels = LB_S)]
  sp(x, "cs", scale_fill_manual(values = setNames(PAL_S, LB_S), limits = LB_S, drop = FALSE), CROP_LAB[[CROPS[k]]], if (k == 1) "Best shift (days)") })
r2 <- lapply(seq_along(CROPS), function(k) { x <- copy(B[crop == CROPS[k]]); x[, cg := cut(gain, c(-Inf, 5, 10, 20, 50, Inf), labels = LB_B, right = FALSE)]
  sp(x, "cg", scale_fill_manual(values = setNames(PAL_B, LB_B), limits = LB_B, drop = FALSE), NULL, if (k == 1) "Gain (%)") })
slide_save(grid_rows(list(c(r1, list(lp(LB_S, PAL_S))), c(r2, list(lp(LB_B, PAL_B))))) +
  cap("Best of five sowing dates (-20, -10, 0, +10, +20 days) per cell and its gain over the calibrated date; MIROC6 historical, 1990-2018, ensemble mean."),
  "slide_R4_best_sowing", 12.5, 4.4)
log_msg("done")
