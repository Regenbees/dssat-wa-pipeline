# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/72_make_report_assets_v2.R
# =============================================================================
# FIGURES, TABLES, TIME SERIES AND NUMBER MACROS for the revised observed-vs-simulated report
# (2026-10-06). Reads the output of 71_obs_vs_sim_models_v2.R. Writes under --report-dir:
#   figures/*.png, tables/*.tex (plain gridded tabulars), numbers.tex (\newcommand macros)
#
#   Rscript scripts/72_make_report_assets_v2.R <PKG_ROOT> [--cmp-dir=...] [--qa-dir=...] [--report-dir=...]

suppressMessages({library(sf); library(ggplot2); library(patchwork)})
args <- commandArgs(trailingOnly = TRUE); pos <- args[!startsWith(args, "--")]
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
PKG_ROOT <- normalizePath(pos[1])
CMP <- getarg("cmp-dir", "~/PIK_Crop_Modeling/Outputs/climate/obs_vs_sim_v2")
QA <- getarg("qa-dir", "~/PIK_Crop_Modeling/Outputs/climate/quality_assessment")
REP <- getarg("report-dir", "~/PIK_Crop_Modeling/report_obs_vs_sim_v2")
FIG <- file.path(REP, "figures"); TAB <- file.path(REP, "tables"); TS <- file.path(CMP, "timeseries")
for (d in c(FIG, TAB, TS)) dir.create(d, recursive = TRUE, showWarnings = FALSE)
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
CN <- c(Maize = "Maize", Rice = "Rice", Cassava = "Cassava", PearlMillet = "Pearl millet", Sorghum = "Sorghum")
VN <- c(rain_total_a = "Seasonal rainfall", tmean_a = "Mean temperature", hot_days = "Days above 35 C", max_dry_spell = "Longest dry spell", co2_a = "CO2", rain_first30_a = "Rainfall, first 30 days", srad_mean_a = "Solar radiation",
        rain_veg_a = "Rainfall, vegetative stage", rain_rep_a = "Rainfall, reproductive stage", tmean_veg_a = "Temperature, vegetative stage", tmean_rep_a = "Temperature, reproductive stage", hot_rep = "Days above 35 C, reproductive stage", dry_rep = "Longest dry spell, reproductive stage")
VAXIS <- c(rain_total_a = "Seasonal rainfall deviation from long-term mean (mm)", tmean_a = "Mean temperature deviation from previous decade (\u00b0C)", hot_days = "Days above 35 \u00b0C", max_dry_spell = "Longest dry spell (days)",
           rain_first30_a = "First-30-day rainfall deviation (mm)", srad_mean_a = "Solar radiation deviation (MJ m-2 d-1)", rain_veg_a = "Vegetative-stage rainfall deviation (mm)", rain_rep_a = "Reproductive-stage rainfall deviation (mm)",
           tmean_veg_a = "Vegetative-stage temperature deviation (\u00b0C)", tmean_rep_a = "Reproductive-stage temperature deviation (\u00b0C)", hot_rep = "Days above 35 \u00b0C, reproductive stage", dry_rep = "Longest dry spell, reproductive stage (days)")
rd <- function(f) utils::read.csv(file.path(CMP, f), stringsAsFactors = FALSE)
md <- rd("models.csv"); cf <- rd("coefficients.csv"); ef <- rd("effects.csv"); rg <- rd("yield_ranges.csv"); ag <- rd("agreement.csv"); pv <- rd("province_table.csv"); zn <- rd("zones.csv")

f0 <- function(x) formatC(x, format = "f", digits = 0); f1 <- function(x) formatC(x, format = "f", digits = 1); f2 <- function(x) formatC(x, format = "f", digits = 2); f3 <- function(x) formatC(x, format = "f", digits = 3)
fp <- function(p) ifelse(is.na(p), "--", ifelse(p < 0.001, "$<$0.001", formatC(p, format = "f", digits = 3)))
pct <- function(x, d = 1) paste0(formatC(100 * x, format = "f", digits = d), "\\%")
star <- function(p) ifelse(is.na(p), "", ifelse(p < 0.001, "***", ifelse(p < 0.01, "**", ifelse(p < 0.05, "*", ""))))
cname <- function(cr) gsub("[^A-Za-z]", "", cr)
tex_esc <- function(x) gsub("_", "\\\\_", gsub("&", "\\\\&", x))
gtab <- function(df, align, header, file) {
  al <- paste0("|", paste(strsplit(align, "")[[1]], collapse = "|"), "|")
  body <- apply(df, 1, function(r) paste0(paste(r, collapse = " & "), " \\\\ \\hline"))
  writeLines(c(sprintf("\\begin{tabular}{%s}", al), "\\hline", paste0(paste0("\\textbf{", header, "}", collapse = " & "), " \\\\ \\hline"), body, "\\end{tabular}"), file.path(TAB, file))
}
mac <- character(0); addm <- function(name, value) mac <<- c(mac, sprintf("\\newcommand{\\%s}{%s}", name, value))

