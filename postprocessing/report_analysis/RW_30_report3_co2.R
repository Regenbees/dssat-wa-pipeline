# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : reports_work/codes/RW_30_report3_co2.R
# =============================================================================
# REPORT 3: CO2 SENSITIVITY. Three MIROC6 ensembles (50 realizations each, recent period 1990-2018, productive cells):
#   hist-nat            natural forcing, CO2 284.7 ppm in the weather files                (standard run)
#   historical          historical forcing, CO2 rising 316 to 414 ppm                      (standard run)
#   historicalLowCO2    historical weather with CO2 fixed at 284 ppm                       (run co2_284)
# Decomposition per cell:  total = historical - hist-nat (Welch test)
#                          climate effect = historicalLowCO2 - hist-nat (Welch test)
#                          CO2 effect = historical - historicalLowCO2 (paired by realization: same weather)
# Figures (figures_review/R3_*.png) and tables (tables/R3_*.csv).
#
#   LANG=en_US.UTF-8 Rscript RW_30_report3_co2.R

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1])) else getwd() })
source(file.path(.sd, "RW_00_config.R"))
cty <- load_map(); lk <- lookup(); xlim <- range(lk$lon) + c(-0.5, 0.5); ylim <- range(lk$lat) + c(-0.5, 0.5)
LAB3 <- c(`hist-nat` = "Hist-nat (284.7 ppm)", historical = "Historical (rising CO2)", co2_284 = "HistoricalLowCO2 (284 ppm)")

# ---- per cell decomposition --------------------------------------------------------------------------------------------
G <- rbindlist(lapply(CROPS, function(cr) {
  pc <- productive(cr)
  H <- read_cell("standard", cr, "historical")[GridID %in% pc]; N <- read_cell("standard", cr, "hist-nat")[GridID %in% pc]
  K <- read_cell("co2_284", cr, "historicalLowCO2")[GridID %in% pc]
  tot <- welch_cmp(H, N)[, .(GridID, mean_hist = mean_a, mean_histnat = mean_b, pct_total = pct, p_total = p)]
  cli <- welch_cmp(K, N)[, .(GridID, mean_284 = mean_a, pct_climate = pct, p_climate = p)]
  co2 <- paired_cmp(H, K)[, .(GridID, pct_co2 = pct, p_co2 = p)]
  x <- Reduce(function(a, b) merge(a, b, by = "GridID"), list(tot, cli, co2)); x[, crop := cr]; merge(x, lk[, .(GridID, lon, lat, country)], by = "GridID")
}))
fwrite(G, file.path(TABS, "R3_cell_decomposition.csv"))

# ---- Fig R3_1: maps, mean yield and the three effects ----------------------------------------------------------------
rows <- list()
for (k in seq_along(CROPS)) {
  cr <- CROPS[k]; x <- copy(G[crop == cr])
  yc <- yield_classes(c(x$mean_hist, x$mean_histnat)); pal <- PAL_Y[seq_along(yc$lab)]
  x[, cY := cut(mean_hist, c(yc$br, Inf), labels = yc$lab, right = FALSE, include.lowest = TRUE)]
  x[, cT := cut_d(pct_total, p_total < 0.05)]; x[, cC := cut_d(pct_climate, p_climate < 0.05)]; x[, cK := cut_d(pct_co2, p_co2 < 0.05)]
  scY <- scale_fill_manual(values = setNames(pal, yc$lab), limits = yc$lab, drop = FALSE, na.translate = FALSE)
  scD <- scale_fill_manual(values = setNames(PAL_D, LB_D), limits = LB_D, drop = FALSE, na.translate = FALSE)
  first <- k == 1
  rows[[k]] <- list(map_panel(x, "cY", scY, cty, xlim, ylim, if (first) "Historical yield", CROP_LAB[[cr]]), legend_panel(yc$lab, pal),
                    map_panel(x, "cT", scD, cty, xlim, ylim, if (first) "Total change (%)"),
                    map_panel(x, "cC", scD, cty, xlim, ylim, if (first) "Climate effect (%)"),
                    map_panel(x, "cK", scD, cty, xlim, ylim, if (first) "CO2 effect (%)"), legend_panel(LB_D, PAL_D))
}
save_fig(map_grid(rows, c(1, 0.36, 1, 1, 1, 0.5)) + plot_annotation(caption = "Yield in kg/ha (cassava t/ha). Recent period 1990-2018, ensemble mean of 50 realizations; grey: not significant (p >= 0.05).", theme = theme(plot.caption = element_text(family = FONT, size = 7, hjust = 0))), "R3_fig1_maps_decomposition", 8.4, 6.8)

