# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : reports_work/codes/RW_40_report4_adaptation.R
# =============================================================================
# REPORT 4: ADAPTATION MEASURES AND SOWING DATES, against the standard run (calibrated management), for the MIROC6 historical
# and hist-nat ensembles (recent period 1990-2018, paired by realization) and the W5E5 run (1979-2017).
#   measures   irrigation (adapt_irr), nitrogen L2 (adapt_fert_L2), both (adapt_both_L2)
#   sowing     -20, -10, +10, +20 days from the calibrated sowing date (sow_m20 ... sow_p20)
# Figures figures_review/R4_*.png, tables tables/R4_*.csv.
#
#   LANG=en_US.UTF-8 Rscript RW_40_report4_adaptation.R

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1])) else getwd() })
source(file.path(.sd, "RW_00_config.R"))
cty <- load_map(); lk <- lookup(); xlim <- range(lk$lon) + c(-0.5, 0.5); ylim <- range(lk$lat) + c(-0.5, 0.5)
MEAS <- c(adapt_irr = "Irrigation", adapt_fert_L2 = "Nitrogen", adapt_both_L2 = "Irrigation + nitrogen")
SOW  <- c(sow_m20 = -20, sow_m10 = -10, standard = 0, sow_p10 = 10, sow_p20 = 20)
var_of <- function(sc) if (sc == "w5e5") "m_7917" else "m_recent"

# ---- per cell change of every run against the standard run ------------------------------------------------------------
cmp_all <- function(runs) rbindlist(lapply(CROPS, function(cr) { pc <- productive(cr); rbindlist(lapply(c("historical", "hist-nat", "w5e5"), function(sc) {
  B <- read_cell("standard", cr, sc, var_of(sc))[GridID %in% pc]
  rbindlist(lapply(runs, function(r) { A <- read_cell(r, cr, sc, var_of(sc)); if (is.null(A)) return(NULL)
    x <- paired_cmp(A[GridID %in% pc], B); if (sc == "w5e5") x[, p := 0]; x[, `:=`(run = r, scen = sc, crop = cr)] })) })) }))
G <- cmp_all(names(MEAS)); G <- merge(G, lk[, .(GridID, lon, lat, country)], by = "GridID")
fwrite(G, file.path(TABS, "R4_cell_adaptation.csv"))

# ---- Fig R4_1 / R4_2: maps of the gain per measure (historical, W5E5) -------------------------------------------------
gain_maps <- function(sc, name, note) {
  rows <- list()
  for (k in seq_along(CROPS)) { cr <- CROPS[k]; x <- G[crop == cr & scen == sc]
    LBU <- c(LB_G, "unchanged"); PALU <- c(PAL_G, "#E8DFC8")
    sc_g <- scale_fill_manual(values = setNames(PALU, LBU), limits = LBU, drop = FALSE, na.translate = FALSE)
    pan <- lapply(seq_along(MEAS), function(j) { y <- copy(x[run == names(MEAS)[j]]); y[, cl := factor(ifelse(abs(d) < 1e-6, "unchanged", as.character(cut_g(pct, p < 0.05))), levels = LBU)]
      map_panel(y, "cl", sc_g, cty, xlim, ylim, if (k == 1) MEAS[[j]], if (j == 1) CROP_LAB[[cr]]) })
    rows[[k]] <- c(pan, list(legend_panel(LBU, PALU))) }
  save_fig(map_grid(rows, c(1, 1, 1, 0.45)) + plot_annotation(caption = note, theme = theme(plot.caption = element_text(family = FONT, size = 7, hjust = 0))), name, 6.9, 7.0)
}
gain_maps("historical", "R4_fig1_maps_measures_historical", "Change in mean yield against the calibrated management (%), MIROC6 historical, 1990-2018, 50 realizations (paired); grey: not significant.")
gain_maps("w5e5", "R4_fig2_maps_measures_w5e5", "Change in mean yield against the calibrated management (%), W5E5, 1979-2017.")
gain_maps("hist-nat", "R4_fig2b_maps_measures_histnat", "Change in mean yield against the calibrated management (%), MIROC6 hist-nat, 1990-2018, 50 realizations (paired); grey: not significant.")

# ---- Fig R4_3: distribution of seasonal yields with each measure (historical) -----------------------------------------
LABM <- c(standard = "Calibrated management", MEAS)
COLM <- c(standard = "grey30", adapt_irr = "#2171B5", adapt_fert_L2 = "#E08214", adapt_both_L2 = "#1B7837")
D <- rbindlist(lapply(CROPS, function(cr) rbindlist(lapply(names(LABM), function(r) { d <- read_dist(r, cr, "historical"); if (is.null(d)) NULL else d[country == "West Africa"][, `:=`(run = r, crop = cr)] }))))
D <- smooth_dist(D, by = c("crop", "run")); D[, dens_s := dens]       # smooth bell-shaped curves (kernel density)
D[, `:=`(crop = factor(CROP_LAB[crop], levels = CROP_LAB[CROPS]), run = factor(run, levels = names(LABM)))]
p3 <- ggplot(D[!is.na(dens_s)], aes(x, dens_s, colour = run)) + geom_line(linewidth = 0.6) + facet_wrap(~crop, scales = "free", ncol = 3) +
  scale_colour_manual(values = COLM, labels = LABM, name = NULL) + scale_x_continuous(labels = function(v) format(v, big.mark = ",", scientific = FALSE, trim = TRUE)) +
  labs(x = "Seasonal yield (kg/ha), MIROC6 historical, 1990-2018", y = "Density") + theme_rw(8) + theme(axis.text.y = element_blank(), axis.ticks.y = element_blank())