# ------------------------------------------------------------ macros
M <- function(cr, form, st) md[md$crop == cr & md$form == form & md$set == st, ]
for (cr in CROPS) { k <- cname(cr); a <- ag[ag$crop == cr, ]; cl <- utils::read.csv(file.path(CMP, sprintf("%s_cells.csv", cr)))
  addm(paste0("Cells", k), f0(a$cells)); addm(paste0("Prov", k), a$provinces); addm(paste0("YrFirst", k), min(cl$Year)); addm(paste0("YrLast", k), max(cl$Year)); addm(paste0("MedYears", k), f0(a$median_years_per_province))
  for (form in c("anomaly", "actual")) for (st in c("season", "stage")) { m <- M(cr, form, st); t <- paste0(substr(form, 1, 3), substr(st, 1, 3), k)
    addm(paste0("Ro", t), f1(100 * m$R2_obs)); addm(paste0("Rs", t), f1(100 * m$R2_sim)); addm(paste0("Rd", t), f1(100 * m$R2_diff)); addm(paste0("RdLo", t), f1(100 * m$R2_diff_lo)); addm(paste0("RdHi", t), f1(100 * m$R2_diff_hi)) }
  addm(paste0("Ratio", k), f2(a$ratio)); addm(paste0("RatioPct", k), paste0(formatC(100 * (a$ratio - 1), format = "f", digits = 0, flag = "+"), "\\%")); addm(paste0("D", k), f2(a$d_cells)); addm(paste0("Rc", k), f2(a$r_cells)); addm(paste0("Nrmse", k), f2(a$nRMSE_cells))
  addm(paste0("RProv", k), f2(a$r_prov_means)); addm(paste0("DProv", k), f2(a$d_prov_means)); addm(paste0("NrmseProv", k), f2(a$nRMSE_prov_means)); addm(paste0("Slope", k), f2(a$slope_prov_means)); addm(paste0("Within", k), pct(a$share_within_25, 0))
  addm(paste0("DMed", k), f2(a$d_prov_median)); addm(paste0("RMed", k), f2(a$r_prov_median)); addm(paste0("NrmseMed", k), f2(a$nRMSE_prov_median))
  addm(paste0("RanomP", k), f2(a$r_anom_pooled)); addm(paste0("RanomM", k), f2(a$r_anom_prov_median)); addm(paste0("RanomPos", k), pct(a$share_r_pos, 0))
  addm(paste0("CVobs", k), f2(a$cv_obs_median)); addm(paste0("CVsim", k), f2(a$cv_sim_median)); addm(paste0("SDr", k), f2(a$sd_ratio_median)); addm(paste0("LagO", k), f2(a$lag1_obs_median)); addm(paste0("LagS", k), f2(a$lag1_sim_median))
  addm(paste0("QObs", k), a$obs_q10); addm(paste0("QSim", k), a$sim_q10); addm(paste0("Tested", k), a$fit_tested); addm(paste0("PObs", k), a$obs_p05); addm(paste0("PSim", k), a$sim_p05)
  addm(paste0("AdjO", k), f2(a$median_adjR2_obs)); addm(paste0("AdjS", k), f2(a$median_adjR2_sim))
  sdv <- cf[cf$crop == cr & cf$form == "anomaly" & cf$set == "season" & cf$series == "obs", ]
  for (i in seq_len(nrow(sdv))) addm(paste0("Sd", gsub("co2", "cotwo", gsub("30", "thirty", gsub("_", "", sub("_a$", "", sdv$predictor[i])))), k), f2(sdv$sd_x[i]))
  e <- ef[ef$crop == cr, ]; for (i in seq_len(nrow(e))) { v <- sub("_a$", "", e$predictor[i]); vv <- gsub("co2", "cotwo", gsub("30", "thirty", gsub("_", "", v))); addm(paste0("EO", vv, k), f1(e$obs_pct[i])); addm(paste0("ES", vv, k), f1(e$sim_pct[i])); addm(paste0("POb", vv, k), fp(e$p_obs[i])); addm(paste0("PSi", vv, k), fp(e$p_sim[i])) }
  zz <- zn[zn$crop == cr & zn$zone == "dry", ]; addm(paste0("ZDryS", k), f1(100 * zz$anomaly_sim)); addm(paste0("ZDryO", k), f1(100 * zz$anomaly_obs))
}
rr <- function(v, f) f(range(v)); anos <- md[md$form == "anomaly" & md$set == "season", ]; actv <- md[md$form == "actual" & md$set == "season", ]; anot <- md[md$form == "anomaly" & md$set == "stage", ]; actt <- md[md$form == "actual" & md$set == "stage", ]
addm("AnoSeaObsMin", f1(100 * min(anos$R2_obs))); addm("AnoSeaObsMax", f1(100 * max(anos$R2_obs))); addm("AnoSeaSimMin", f1(100 * min(anos$R2_sim))); addm("AnoSeaSimMax", f1(100 * max(anos$R2_sim)))
addm("AnoStaObsMin", f1(100 * min(anot$R2_obs))); addm("AnoStaObsMax", f1(100 * max(anot$R2_obs))); addm("AnoStaSimMin", f1(100 * min(anot$R2_sim))); addm("AnoStaSimMax", f1(100 * max(anot$R2_sim)))
addm("ActSeaObsMin", f1(100 * min(actv$R2_obs))); addm("ActSeaObsMax", f1(100 * max(actv$R2_obs))); addm("ActSeaSimMin", f1(100 * min(actv$R2_sim))); addm("ActSeaSimMax", f1(100 * max(actv$R2_sim)))
addm("ActStaObsMin", f1(100 * min(actt$R2_obs))); addm("ActStaObsMax", f1(100 * max(actt$R2_obs))); addm("ActStaSimMin", f1(100 * min(actt$R2_sim))); addm("ActStaSimMax", f1(100 * max(actt$R2_sim)))
addm("TotalCells", f0(sum(ag$cells))); addm("ProvMin", min(ag$provinces)); addm("ProvMax", max(ag$provinces))
addm("DProvMin", f2(min(ag$d_prov_means))); addm("DProvMax", f2(max(ag$d_prov_means))); addm("RProvMin", f2(min(ag$r_prov_means))); addm("RProvMax", f2(max(ag$r_prov_means))); addm("NrmseProvMin", f2(min(ag$nRMSE_prov_means))); addm("NrmseProvMax", f2(max(ag$nRMSE_prov_means)))
addm("DMedMin", f2(min(ag$d_prov_median))); addm("DMedMax", f2(max(ag$d_prov_median))); addm("RanomPMin", f2(min(ag$r_anom_pooled))); addm("RanomPMax", f2(max(ag$r_anom_pooled)))
addm("CVsimMin", f2(min(ag$cv_sim_median))); addm("CVsimMax", f2(max(ag$cv_sim_median))); addm("CVobsMin", f2(min(ag$cv_obs_median))); addm("CVobsMax", f2(max(ag$cv_obs_median)))
addm("TotalQObs", sum(ag$obs_q10)); addm("TotalQSim", sum(ag$sim_q10)); addm("TotalTested", sum(ag$fit_tested)); addm("NProvRows", nrow(pv))
addm("AdjOMin", f2(min(ag$median_adjR2_obs))); addm("AdjOMax", f2(max(ag$median_adjR2_obs))); addm("AdjSMin", f2(min(ag$median_adjR2_sim))); addm("AdjSMax", f2(max(ag$median_adjR2_sim)))
addm("MeanRainMaize", f0(mean(utils::read.csv(file.path(CMP, "Maize_cells.csv"))$rain_total)))
# ------------------------------------------------------------ tables
r0 <- rg[rg$level == "province-year cells", ]
tr <- do.call(rbind, lapply(CROPS, function(cr) { o <- r0[r0$crop == cr & r0$series == "observed", ]; s <- r0[r0$crop == cr & r0$series == "simulated", ]; cl <- utils::read.csv(file.path(CMP, sprintf("%s_cells.csv", cr)))
  data.frame(CN[[cr]], paste0(min(cl$Year), " to ", max(cl$Year)), c("Observed", "Simulated"), f0(c(o$n, s$n)), f0(c(o$mean, s$mean)), f0(c(o$median, s$median)), f0(c(o$p05, s$p05)), f0(c(o$p95, s$p95)), f0(c(o$min, s$min)), f0(c(o$max, s$max))) }))