# ---- Fig R3_2: distribution of seasonal yields, three ensembles --------------------------------------------------------
D <- rbindlist(lapply(CROPS, function(cr) rbindlist(list(
  read_dist("standard", cr, "hist-nat")[, s := "hist-nat"], read_dist("standard", cr, "historical")[, s := "historical"],
  read_dist("co2_284", cr, "historicalLowCO2")[, s := "co2_284"]))[country == "West Africa"][, crop := cr]))
# smooth bell-shaped curves (kernel density of the binned seasonal yields)
D <- smooth_dist(D, by = c("crop", "s")); D[, dens_s := dens]
D[, `:=`(crop = factor(CROP_LAB[crop], levels = CROP_LAB[CROPS]), s = factor(s, levels = names(LAB3)))]
M <- G[, .(hist = mean(mean_hist), histnat = mean(mean_histnat), co2 = mean(mean_284)), by = crop]
p2 <- ggplot(D[!is.na(dens_s)], aes(x, dens_s, colour = s)) + geom_line(linewidth = 0.6) +
  facet_wrap(~crop, scales = "free", ncol = 3) +
  scale_colour_manual(values = c(`hist-nat` = COL_SCEN[["hist-nat"]], historical = COL_SCEN[["historical"]], co2_284 = COL_SCEN[["co2_284"]]), labels = LAB3, name = NULL) +
  scale_x_continuous(labels = function(v) format(v, big.mark = ",", scientific = FALSE, trim = TRUE)) +
  labs(x = "Seasonal yield (kg/ha)", y = "Density") + theme_rw(8) + theme(axis.text.y = element_blank(), axis.ticks.y = element_blank())
save_fig(p2, "R3_fig2_distribution", 7.2, 4.6)

# ---- Fig R3_3: West Africa series, three ensembles ---------------------------------------------------------------------
TS <- rbindlist(lapply(CROPS, function(cr) rbindlist(list(
  read_domain("standard", cr, "hist-nat")[, s := "hist-nat"], read_domain("standard", cr, "historical")[, s := "historical"],
  read_domain("co2_284", cr, "historicalLowCO2")[, s := "co2_284"]))[country == "West Africa" & year %in% YEARS_ALL][, crop := cr]))
TS2 <- TS[, .(mean = mean(yield), p05 = quantile(yield, 0.05), p95 = quantile(yield, 0.95)), by = .(crop, s, year)]
TS2[, `:=`(crop = factor(CROP_LAB[crop], levels = CROP_LAB[CROPS]), s = factor(s, levels = names(LAB3)))]
p3 <- ggplot(TS2, aes(year, mean, colour = s, fill = s)) + geom_ribbon(aes(ymin = p05, ymax = p95), alpha = 0.15, colour = NA) + geom_line(linewidth = 0.6) +
  scale_colour_manual(values = c(`hist-nat` = COL_SCEN[["hist-nat"]], historical = COL_SCEN[["historical"]], co2_284 = COL_SCEN[["co2_284"]]), labels = LAB3, name = NULL) +
  scale_fill_manual(values = c(`hist-nat` = COL_SCEN[["hist-nat"]], historical = COL_SCEN[["historical"]], co2_284 = COL_SCEN[["co2_284"]]), labels = LAB3, name = NULL) +
  facet_wrap(~crop, ncol = 2, scales = "free_y") + scale_y_continuous(labels = function(v) format(v, big.mark = ",", scientific = FALSE, trim = TRUE)) +
  labs(x = "Harvest year", y = "Mean yield of productive cells (kg/ha)") + theme_rw(8)
save_fig(p3, "R3_fig3_timeseries", 7.0, 6.4)