save_fig(p3, "R4_fig3_distribution_measures", 7.2, 4.6)

# ---- country and West Africa gains (realization means), all scenarios ------------------------------------------------
dom_gain <- function(runs) rbindlist(lapply(CROPS, function(cr) rbindlist(lapply(c("historical", "hist-nat", "w5e5"), function(sc) {
  yrs <- if (sc == "w5e5") P_W5E5 else P_RECENT
  B <- read_domain("standard", cr, sc)[year %in% yrs, .(b = mean(yield)), by = .(gcm, country)]
  rbindlist(lapply(runs, function(r) { A <- read_domain(r, cr, sc); if (is.null(A)) return(NULL)
    A <- A[year %in% yrs, .(a = mean(yield)), by = .(gcm, country)]
    merge(A, B, by = c("gcm", "country"))[, .(pct = 100 * mean((a - b) / b), lo = quantile(100 * (a - b) / b, 0.05), hi = quantile(100 * (a - b) / b, 0.95),
                                              base = mean(b), new = mean(a)), by = country][, `:=`(run = r, scen = sc, crop = cr)] })) }))))
CG <- dom_gain(names(MEAS)); fwrite(CG, file.path(TABS, "R4_country_measures.csv"))

# ---- Fig R4_4: country gains per measure (historical) -----------------------------------------------------------------
X <- CG[scen == "historical"]; ord <- c(sort(setdiff(unique(X$country), "West Africa"), decreasing = TRUE), "West Africa")
X[, `:=`(country = factor(country, levels = ord), crop = factor(CROP_LAB[crop], levels = CROP_LAB[CROPS]), run = factor(run, levels = names(MEAS), labels = MEAS))]
p4 <- ggplot(X, aes(pct, country, fill = run)) + geom_vline(xintercept = 0, colour = "grey40", linewidth = 0.3) +
  geom_col(position = position_dodge2(width = 0.8, reverse = TRUE), width = 0.75) + facet_wrap(~crop, nrow = 1, scales = "free_x") +
  scale_fill_manual(values = setNames(COLM[names(MEAS)], MEAS), name = NULL) + labs(x = "Change in mean yield, MIROC6 historical, 1990-2018 (%)", y = NULL) + theme_rw(7.5)
save_fig(p4, "R4_fig4_country_measures", 9.0, 4.6)

# ---- Fig R4_5: gain of each measure under the three climates (West Africa) --------------------------------------------
Y <- CG[country == "West Africa"]; Y[, `:=`(crop = factor(CROP_LAB[crop], levels = rev(CROP_LAB[CROPS])), run = factor(run, levels = names(MEAS), labels = MEAS),
                                            scen = factor(scen, levels = c("hist-nat", "historical", "w5e5"), labels = c("Hist-nat", "Historical", "W5E5")))]
p5 <- ggplot(Y, aes(pct, crop, colour = scen)) + geom_linerange(aes(xmin = lo, xmax = hi), position = position_dodge(width = 0.6), linewidth = 0.5) +
  geom_point(position = position_dodge(width = 0.6), size = 1.8) + facet_wrap(~run, nrow = 1) +
  scale_colour_manual(values = c("Hist-nat" = COL_SCEN[["hist-nat"]], Historical = COL_SCEN[["historical"]], W5E5 = COL_SCEN[["w5e5"]]), name = NULL) +
  labs(x = "Gain in mean yield, West Africa (%), 5-95 % range over realizations", y = NULL) + theme_rw(8)
save_fig(p5, "R4_fig5_gain_by_climate", 7.4, 3.2)

