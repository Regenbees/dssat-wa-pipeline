# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/68_make_comparison_report_assets.R
# =============================================================================
# FIGURES, TABLES AND NUMBER MACROS FOR THE OBSERVED-vs-SIMULATED REPORT (2026-10-06).
# Reads the CSVs of 67_obs_vs_sim_comparison.R and writes under --report-dir:
#   figures/*.png, tables/*.tex (plain gridded tabulars), numbers.tex (\newcommand macros)
#
#   Rscript scripts/68_make_comparison_report_assets.R <PKG_ROOT> [--cmp-dir=...] [--qa-dir=...] [--report-dir=...]

suppressMessages({library(sf); library(ggplot2); library(patchwork)})
args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
PKG_ROOT <- normalizePath(pos[1])
CMP <- getarg("cmp-dir", "~/PIK_Crop_Modeling/Outputs/climate/obs_vs_sim")
QA <- getarg("qa-dir", "~/PIK_Crop_Modeling/Outputs/climate/quality_assessment")
REP <- getarg("report-dir", "~/PIK_Crop_Modeling/report_obs_vs_sim")
FIG <- file.path(REP, "figures"); TAB <- file.path(REP, "tables")
dir.create(FIG, recursive = TRUE, showWarnings = FALSE); dir.create(TAB, recursive = TRUE, showWarnings = FALSE)
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
CN <- c(Maize = "Maize", Rice = "Rice", Cassava = "Cassava", PearlMillet = "Pearl millet", Sorghum = "Sorghum")
PN <- c(rain_total = "Seasonal rainfall", max_dry_spell = "Longest dry spell", tmean = "Mean temperature", hot_days = "Days above 35 $^\\circ$C",
        rain_first30 = "Rainfall, first 30 days", srad_mean = "Mean solar radiation")
PNplain <- c(rain_total = "Seasonal rainfall", max_dry_spell = "Longest dry spell", tmean = "Mean temperature", hot_days = "Days above 35 C",
             rain_first30 = "Rainfall, first 30 days", srad_mean = "Mean solar radiation")
rd <- function(f) utils::read.csv(file.path(CMP, f), stringsAsFactors = FALSE)
sc <- rd("spec_compare.csv"); cf <- rd("coef_compare.csv"); rg <- rd("yield_ranges.csv"); ag <- rd("agreement.csv"); pv <- rd("province_compare.csv"); zn <- rd("zone_compare.csv")

f0 <- function(x) formatC(x, format = "f", digits = 0, big.mark = ","); f1 <- function(x) formatC(x, format = "f", digits = 1); f2 <- function(x) formatC(x, format = "f", digits = 2); f3 <- function(x) formatC(x, format = "f", digits = 3)
fp <- function(p) ifelse(is.na(p), "--", ifelse(p < 0.001, "$<$0.001", formatC(p, format = "f", digits = 3)))
pct <- function(x, d = 1) paste0(formatC(100 * x, format = "f", digits = d), "\\%")
cname <- function(cr) gsub("[^A-Za-z]", "", cr)
# plain gridded table: vertical rules between columns, a rule under every row
gtab <- function(df, align, header, file) {
  al <- paste0("|", paste(strsplit(align, "")[[1]], collapse = "|"), "|")
  body <- apply(df, 1, function(r) paste0(paste(r, collapse = " & "), " \\\\ \\hline"))
  writeLines(c(sprintf("\\begin{tabular}{%s}", al), "\\hline", paste0(paste0("\\textbf{", header, "}", collapse = " & "), " \\\\ \\hline"), body, "\\end{tabular}"), file.path(TAB, file))
}
mac <- character(0); addm <- function(name, value) mac <<- c(mac, sprintf("\\newcommand{\\%s}{%s}", name, value))