gtab(tr, "lllrrrrrrr", c("Crop", "Years", "Series", "Province-years", "Mean", "Median", "5th pct", "95th pct", "Min", "Max"), "t_ranges.tex")
r1 <- rg[rg$level == "province long-term means", ]
tl <- do.call(rbind, lapply(CROPS, function(cr) { o <- r1[r1$crop == cr & r1$series == "observed", ]; s <- r1[r1$crop == cr & r1$series == "simulated", ]
  data.frame(CN[[cr]], c("Observed", "Simulated"), f0(c(o$n, s$n)), f0(c(o$mean, s$mean)), f0(c(o$median, s$median)), f0(c(o$p05, s$p05)), f0(c(o$p95, s$p95)), f0(c(o$min, s$min)), f0(c(o$max, s$max))) }))
gtab(tl, "llrrrrrrr", c("Crop", "Series", "Provinces", "Mean", "Median", "5th pct", "95th pct", "Min", "Max"), "t_ranges_lt.tex")
gtab(data.frame(CN[ag$crop], ag$provinces, f0(ag$cells), f0(ag$median_years_per_province), f0(ag$mean_obs), f0(ag$mean_sim), f2(ag$ratio), f2(ag$d_cells), f2(ag$r_cells), f2(ag$nRMSE_cells), f2(ag$d_prov_means), f2(ag$r_prov_means), f2(ag$nRMSE_prov_means), f2(ag$slope_prov_means), pct(ag$share_within_25, 0)),
     "lrrrrrrrrrrrrrr", c("Crop", "Prov.", "Province-years", "Median years", "Obs. mean", "Sim. mean", "Sim/obs", "d", "r", "nRMSE", "d of means", "r of means", "nRMSE of means", "Slope", "Within 25\\%"), "t_agree.tex")