# ---- Fig R3_4: CO2 effect over time (paired by realization) ------------------------------------------------------------
E <- merge(TS[s == "historical", .(crop, gcm, year, h = yield)], TS[s == "co2_284", .(crop, gcm, year, k = yield)], by = c("crop", "gcm", "year"))
E <- E[, .(pct = 100 * (h - k) / k), by = .(crop, gcm, year)][, .(mean = mean(pct), p05 = quantile(pct, 0.05), p95 = quantile(pct, 0.95)), by = .(crop, year)]
E[, crop := factor(CROP_LAB[crop], levels = CROP_LAB[CROPS])]
fwrite(E, file.path(TABS, "R3_co2_effect_by_year.csv"))
p4 <- ggplot(E, aes(year, mean, colour = crop, fill = crop)) + geom_hline(yintercept = 0, colour = "grey50", linewidth = 0.3) +
  geom_ribbon(aes(ymin = p05, ymax = p95), alpha = 0.12, colour = NA) + geom_line(linewidth = 0.7) +
  scale_colour_brewer(palette = "Dark2", name = NULL) + scale_fill_brewer(palette = "Dark2", name = NULL) +
  labs(x = "Harvest year", y = "CO2 effect on yield (%)\nhistorical minus historicalLowCO2") + theme_rw(8)
save_fig(p4, "R3_fig4_co2_effect_time", 6.0, 3.8)

# ---- Fig R3_5: country decomposition (realization means of the recent period) -----------------------------------------
CY <- rbindlist(lapply(CROPS, function(cr) {
  y <- rbindlist(list(read_domain("standard", cr, "hist-nat")[, s := "N"], read_domain("standard", cr, "historical")[, s := "H"],
                      read_domain("co2_284", cr, "historicalLowCO2")[, s := "K"]))[year %in% P_RECENT]
  m <- y[, .(m = mean(yield)), by = .(s, gcm, country)]
  W <- dcast(m, gcm + country ~ s, value.var = "m")
  # total and climate: ensemble means (realizations are not paired); interval: bootstrap of realization means
  set.seed(1)
  W[, .(total = 100 * (mean(H) - mean(N)) / mean(N), climate = 100 * (mean(K) - mean(N)) / mean(N), co2 = 100 * mean((H - K) / K),
        co2_lo = quantile(100 * (H - K) / K, 0.05), co2_hi = quantile(100 * (H - K) / K, 0.95),
        tot_lo = quantile(replicate(500, { a <- sample(H, replace = TRUE); b <- sample(N, replace = TRUE); 100 * (mean(a) - mean(b)) / mean(b) }), 0.05),
        tot_hi = quantile(replicate(500, { a <- sample(H, replace = TRUE); b <- sample(N, replace = TRUE); 100 * (mean(a) - mean(b)) / mean(b) }), 0.95)),
    by = country][, crop := cr]
}))
fwrite(CY, file.path(TABS, "R3_country_decomposition.csv"))
L <- melt(CY, id.vars = c("crop", "country"), measure.vars = c("climate", "co2", "total"), variable.name = "part", value.name = "pct")
ord <- c(sort(setdiff(unique(L$country), "West Africa"), decreasing = TRUE), "West Africa")
L[, `:=`(country = factor(country, levels = ord), crop = factor(CROP_LAB[crop], levels = CROP_LAB[CROPS]),
         part = factor(part, levels = c("climate", "co2", "total"), labels = c("Climate effect", "CO2 effect", "Total change")))]
p5 <- ggplot(L, aes(pct, country, fill = part)) + geom_vline(xintercept = 0, colour = "grey40", linewidth = 0.3) +
  geom_col(position = position_dodge2(width = 0.8, reverse = TRUE), width = 0.75) + facet_wrap(~crop, nrow = 1, scales = "free_x") +
  scale_fill_manual(values = c("Climate effect" = "#2166AC", "CO2 effect" = "#E08214", "Total change" = "grey35"), name = NULL) +
  labs(x = "Change in mean yield, 1990-2018 (%)", y = NULL) + theme_rw(7.5)
save_fig(p5, "R3_fig5_country_decomposition", 9.0, 4.6)

# ---- numbers ---------------------------------------------------------------------------------------------------------
S <- CY[country == "West Africa", .(crop, total = round(total, 1), climate = round(climate, 1), co2 = round(co2, 1))]
fwrite(S, file.path(TABS, "R3_west_africa_summary.csv")); print(S)
log_msg("done")