# ------------------------------------------------------------ macros
for (cr in CROPS) {
  s <- sc[sc$crop == cr, ]; a <- ag[ag$crop == cr, ]; k <- cname(cr)
  addm(paste0("Cells", k), f0(s$cells)); addm(paste0("Prov", k), s$provinces)
  addm(paste0("AobsPct", k), f1(100 * s$A_obs)); addm(paste0("AsimPct", k), f1(100 * s$A_sim))
  addm(paste0("AobsLoPct", k), f1(100 * s$A_obs_lo)); addm(paste0("AobsHiPct", k), f1(100 * s$A_obs_hi)); addm(paste0("AsimLoPct", k), f1(100 * s$A_sim_lo)); addm(paste0("AsimHiPct", k), f1(100 * s$A_sim_hi))
  addm(paste0("AshareObs", k), pct(s$A_obs / s$A_sim, 0))
  addm(paste0("BzeroObsPct", k), f1(100 * s$B0_obs)); addm(paste0("BzeroSimPct", k), f1(100 * s$B0_sim))
  addm(paste0("BoneObsPct", k), f2(100 * s$B1inc_obs)); addm(paste0("BoneSimPct", k), f2(100 * s$B1inc_sim))
  addm(paste0("MeanObs", k), f0(a$mean_obs)); addm(paste0("MeanSim", k), f0(a$mean_sim)); addm(paste0("RatioMean", k), f2(a$mean_ratio_sim_obs))
  addm(paste0("RatioMeanPct", k), paste0(formatC(100 * (a$mean_ratio_sim_obs - 1), format = "f", digits = 0, flag = "+"), "\\%"))
  addm(paste0("RprovMeans", k), f2(a$r_province_means)); addm(paste0("SlopeProv", k), f2(a$slope_province_means)); addm(paste0("WithinQuarter", k), pct(a$share_prov_within_25pct, 0))
  addm(paste0("RanomPooled", k), f2(a$r_anomaly_pooled)); addm(paste0("RanomMed", k), f2(a$r_anomaly_prov_median)); addm(paste0("RanomPos", k), pct(a$share_prov_r_positive, 0)); addm(paste0("RanomAbove", k), pct(a$share_prov_r_above_03, 0))
  addm(paste0("SDratio", k), f2(a$sd_ratio_median)); addm(paste0("CVobs", k), f2(a$cv_obs_median)); addm(paste0("CVsim", k), f2(a$cv_sim_median))
  addm(paste0("LagObs", k), f2(a$lag1_obs_median)); addm(paste0("LagSim", k), f2(a$lag1_sim_median))
  addm(paste0("FitTested", k), a$prov_fit_tested); addm(paste0("ObsQ", k), a$obs_fit_q10); addm(paste0("SimQ", k), a$sim_fit_q10); addm(paste0("ObsP", k), a$obs_fit_p05); addm(paste0("SimP", k), a$sim_fit_p05)
  addm(paste0("SimZerosA", k), f1(100 * s$A_sim_zeros_kept))
  cc <- cf[cf$crop == cr, ]; o <- cc[cc$series == "obs", ]; m <- cc[cc$series == "sim", ]
  addm(paste0("SignAgree", k), sprintf("%d of %d", sum(sign(o$std_beta) == sign(m$std_beta)), nrow(o)))
  addm(paste0("SigObs", k), sum(o$p_cluster < 0.05)); addm(paste0("SigSim", k), sum(m$p_cluster < 0.05)); addm(paste0("NPred", k), nrow(o))
}
addm("AobsMinPct", f1(100 * min(sc$A_obs))); addm("AobsMaxPct", f1(100 * max(sc$A_obs))); addm("AsimMinPct", f1(100 * min(sc$A_sim))); addm("AsimMaxPct", f1(100 * max(sc$A_sim)))
addm("AshareMin", pct(min(sc$A_obs / sc$A_sim), 0)); addm("AshareMax", pct(max(sc$A_obs / sc$A_sim), 0))
addm("BzeroObsMinPct", f1(100 * min(sc$B0_obs))); addm("BzeroObsMaxPct", f1(100 * max(sc$B0_obs))); addm("BzeroSimMinPct", f1(100 * min(sc$B0_sim))); addm("BzeroSimMaxPct", f1(100 * max(sc$B0_sim)))
addm("BoneObsMaxPct", f2(100 * max(sc$B1inc_obs))); addm("BoneSimMinPct", f2(100 * min(sc$B1inc_sim))); addm("BoneSimMaxPct", f2(100 * max(sc$B1inc_sim)))
addm("SimZerosMinPct", f1(100 * min(sc$A_sim_zeros_kept))); addm("SimZerosMaxPct", f1(100 * max(sc$A_sim_zeros_kept)))
addm("RprovMeansMin", f2(min(ag$r_province_means))); addm("RprovMeansMax", f2(max(ag$r_province_means)))
addm("RanomPooledMin", f2(min(ag$r_anomaly_pooled))); addm("RanomPooledMax", f2(max(ag$r_anomaly_pooled)))
addm("SDratioMin", f2(min(ag$sd_ratio_median))); addm("SDratioMax", f2(max(ag$sd_ratio_median)))
addm("CVsimMin", f2(min(ag$cv_sim_median))); addm("CVsimMax", f2(max(ag$cv_sim_median))); addm("CVobsMin", f2(min(ag$cv_obs_median))); addm("CVobsMax", f2(max(ag$cv_obs_median)))
addm("TotalObsQ", sum(ag$obs_fit_q10)); addm("TotalSimQ", sum(ag$sim_fit_q10)); addm("TotalFitTested", sum(ag$prov_fit_tested))
addm("TotalCells", f0(sum(sc$cells)))
sg <- 0; sn <- 0; for (cr in CROPS) { cc <- cf[cf$crop == cr, ]; o <- cc[cc$series == "obs", ]; m <- cc[cc$series == "sim", ]; sg <- sg + sum(sign(o$std_beta) == sign(m$std_beta)); sn <- sn + nrow(o) }
addm("SignAgreeTotal", sg); addm("SignTotal", sn)
zs <- function(z) paste0(f1(100 * zn$A_sim[zn$zone == z & zn$crop == "Maize"]))
dz <- zn[zn$zone == "dry", ]; addm("DryAsimMinPct", f1(100 * min(dz$A_sim))); addm("DryAsimMaxPct", f1(100 * max(dz$A_sim))); addm("DryAobsMaxPct", f1(100 * max(dz$A_obs)))
wz <- zn[zn$zone != "dry", ]; addm("OtherAsimMaxPct", f1(100 * max(wz$A_sim))); addm("AllAobsMaxPct", f1(100 * max(zn$A_obs)))
addm("DryAsimMaizePct", f1(100 * zn$A_sim[zn$crop == "Maize" & zn$zone == "dry"])); addm("DryAsimSorghumPct", f1(100 * zn$A_sim[zn$crop == "Sorghum" & zn$zone == "dry"])); addm("DryAsimPearlMilletPct", f1(100 * zn$A_sim[zn$crop == "PearlMillet" & zn$zone == "dry"]))
writeLines(c("% generated by 68_make_comparison_report_assets.R - do not edit", mac), file.path(REP, "numbers.tex"))