gtab(data.frame(CN[ag$crop], f2(ag$cv_obs_median), f2(ag$cv_sim_median), f2(ag$sd_ratio_median), f2(ag$lag1_obs_median), f2(ag$lag1_sim_median), f2(ag$r_anom_pooled), f2(ag$r_anom_prov_median), pct(ag$share_r_pos, 0)),
     "lrrrrrrrr", c("Crop", "CV obs", "CV sim", "SD ratio", "Lag-1 obs", "Lag-1 sim", "r pooled", "r median", "Provinces r>0"), "t_inter.tex")
ci <- function(v, lo, hi) sprintf("%s [%s, %s]", f1(100 * v), f1(100 * lo), f1(100 * hi))
mm <- md[md$set %in% c("season", "stage"), ]; mm$form <- factor(mm$form, levels = c("anomaly", "actual")); mm <- mm[order(match(mm$crop, CROPS), mm$form, mm$set), ]
gtab(data.frame(CN[mm$crop], ifelse(mm$form == "anomaly", "Anomaly", "Actual"), ifelse(mm$set == "season", "Season", "Crop stage"), mm$n_predictors, f0(mm$cells), mm$provinces, ci(mm$R2_obs, mm$R2_obs_lo, mm$R2_obs_hi), ci(mm$R2_sim, mm$R2_sim_lo, mm$R2_sim_hi), ci(mm$R2_diff, mm$R2_diff_lo, mm$R2_diff_hi)),
     "lllrrrccc", c("Crop", "Model", "Variables", "No.", "Cells", "Prov.", "Observed R2 (\\%)", "Simulated R2 (\\%)", "Difference (\\%)"), "t_models.tex")
ee <- ef[!grepl("^co2", ef$predictor), ]
chg <- function(s) { s <- gsub("%", "\\\\%", s); s <- gsub("1 C warmer", "1 $^\\circ$C warmer", s, fixed = TRUE); s <- gsub("35 C", "35 $^\\circ$C", s, fixed = TRUE); gsub("MJ/m2/day", "MJ m$^{-2}$ d$^{-1}$", s, fixed = TRUE) }
gtab(data.frame(CN[ee$crop], chg(ee$change), paste0(formatC(ee$obs_pct, format = "f", digits = 1, flag = "+"), star(ee$p_obs)), paste0(formatC(ee$sim_pct, format = "f", digits = 1, flag = "+"), star(ee$p_sim)), fp(ee$p_diff)),
     "llrrr", c("Crop", "Change in the climate variable", "Observed yield change (\\%)", "Simulated yield change (\\%)", "p of difference"), "t_effects.tex")