# ---- sowing dates ----------------------------------------------------------------------------------------------------
SG <- dom_gain(setdiff(names(SOW), "standard")); SG <- rbind(SG, unique(SG[, .(country, scen, crop)])[, `:=`(pct = 0, lo = 0, hi = 0, base = NA_real_, new = NA_real_, run = "standard")])
SG[, shift := SOW[run]]; fwrite(SG, file.path(TABS, "R4_country_sowing.csv"))
# Fig R4_6 response curves, West Africa
Z <- SG[country == "West Africa"]; Z[, `:=`(crop = factor(CROP_LAB[crop], levels = CROP_LAB[CROPS]), scen = factor(scen, levels = c("hist-nat", "historical", "w5e5"), labels = c("Hist-nat", "Historical", "W5E5")))]
p6 <- ggplot(Z, aes(shift, pct, colour = scen, fill = scen)) + geom_hline(yintercept = 0, colour = "grey50", linewidth = 0.3) +
  geom_ribbon(aes(ymin = lo, ymax = hi), alpha = 0.12, colour = NA) + geom_line(linewidth = 0.6) + geom_point(size = 1.4) +
  facet_wrap(~crop, nrow = 1) + scale_x_continuous(breaks = c(-20, -10, 0, 10, 20)) +
  scale_colour_manual(values = c("Hist-nat" = COL_SCEN[["hist-nat"]], Historical = COL_SCEN[["historical"]], W5E5 = COL_SCEN[["w5e5"]]), name = NULL) +
  scale_fill_manual(values = c("Hist-nat" = COL_SCEN[["hist-nat"]], Historical = COL_SCEN[["historical"]], W5E5 = COL_SCEN[["w5e5"]]), name = NULL) +
  labs(x = "Sowing date shift from the calibrated date (days)", y = "Change in mean yield, West Africa (%)") + theme_rw(8)
save_fig(p6, "R4_fig6_sowing_response", 8.0, 3.0)
# Fig R4_7 country x shift heat map (historical)
H <- SG[scen == "historical" & run != "standard"]; H[, `:=`(country = factor(country, levels = ord), crop = factor(CROP_LAB[crop], levels = CROP_LAB[CROPS]))]
p7 <- ggplot(H, aes(factor(shift), country, fill = pct)) + geom_tile(colour = "white") + geom_text(aes(label = sprintf("%.0f", pct)), size = 2, family = FONT) +
  facet_wrap(~crop, nrow = 1) + scale_fill_gradient2(low = "#B2182B", mid = "#F7F7F7", high = "#2166AC", midpoint = 0, limits = c(-30, 30), oob = scales::squish, name = "%") +
  labs(x = "Sowing date shift (days)", y = NULL) + theme_rw(7.5) + theme(panel.grid = element_blank(), legend.position = "right")
save_fig(p7, "R4_fig7_sowing_country", 8.6, 4.4)
# Fig R4_8 maps: best shift per cell and its gain (historical, ensemble means)
B <- rbindlist(lapply(CROPS, function(cr) { pc <- productive(cr)
  m <- rbindlist(lapply(names(SOW), function(r) { x <- read_cell(r, cr, "historical"); if (is.null(x)) NULL else x[GridID %in% pc, .(m = mean(v)), by = GridID][, shift := SOW[[r]]] }))
  b <- m[, .(best = shift[which.max(m)], gain = 100 * (max(m) - m[shift == 0]) / m[shift == 0]), by = GridID]; b[, crop := cr]; b }))
B <- merge(B, lk[, .(GridID, lon, lat)], by = "GridID"); fwrite(B, file.path(TABS, "R4_cell_best_sowing.csv"))
LB_S <- c("-20", "-10", "0 (calibrated)", "+10", "+20"); PAL_S <- c("#8C510A", "#D8B365", "#F5F5F5", "#5AB4AC", "#01665E")
LB_B <- c("0 to 5", "5 to 10", "10 to 20", "20 to 50", "> 50"); PAL_B <- c("#F7F7F7", "#D1E5F0", "#92C5DE", "#4393C3", "#2166AC")
rows <- list()
for (k in seq_along(CROPS)) { cr <- CROPS[k]; x <- copy(B[crop == cr])
  x[, cs := factor(LB_S[match(best, c(-20, -10, 0, 10, 20))], levels = LB_S)]; x[, cg := cut(gain, c(-Inf, 5, 10, 20, 50, Inf), labels = LB_B, right = FALSE)]
  rows[[k]] <- list(map_panel(x, "cs", scale_fill_manual(values = setNames(PAL_S, LB_S), limits = LB_S, drop = FALSE), cty, xlim, ylim, if (k == 1) "Best sowing shift (days)", CROP_LAB[[cr]]),
                    legend_panel(LB_S, PAL_S),
                    map_panel(x, "cg", scale_fill_manual(values = setNames(PAL_B, LB_B), limits = LB_B, drop = FALSE), cty, xlim, ylim, if (k == 1) "Gain over calibrated date (%)"),
                    legend_panel(LB_B, PAL_B)) }
save_fig(map_grid(rows, c(1, 0.45, 1, 0.4)) + plot_annotation(caption = "MIROC6 historical, 1990-2018, ensemble mean of 50 realizations; best of the five tested sowing dates per cell.",
         theme = theme(plot.caption = element_text(family = FONT, size = 7, hjust = 0))), "R4_fig8_maps_best_sowing", 5.6, 7.0)

# ---- numbers ---------------------------------------------------------------------------------------------------------
print(dcast(CG[country == "West Africa"], crop + run ~ scen, value.var = "pct")[, lapply(.SD, function(v) if (is.numeric(v)) round(v, 1) else v)])
print(dcast(SG[country == "West Africa" & scen == "historical"], crop ~ shift, value.var = "pct")[, lapply(.SD, function(v) if (is.numeric(v)) round(v, 1) else v)])
log_msg("done")