# ------------------------------------------------------------ tables
r0 <- rg[rg$level == "province-year cells", ]
tr <- do.call(rbind, lapply(CROPS, function(cr) { o <- r0[r0$crop == cr & r0$series == "observed", ]; s <- r0[r0$crop == cr & r0$series == "simulated", ]
  data.frame(CN[[cr]], c("Observed", "Simulated"), f0(c(o$mean, s$mean)), f0(c(o$median, s$median)), f0(c(o$p05, s$p05)), f0(c(o$p95, s$p95)), f0(c(o$min, s$min)), f0(c(o$max, s$max))) }))
gtab(tr, "llrrrrrr", c("Crop", "Series", "Mean", "Median", "5th pct", "95th pct", "Min", "Max"), "t_ranges.tex")
g0 <- rg[rg$level == "matched grid-years", ]
tg <- do.call(rbind, lapply(CROPS, function(cr) { o <- g0[g0$crop == cr & g0$series == "observed", ]; s <- g0[g0$crop == cr & g0$series == "simulated", ]
  data.frame(CN[[cr]], c("Observed", "Simulated"), f0(c(o$n, s$n)), f0(c(o$mean, s$mean)), f0(c(o$median, s$median)), f0(c(o$p05, s$p05)), f0(c(o$p95, s$p95)), f0(c(o$max, s$max))) }))
gtab(tg, "llrrrrrr", c("Crop", "Series", "Grid-years", "Mean", "Median", "5th pct", "95th pct", "Max"), "t_ranges_grid.tex")
gtab(data.frame(CN[ag$crop], ag$provinces, f0(ag$mean_obs), f0(ag$mean_sim), f2(ag$mean_ratio_sim_obs), f2(ag$r_province_means), f2(ag$slope_province_means), f0(ag$rmse_province_means), pct(ag$share_prov_within_25pct, 0)),
     "lrrrrrrrr", c("Crop", "Provinces", "Observed mean", "Simulated mean", "Sim/obs", "r of province means", "Slope", "RMSE (kg/ha)", "Provinces within 25\\%"), "t_agree.tex")