zt <- zn; zt$zone <- c(dry = "Dry", mid = "Mid", wet = "Wet")[zt$zone]
gtab(data.frame(CN[zt$crop], zt$zone, zt$provinces, f1(100 * zt$anomaly_obs), f1(100 * zt$anomaly_sim), f1(100 * zt$actual_obs), f1(100 * zt$actual_sim)), "llrrrrr", c("Crop", "Rainfall zone", "Provinces", "Anomaly obs. (\\%)", "Anomaly sim. (\\%)", "Actual obs. (\\%)", "Actual sim. (\\%)"), "t_zone.tex")
gtab(data.frame(CN[ag$crop], ag$fit_tested, ag$obs_p05, ag$sim_p05, ag$obs_q10, ag$sim_q10, f2(ag$median_adjR2_obs), f2(ag$median_adjR2_sim)), "lrrrrrrr", c("Crop", "Provinces tested", "Obs. p<0.05", "Sim. p<0.05", "Obs. q<0.10", "Sim. q<0.10", "Median adj. R2 obs.", "Median adj. R2 sim."), "t_provfit.tex")
# appendix: all provinces (longtable body)
pp <- pv[order(match(pv$crop, CROPS), pv$country, pv$province), ]
adjf <- function(a, p, q) ifelse(is.na(a), "--", paste0(f2(a), ifelse(!is.na(q) & q < 0.10, "*", ifelse(!is.na(p) & p < 0.05, "+", ""))))
body <- paste0(apply(data.frame(CN[pp$crop], tex_esc(pp$province), tex_esc(pp$country), pp$n_years, f0(pp$mean_obs), f0(pp$mean_sim), ifelse(is.na(pp$d), "--", f2(pp$d)), ifelse(is.na(pp$r), "--", f2(pp$r)), f2(pp$nRMSE), ifelse(is.na(pp$r_anom), "--", f2(pp$r_anom)), adjf(pp$adjR2_obs, pp$p_obs, pp$q_obs), adjf(pp$adjR2_sim, pp$p_sim, pp$q_sim)), 1, paste, collapse = " & "), " \\\\ \\hline")
writeLines(body, file.path(TAB, "t_provinces_body.tex"))
# coefficient table (anomaly, season) standardised
cs <- cf[cf$form == "anomaly" & cf$set == "season", ]; co <- cs[cs$series == "obs", ]; cm <- cs[cs$series == "sim", ]
gtab(data.frame(CN[co$crop], VN[co$predictor], paste0(f3(co$std_beta), star(co$p_std)), paste0(f3(cm$std_beta), star(cm$p_std)), ifelse(sign(co$std_beta) == sign(cm$std_beta), "same", "opposite"), fp(cm$p_diff)), "llrrlr", c("Crop", "Variable", "Observed (std.)", "Simulated (std.)", "Sign", "p of difference"), "t_coef_std.tex")
write.csv(pv, file.path(CMP, "province_table_export.csv"), row.names = FALSE)

# ------------------------------------------------------------ figures
th <- theme_bw(base_family = "sans", base_size = 10) + theme(panel.grid.minor = element_blank(), legend.position = "bottom", strip.background = element_rect(fill = "grey92"))
cols <- c(Observed = "#1b6ca8", Simulated = "#d95f02")
cells <- do.call(rbind, lapply(CROPS, function(cr) { x <- utils::read.csv(file.path(CMP, sprintf("%s_cells.csv", cr))); x$crop <- cr; x[, c("crop", "province", "Year", "yr", "sr")] }))
cl <- rbind(data.frame(crop = cells$crop, series = "Observed", y = cells$yr), data.frame(crop = cells$crop, series = "Simulated", y = cells$sr)); cl$crop <- factor(CN[cl$crop], levels = CN)
ggsave(file.path(FIG, "fig_ranges.png"), ggplot(cl, aes(series, y, fill = series)) + geom_boxplot(outlier.size = 0.3, linewidth = 0.3, width = 0.6) + facet_wrap(~crop, scales = "free_y", ncol = 5) +
  scale_fill_manual(values = cols, name = NULL) + labs(x = NULL, y = "Yield, province-year mean (kg/ha)") + th + theme(axis.text.x = element_blank(), axis.ticks.x = element_blank()), width = 10, height = 3.6, dpi = 300, bg = "white")
pm <- stats::aggregate(cbind(yr, sr) ~ crop + province, data = cells, FUN = mean); pm$crop <- factor(CN[pm$crop], levels = CN)
lab <- data.frame(crop = factor(CN[ag$crop], levels = CN), txt = sprintf("r = %.2f, d = %.2f", ag$r_prov_means, ag$d_prov_means))
ggsave(file.path(FIG, "fig_scatter_means.png"), ggplot(pm, aes(yr, sr)) + geom_abline(slope = 1, intercept = 0, colour = "grey50") + geom_point(size = 0.9, alpha = 0.6, colour = "#1b6ca8") + facet_wrap(~crop, scales = "free", ncol = 5) +
  geom_text(data = lab, aes(x = -Inf, y = Inf, label = txt), hjust = -0.05, vjust = 1.5, size = 2.8, inherit.aes = FALSE, family = "sans") + labs(x = "Observed mean yield (kg/ha)", y = "Simulated mean yield (kg/ha)") + th, width = 10, height = 3.6, dpi = 300, bg = "white")