gtab(data.frame(CN[ag$crop], f2(ag$cv_obs_median), f2(ag$cv_sim_median), f2(ag$sd_ratio_median), f2(ag$lag1_obs_median), f2(ag$lag1_sim_median), f2(ag$r_anomaly_pooled), f2(ag$r_anomaly_prov_median), pct(ag$share_prov_r_positive, 0), pct(ag$share_prov_r_above_03, 0)),
     "lrrrrrrrrr", c("Crop", "CV obs", "CV sim", "SD ratio", "Lag-1 obs", "Lag-1 sim", "r pooled", "r median", "Provinces r>0", "Provinces r>0.3"), "t_interannual.tex")
ci <- function(v, lo, hi) sprintf("%s [%s, %s]", f1(100 * v), f1(100 * lo), f1(100 * hi))
gtab(data.frame(CN[sc$crop], f0(sc$cells), sc$provinces, ci(sc$A_obs, sc$A_obs_lo, sc$A_obs_hi), ci(sc$A_sim, sc$A_sim_lo, sc$A_sim_hi), ci(sc$A_diff, sc$A_diff_lo, sc$A_diff_hi), f1(100 * sc$B0_obs), f1(100 * sc$B0_sim), f2(100 * sc$B1inc_obs), f2(100 * sc$B1inc_sim)),
     "lrrcccrrrr", c("Crop", "Cells", "Prov.", "A observed (\\%)", "A simulated (\\%)", "A difference sim-obs (\\%)", "B0 obs (\\%)", "B0 sim (\\%)", "B1 obs (\\%)", "B1 sim (\\%)"), "t_spec.tex")
co <- cf[cf$series == "obs", ]; cm <- cf[cf$series == "sim", ]; star <- function(p) ifelse(p < 0.001, "***", ifelse(p < 0.01, "**", ifelse(p < 0.05, "*", "")))
gtab(data.frame(CN[co$crop], PN[co$predictor], paste0(formatC(co$effect_pct_per_unit, format = "f", digits = 2, flag = "+"), star(co$p_cluster)), paste0(formatC(cm$effect_pct_per_unit, format = "f", digits = 2, flag = "+"), star(cm$p_cluster)),
                ifelse(sign(co$std_beta) == sign(cm$std_beta), "same", "opposite"), fp(cm$p_difference),
                gsub(" C$", " $^\\\\circ$C", gsub("MJ m-2 d-1", "MJ m$^{-2}$ d$^{-1}$", co$unit))),
     "llrrlrl", c("Crop", "Predictor", "Observed (\\% per unit)", "Simulated (\\% per unit)", "Sign", "p of difference", "Unit"), "t_coef.tex")
zt <- zn; zt$zone <- c(dry = "Dry", mid = "Mid", wet = "Wet")[zt$zone]
gtab(data.frame(CN[zt$crop], zt$zone, zt$provinces, f1(100 * zt$A_obs), f1(100 * zt$A_sim), f1(100 * zt$B0_obs), f1(100 * zt$B0_sim)), "llrrrrr", c("Crop", "Rainfall zone", "Provinces", "A observed (\\%)", "A simulated (\\%)", "B0 observed (\\%)", "B0 simulated (\\%)"), "t_zone.tex")
gtab(data.frame(CN[ag$crop], ag$prov_fit_tested, ag$obs_fit_p05, ag$sim_fit_p05, ag$obs_fit_q10, ag$sim_fit_q10), "lrrrrr", c("Crop", "Provinces tested", "Observed p<0.05", "Simulated p<0.05", "Observed q<0.10", "Simulated q<0.10"), "t_provfit.tex")

# ------------------------------------------------------------ figures
cells <- do.call(rbind, lapply(CROPS, function(cr) { x <- utils::read.csv(file.path(CMP, sprintf("%s_cells.csv", cr))); x$crop <- cr; x[, c("crop", "province", "country", "Year", "yr", "sr")] }))
th <- theme_bw(base_family = "sans", base_size = 10) + theme(panel.grid.minor = element_blank(), legend.position = "bottom", strip.background = element_rect(fill = "grey92"))
cols <- c(Observed = "#1b6ca8", Simulated = "#d95f02")
cl <- rbind(data.frame(crop = cells$crop, series = "Observed", y = cells$yr), data.frame(crop = cells$crop, series = "Simulated", y = cells$sr))
cl$crop <- factor(CN[cl$crop], levels = CN)
p1 <- ggplot(cl, aes(series, y, fill = series)) + geom_boxplot(outlier.size = 0.3, linewidth = 0.3, width = 0.6) + facet_wrap(~crop, scales = "free_y", ncol = 5) +
  scale_fill_manual(values = cols, name = NULL) + labs(x = NULL, y = "Yield, province-year mean (kg/ha)") + th + theme(axis.text.x = element_blank(), axis.ticks.x = element_blank())
ggsave(file.path(FIG, "fig_ranges.png"), p1, width = 10, height = 3.6, dpi = 300, bg = "white")

pm <- stats::aggregate(cbind(yr, sr) ~ crop + province, data = cells, FUN = mean); pm$crop <- factor(CN[pm$crop], levels = CN)
lab <- data.frame(crop = factor(CN[ag$crop], levels = CN), txt = sprintf("r = %.2f", ag$r_province_means))
lim <- stats::aggregate(cbind(yr, sr) ~ crop, data = pm, FUN = max); lim$m <- pmax(lim$yr, lim$sr); lab <- merge(lab, lim[, c("crop", "m")], by = "crop")
p2 <- ggplot(pm, aes(yr, sr)) + geom_abline(slope = 1, intercept = 0, colour = "grey50") + geom_point(size = 0.9, alpha = 0.6, colour = "#1b6ca8") + facet_wrap(~crop, scales = "free", ncol = 5) +
  geom_text(data = lab, aes(x = -Inf, y = Inf, label = txt), hjust = -0.1, vjust = 1.5, size = 3, inherit.aes = FALSE, family = "sans") + labs(x = "Observed mean yield (kg/ha)", y = "Simulated mean yield (kg/ha)") + th
ggsave(file.path(FIG, "fig_scatter_means.png"), p2, width = 10, height = 3.6, dpi = 300, bg = "white")

sd2 <- rbind(data.frame(crop = sc$crop, spec = "A: interannual anomalies", series = "Observed", v = sc$A_obs, lo = sc$A_obs_lo, hi = sc$A_obs_hi), data.frame(crop = sc$crop, spec = "A: interannual anomalies", series = "Simulated", v = sc$A_sim, lo = sc$A_sim_lo, hi = sc$A_sim_hi),
             data.frame(crop = sc$crop, spec = "B0: actual values (spatial gradient)", series = "Observed", v = sc$B0_obs, lo = NA, hi = NA), data.frame(crop = sc$crop, spec = "B0: actual values (spatial gradient)", series = "Simulated", v = sc$B0_sim, lo = NA, hi = NA))
sd2$crop <- factor(CN[sd2$crop], levels = rev(CN))
p3 <- ggplot(sd2, aes(v, crop, colour = series)) + geom_pointrange(aes(xmin = lo, xmax = hi), position = position_dodge(width = 0.5), size = 0.4) + facet_wrap(~spec, scales = "free_x") +
  scale_colour_manual(values = cols, name = NULL) + scale_x_continuous(labels = scales::percent_format(accuracy = 1), limits = c(0, NA)) + labs(x = "Share of yield variance explained by climate", y = NULL) + th
ggsave(file.path(FIG, "fig_r2.png"), p3, width = 10, height = 3.8, dpi = 300, bg = "white")

zl <- rbind(data.frame(zn[, c("crop", "zone")], series = "Observed", v = zn$A_obs), data.frame(zn[, c("crop", "zone")], series = "Simulated", v = zn$A_sim))
zl$crop <- factor(CN[zl$crop], levels = CN); zl$zone <- factor(c(dry = "Dry", mid = "Mid", wet = "Wet")[zl$zone], levels = c("Dry", "Mid", "Wet"))
p4 <- ggplot(zl, aes(zone, v, fill = series)) + geom_col(position = position_dodge(width = 0.8), width = 0.7) + facet_wrap(~crop, ncol = 5) + scale_fill_manual(values = cols, name = NULL) +
  scale_y_continuous(labels = scales::percent_format(accuracy = 1)) + labs(x = "Rainfall zone (terciles of provincial mean seasonal rainfall)", y = "Variance of anomalies explained (Spec. A)") + th