# R2 comparison figure: four panels
sd2 <- rbind(data.frame(md[, c("crop", "form", "set")], series = "Observed", v = md$R2_obs, lo = md$R2_obs_lo, hi = md$R2_obs_hi), data.frame(md[, c("crop", "form", "set")], series = "Simulated", v = md$R2_sim, lo = md$R2_sim_lo, hi = md$R2_sim_hi))
sd2 <- sd2[sd2$set %in% c("season", "stage"), ]; sd2$crop <- factor(CN[sd2$crop], levels = rev(CN))
sd2$panel <- factor(paste0(ifelse(sd2$form == "anomaly", "Anomaly model, ", "Actual-value model, "), ifelse(sd2$set == "season", "season variables", "crop-stage variables")),
                    levels = c("Anomaly model, season variables", "Anomaly model, crop-stage variables", "Actual-value model, season variables", "Actual-value model, crop-stage variables"))
ggsave(file.path(FIG, "fig_r2.png"), ggplot(sd2, aes(v, crop, colour = series)) + geom_pointrange(aes(xmin = lo, xmax = hi), position = position_dodge(width = 0.5), size = 0.35) + facet_wrap(~panel, scales = "free_x", ncol = 2) +
  scale_colour_manual(values = cols, name = NULL) + scale_x_continuous(labels = scales::percent_format(accuracy = 1), limits = c(0, NA)) + labs(x = "Share of yield variance explained by climate (95% interval)", y = NULL) + th, width = 10, height = 5.6, dpi = 300, bg = "white")
zl <- rbind(data.frame(zn[, c("crop", "zone")], series = "Observed", v = zn$anomaly_obs), data.frame(zn[, c("crop", "zone")], series = "Simulated", v = zn$anomaly_sim))
zl$crop <- factor(CN[zl$crop], levels = CN); zl$zone <- factor(c(dry = "Dry", mid = "Mid", wet = "Wet")[zl$zone], levels = c("Dry", "Mid", "Wet"))
ggsave(file.path(FIG, "fig_zone.png"), ggplot(zl, aes(zone, v, fill = series)) + geom_col(position = position_dodge(width = 0.8), width = 0.7) + facet_wrap(~crop, ncol = 5) + scale_fill_manual(values = cols, name = NULL) +
  scale_y_continuous(labels = scales::percent_format(accuracy = 1)) + labs(x = "Rainfall zone (terciles of provincial mean seasonal rainfall)", y = "Anomaly-model variance explained") + th, width = 10, height = 3.6, dpi = 300, bg = "white")
c2 <- cs; c2$crop <- factor(CN[c2$crop], levels = CN); c2$series <- ifelse(c2$series == "obs", "Observed", "Simulated"); c2$pred <- factor(VN[c2$predictor], levels = rev(unique(VN[c2$predictor])))
ggsave(file.path(FIG, "fig_coefficients.png"), ggplot(c2, aes(std_beta, pred, colour = series)) + geom_vline(xintercept = 0, colour = "grey60") + geom_pointrange(aes(xmin = std_lo, xmax = std_hi), position = position_dodge(width = 0.55), size = 0.35) +
  facet_wrap(~crop, scales = "free_y", ncol = 3) + scale_colour_manual(values = cols, name = NULL) + labs(x = "Standardised coefficient (change in yield anomaly, in SD of yield, per SD of the climate variable), 95% CI", y = NULL) + th, width = 10, height = 5.2, dpi = 300, bg = "white")
# maps
prov <- readRDS(file.path(QA, "province_polygons.rds")); lk <- utils::read.csv(file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE); u <- unique(lk[, c("country_shp", "region")]); dupn <- u$region[duplicated(u$region)]
prov$province <- ifelse(prov$name1 %in% dupn, paste0(prov$name1, " (", prov$country, ")"), prov$name1)
adm2 <- sf::st_make_valid(sf::st_read(file.path(PKG_ROOT, "shp", "westafrica.shp"), quiet = TRUE))
ctry <- local({ k <- split(seq_len(nrow(adm2)), adm2$COUNTRY); g <- lapply(k, function(i) sf::st_union(sf::st_geometry(adm2)[i])); sf::st_sf(country = names(g), geometry = do.call(c, g), crs = sf::st_crs(adm2)) })
bt <- theme_void(base_family = "sans") + theme(plot.title = element_text(size = 10, face = "bold", hjust = 0), legend.position = "right", legend.title = element_text(size = 8), legend.text = element_text(size = 7), plot.margin = margin(2, 2, 2, 2))
mp <- function(cr, col, scale) { d <- pv[pv$crop == cr, ]; g <- merge(prov, d, by = "province", all.x = TRUE)
  ggplot() + geom_sf(data = g, aes(fill = .data[[col]]), colour = "grey70", linewidth = 0.08) + geom_sf(data = ctry, fill = NA, colour = "grey15", linewidth = 0.25) + scale + labs(title = CN[[cr]]) + bt }
gm <- function(plots, file) ggsave(file.path(FIG, file), patchwork::wrap_plots(c(plots, list(patchwork::guide_area())), ncol = 3) + patchwork::plot_layout(guides = "collect") & theme(legend.position = "right"), width = 10, height = 6.2, dpi = 300, bg = "white")
rscale <- scale_fill_gradient2(name = "Simulated divided\nby observed\nmean yield", low = "#2166ac", mid = "white", high = "#b2182b", midpoint = 0, trans = scales::log2_trans(), limits = c(0.5, 2), oob = scales::squish, breaks = c(0.5, 0.71, 1, 1.41, 2), labels = c("0.5", "0.7", "1", "1.4", "2"), na.value = "grey90", guide = guide_colourbar(barheight = unit(1.6, "in"), barwidth = unit(0.18, "in")))
gm(lapply(CROPS, function(cr) mp(cr, "ratio_sim_obs", rscale)), "fig_ratio_map.png")
cscale <- scale_fill_distiller(name = "Correlation of simulated\nand observed yield\nanomalies", palette = "RdYlBu", direction = 1, limits = c(-0.6, 0.6), oob = scales::squish, na.value = "grey90", guide = guide_colourbar(barheight = unit(1.6, "in"), barwidth = unit(0.18, "in")))
gm(lapply(CROPS, function(cr) mp(cr, "r_anom", cscale)), "fig_corr_map.png")
dscale <- scale_fill_distiller(name = "Index of agreement d\n(simulated vs observed\nyield over the years)", palette = "YlGnBu", direction = 1, limits = c(0, 1), na.value = "grey90", guide = guide_colourbar(barheight = unit(1.6, "in"), barwidth = unit(0.18, "in")))
gm(lapply(CROPS, function(cr) mp(cr, "d", dscale)), "fig_d_map.png")

# ------------------------------------------------------------ time series (anomaly definitions of the models)
cand <- list(Maize = c("rain_total_a", "tmean_a", "hot_days", "max_dry_spell", "rain_veg_a", "rain_rep_a", "tmean_veg_a", "tmean_rep_a", "hot_rep", "dry_rep"),
             Rice = c("rain_total_a", "tmean_a", "hot_days", "max_dry_spell", "srad_mean_a", "rain_veg_a", "rain_rep_a", "tmean_veg_a", "tmean_rep_a", "hot_rep", "dry_rep"),
             Cassava = c("rain_total_a", "tmean_a", "hot_days", "max_dry_spell", "srad_mean_a", "rain_veg_a", "rain_rep_a", "tmean_veg_a", "tmean_rep_a", "hot_rep", "dry_rep"),
             PearlMillet = c("rain_total_a", "tmean_a", "hot_days", "max_dry_spell", "rain_first30_a", "rain_veg_a", "rain_rep_a", "tmean_veg_a", "tmean_rep_a", "hot_rep", "dry_rep"),
             Sorghum = c("rain_total_a", "tmean_a", "hot_days", "max_dry_spell", "rain_first30_a", "rain_veg_a", "rain_rep_a", "tmean_veg_a", "tmean_rep_a", "hot_rep", "dry_rep"))