ggsave(file.path(FIG, "fig_zone.png"), p4, width = 10, height = 3.6, dpi = 300, bg = "white")

cf2 <- cf; cf2$crop <- factor(CN[cf2$crop], levels = CN); cf2$series <- ifelse(cf2$series == "obs", "Observed", "Simulated")
cf2$pred <- factor(PNplain[cf2$predictor], levels = rev(unique(PNplain[cf2$predictor])))
p5 <- ggplot(cf2, aes(std_beta, pred, colour = series)) + geom_vline(xintercept = 0, colour = "grey60") + geom_pointrange(aes(xmin = ci_lo, xmax = ci_hi), position = position_dodge(width = 0.55), size = 0.35) +
  facet_wrap(~crop, scales = "free_y", ncol = 3) + scale_colour_manual(values = cols, name = NULL) + labs(x = "Standardised coefficient (relative yield change per 1 SD climate anomaly), 95% CI", y = NULL) + th
ggsave(file.path(FIG, "fig_coefficients.png"), p5, width = 10, height = 5, dpi = 300, bg = "white")

# maps
cache <- file.path(QA, "province_polygons.rds"); prov <- readRDS(cache)
lk <- utils::read.csv(file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE); u <- unique(lk[, c("country_shp", "region")]); dupn <- u$region[duplicated(u$region)]
prov$province <- ifelse(prov$name1 %in% dupn, paste0(prov$name1, " (", prov$country, ")"), prov$name1)
adm2 <- sf::st_make_valid(sf::st_read(file.path(PKG_ROOT, "shp", "westafrica.shp"), quiet = TRUE))
ctry <- local({ k <- split(seq_len(nrow(adm2)), adm2$COUNTRY); g <- lapply(k, function(i) sf::st_union(sf::st_geometry(adm2)[i])); sf::st_sf(country = names(g), geometry = do.call(c, g), crs = sf::st_crs(adm2)) })
bt <- theme_void(base_family = "sans") + theme(plot.title = element_text(size = 10, face = "bold", hjust = 0), legend.position = "right", legend.title = element_text(size = 8), legend.text = element_text(size = 7), plot.margin = margin(2, 2, 2, 2))
pv$ratio_c <- pv$ratio_sim_obs
mp <- function(cr, col, scale) { d <- pv[pv$crop == cr, ]; g <- merge(prov, d, by = "province", all.x = TRUE)
  ggplot() + geom_sf(data = g, aes(fill = .data[[col]]), colour = "grey70", linewidth = 0.08) + geom_sf(data = ctry, fill = NA, colour = "grey15", linewidth = 0.25) + scale + labs(title = CN[[cr]]) + bt }
gm <- function(plots, file) ggsave(file.path(FIG, file), patchwork::wrap_plots(c(plots, list(patchwork::guide_area())), ncol = 3) + patchwork::plot_layout(guides = "collect") & theme(legend.position = "right"), width = 10, height = 6.2, dpi = 300, bg = "white")
rscale <- scale_fill_gradient2(name = "Simulated divided\nby observed\nmean yield", low = "#2166ac", mid = "white", high = "#b2182b", midpoint = 0, trans = scales::log2_trans(), limits = c(0.5, 2), oob = scales::squish, breaks = c(0.5, 0.71, 1, 1.41, 2), labels = c("0.5", "0.7", "1", "1.4", "2"), na.value = "grey90",
                               guide = guide_colourbar(barheight = unit(1.6, "in"), barwidth = unit(0.18, "in")))
gm(lapply(CROPS, function(cr) mp(cr, "ratio_c", rscale)), "fig_ratio_map.png")
cscale <- scale_fill_distiller(name = "Correlation of simulated\nand observed yield\nanomalies", palette = "RdYlBu", direction = 1, limits = c(-0.6, 0.6), oob = scales::squish, na.value = "grey90", guide = guide_colourbar(barheight = unit(1.6, "in"), barwidth = unit(0.18, "in")))
gm(lapply(CROPS, function(cr) mp(cr, "r_anom", cscale)), "fig_corr_map.png")
cat("assets written to", REP, "\n")