MIN_PROV <- 15L; tsel <- list(); tall <- list(); plots <- list()
for (cr in CROPS) {
  d <- utils::read.csv(file.path(CMP, sprintf("%s_cells.csv", cr))); vars <- cand[[cr]]
  yr <- stats::aggregate(d[, c("ya", "sa", vars)], by = list(Year = d$Year), FUN = mean); yr$n_prov <- as.vector(table(d$Year)[as.character(yr$Year)]); yr <- yr[yr$n_prov >= MIN_PROV, ]
  ct <- do.call(rbind, lapply(vars, function(v) data.frame(crop = cr, variable = v, r_obs = stats::cor(yr$ya, yr[[v]]), r_sim = stats::cor(yr$sa, yr[[v]]), stringsAsFactors = FALSE))); ct$score <- (abs(ct$r_obs) + abs(ct$r_sim)) / 2; tall[[cr]] <- ct
  best <- ct$variable[which.max(ct$score)]; bx <- yr[[best]]; k <- stats::sd(c(yr$ya, yr$sa)) / stats::sd(bx); bt2 <- ct[ct$variable == best, ]; r_os <- stats::cor(yr$ya, yr$sa)
  pl <- rbind(data.frame(Year = yr$Year, series = "Observed yield anomaly", v = yr$ya), data.frame(Year = yr$Year, series = "Simulated yield anomaly", v = yr$sa), data.frame(Year = yr$Year, series = "Climate variable (right axis)", v = bx * k))
  pl$series <- factor(pl$series, levels = c("Observed yield anomaly", "Simulated yield anomaly", "Climate variable (right axis)"))
  sub <- sprintf("Climate variable: %s. Correlation with climate: observed %.2f, simulated %.2f; observed with simulated %.2f. %d to %d provinces per year, %d to %d.", tolower(VN[[best]]), bt2$r_obs, bt2$r_sim, r_os, min(yr$n_prov), max(yr$n_prov), min(yr$Year), max(yr$Year))
  g <- ggplot(pl, aes(Year, v, colour = series, linetype = series)) + geom_hline(yintercept = 0, colour = "grey75", linewidth = 0.3) + geom_line(linewidth = 0.7) + geom_point(size = 1.1) +
    scale_colour_manual(values = c("Observed yield anomaly" = "#1b6ca8", "Simulated yield anomaly" = "#d95f02", "Climate variable (right axis)" = "#4d4d4d"), name = NULL) +
    scale_linetype_manual(values = c("Observed yield anomaly" = "solid", "Simulated yield anomaly" = "solid", "Climate variable (right axis)" = "dashed"), name = NULL) +
    scale_y_continuous(name = "Yield change relative to the previous 5 years", labels = scales::percent_format(accuracy = 1), sec.axis = sec_axis(~ . / k, name = VAXIS[[best]])) +
    scale_x_continuous(breaks = seq(1985, 2015, 5)) + labs(title = CN[[cr]], subtitle = paste(strwrap(sub, 120), collapse = "\n"), x = NULL) + th + theme(legend.position = "bottom", plot.title = element_text(face = "bold", size = 11), plot.subtitle = element_text(size = 9))
  plots[[cr]] <- g; ggsave(file.path(TS, sprintf("%s_timeseries.png", cr)), g, width = 9, height = 4, dpi = 300, bg = "white"); file.copy(file.path(TS, sprintf("%s_timeseries.png", cr)), file.path(FIG, sprintf("fig_ts_%s.png", cr)), overwrite = TRUE)
  write.csv(yr, file.path(TS, sprintf("%s_yearly_means.csv", cr)), row.names = FALSE)
  tsel[[cr]] <- data.frame(crop = CN[[cr]], variable = VN[[best]], r_obs = bt2$r_obs, r_sim = bt2$r_sim, r_os = r_os, years = nrow(yr), pmin = min(yr$n_prov), pmax = max(yr$n_prov), stringsAsFactors = FALSE)
  k2 <- cname(cr); addm(paste0("TsVar", k2), tolower(VN[[best]])); addm(paste0("TsRo", k2), f2(bt2$r_obs)); addm(paste0("TsRs", k2), f2(bt2$r_sim)); addm(paste0("TsRos", k2), f2(r_os)); addm(paste0("TsYears", k2), nrow(yr))
}
ggsave(file.path(TS, "all_crops_timeseries.png"), patchwork::wrap_plots(plots, ncol = 1) + patchwork::plot_layout(guides = "collect") & theme(legend.position = "bottom"), width = 9, height = 4 * length(plots), dpi = 200, bg = "white")
sm <- do.call(rbind, tsel); ta <- do.call(rbind, tall); write.csv(sm, file.path(TS, "timeseries_selected.csv"), row.names = FALSE); write.csv(ta, file.path(TS, "timeseries_correlations_all.csv"), row.names = FALSE)
gtab(data.frame(sm$crop, sm$variable, f2(sm$r_obs), f2(sm$r_sim), f2(sm$r_os), sm$years, paste(sm$pmin, "to", sm$pmax)), "llrrrrr", c("Crop", "Climate variable", "r observed", "r simulated", "r observed and simulated", "Years", "Provinces per year"), "t_ts.tex")
gtab(data.frame(CN[ta$crop], VN[ta$variable], f2(ta$r_obs), f2(ta$r_sim)), "llrr", c("Crop", "Climate variable", "r observed", "r simulated"), "t_ts_all.tex")
addm("TsMinProv", MIN_PROV)
writeLines(c("% generated by 72_make_report_assets_v2.R - do not edit", mac), file.path(REP, "numbers.tex"))
cat("assets written to", REP, "\n")
