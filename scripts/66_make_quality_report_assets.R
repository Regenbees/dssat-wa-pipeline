# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/66_make_quality_report_assets.R
# =============================================================================
# FIGURES, TABLES AND KEY-NUMBER MACROS FOR THE OBSERVATION-QUALITY REPORT
# (2026-10-06). Reads the CSVs written by 65_observation_quality_assessment.R and
# writes, under --report-dir:
#   figures/*.png       maps and charts
#   tables/*.tex        booktabs tabulars (no float; the report supplies caption and label)
#   numbers.tex         \newcommand macros for every number quoted in the text, so the text
#                       can never drift from the analysis output
#
#   Rscript scripts/66_make_quality_report_assets.R <PKG_ROOT> [--qa-dir=...] [--report-dir=...]

suppressMessages({library(sf); library(ggplot2); library(patchwork)})
args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
PKG_ROOT <- normalizePath(pos[1])
QA <- getarg("qa-dir", file.path(Sys.getenv("WA_PROJECT_DIR", ".."), "Outputs/climate/quality_assessment"))
REP <- getarg("report-dir", file.path(Sys.getenv("WA_PROJECT_DIR", ".."), "report_climate_yield"))
FIG <- file.path(REP, "figures"); TAB <- file.path(REP, "tables")
dir.create(FIG, recursive = TRUE, showWarnings = FALSE); dir.create(TAB, recursive = TRUE, showWarnings = FALSE)
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
CN <- c(Maize = "Maize", Rice = "Rice", Cassava = "Cassava", PearlMillet = "Pearl millet", Sorghum = "Sorghum")
PN <- c(rain_total = "Seasonal rainfall", max_dry_spell = "Longest dry spell", tmean = "Mean temperature", hot_days = "Days above 35 $^\\circ$C",
        rain_first30 = "Rainfall, first 30 days", srad_mean = "Mean solar radiation")
rd <- function(f) utils::read.csv(file.path(QA, f), stringsAsFactors = FALSE)
sc <- rd("spec_comparison.csv"); sa <- rd("specA_coefficients.csv"); sb <- rd("specB_coefficients.csv"); iav <- rd("interannual_variability.csv")
vp <- rd("variance_partition.csv"); dis <- rd("disaggregation.csv"); dsrc <- rd("disaggregation_by_source.csv"); xs <- rd("cross_source.csv")
dup <- rd("duplicates.csv"); itg <- rd("integrity.csv"); qc <- rd("quality_classes.csv"); rob <- rd("robustness.csv"); scp <- rd("by_scope.csv")
pm <- do.call(rbind, lapply(CROPS, function(cr) { x <- rd(sprintf("%s_province_metrics.csv", cr)); x$crop <- cr; x }))

# ----------------------------------------------------------------- helpers
f1 <- function(x) formatC(x, format = "f", digits = 1); f2 <- function(x) formatC(x, format = "f", digits = 2); f3 <- function(x) formatC(x, format = "f", digits = 3)
fp <- function(p) ifelse(is.na(p), "--", ifelse(p < 0.001, "$<$0.001", formatC(p, format = "f", digits = 3)))
pct <- function(x, d = 1) paste0(formatC(100 * x, format = "f", digits = d), "\\%")
fi <- function(x) formatC(x, format = "d", big.mark = ",")
tab <- function(df, align, header, file) {
  body <- apply(df, 1, function(r) paste(r, collapse = " & "))
  writeLines(c(sprintf("\\begin{tabular}{%s}", align), "\\toprule", paste0(paste(header, collapse = " & "), " \\\\"), "\\midrule",
               paste0(body, " \\\\"), "\\bottomrule", "\\end{tabular}"), file.path(TAB, file))
}
mac <- character(0)
addm <- function(name, value) mac <<- c(mac, sprintf("\\newcommand{\\%s}{%s}", name, value))
cname <- function(cr) gsub("[^A-Za-z]", "", cr)

# ----------------------------------------------------------------- macros
for (cr in CROPS) {
  s <- sc[sc$crop == cr, ]; i <- iav[iav$crop == cr, ]; v <- vp[vp$crop == cr, ]; d <- dis[dis$crop == cr, ]; it <- itg[itg$crop == cr, ]; q <- qc[qc$crop == cr, ]; du <- dup[dup$crop == cr, ]
  k <- cname(cr)
  addm(paste0("ARsq", k), f3(s$A_R2)); addm(paste0("ARsqPct", k), f1(100 * s$A_R2)); addm(paste0("AbootLo", k), f3(s$A_R2_boot_lo)); addm(paste0("AbootHi", k), f3(s$A_R2_boot_hi))
  addm(paste0("AWaldP", k), fp(s$A_wald_p)); addm(paste0("ARsqND", k), f3(s$A_R2_climate_not_detrended))
  addm(paste0("BzeroRsq", k), f3(s$B0_R2)); addm(paste0("BzeroRsqPct", k), f1(100 * s$B0_R2))
  addm(paste0("BoneTrendRsq", k), f3(s$B1_province_trend_R2)); addm(paste0("BoneIncr", k), f3(s$B1_climate_increment_R2)); addm(paste0("BoneIncrPct", k), f1(100 * s$B1_climate_increment_R2)); addm(paste0("BoneWaldP", k), fp(s$B1_wald_p))
  addm(paste0("Cells", k), fi(s$province_year_cells)); addm(paste0("Prov", k), s$provinces)
  addm(paste0("CVraw", k), f3(i$yield_cv_raw)); addm(paste0("CVdet", k), f3(i$yield_cv_detrended)); addm(paste0("CVdetLo", k), f3(i$yield_cv_detrended_q25)); addm(paste0("CVdetHi", k), f3(i$yield_cv_detrended_q75))
  addm(paste0("RainCV", k), f3(i$rain_cv)); addm(paste0("Lagone", k), f2(i$lag1_autocorr)); addm(paste0("CVratio", k), f2(i$ratio_yield_cv_to_rain_cv)); addm(paste0("TmeanSD", k), f2(i$tmean_sd_C))
  addm(paste0("VPspatial", k), pct(v$spatial, 0)); addm(paste0("VPtrend", k), pct(v$trend, 0)); addm(paste0("VPinter", k), pct(v$interannual, 0))
  addm(paste0("PYshare", k), pct(d$province_year_share_of_anomaly_variance, 0)); addm(paste0("IdentShare", k), pct(d$share_province_year_groups_identical, 0))
  addm(paste0("Removed", k), pct(it$share_removed)); addm(paste0("Records", k), fi(it$records)); addm(paste0("MultiSrc", k), pct(du$share_with_multiple_sources))
  addm(paste0("QHigh", k), q$high); addm(paste0("QMed", k), q$medium); addm(paste0("QLow", k), q$low); addm(paste0("QProv", k), q$provinces)
  addm(paste0("FitNom", k), q$fit_p05_raw); addm(paste0("FitQ", k), q$fit_q10); addm(paste0("FitTested", k), q$fit_tested); addm(paste0("FitExp", k), f1(0.05 * q$fit_tested))
}
r2r <- range(sc$A_R2); addm("ARsqMin", f3(r2r[1])); addm("ARsqMax", f3(r2r[2])); addm("ARsqMinPct", f1(100 * r2r[1])); addm("ARsqMaxPct", f1(100 * r2r[2]))
b0r <- range(sc$B0_R2); addm("BzeroMinPct", f1(100 * b0r[1])); addm("BzeroMaxPct", f1(100 * b0r[2]))
b1r <- range(sc$B1_climate_increment_R2); addm("BoneMaxPct", f1(100 * max(b1r))); addm("BoneMinPct", f1(100 * min(b1r)))
addm("TotalCells", fi(sum(sc$province_year_cells)))
addm("OldZeroMin", pct(min(itg$old_screen_raw_zero_share))); addm("OldZeroMax", pct(max(itg$old_screen_raw_zero_share)))
addm("OldZeroCassava", pct(itg$old_screen_raw_zero_share[itg$crop == "Cassava"]))
addm("SentinelShareCassava", pct(itg$sentinel[itg$crop == "Cassava"] / itg$records[itg$crop == "Cassava"]))
addm("QHighTotal", sum(qc$high)); addm("QMedTotal", sum(qc$medium)); addm("QLowTotal", sum(qc$low)); addm("QProvTotal", sum(qc$provinces))
addm("QHighShare", pct(sum(qc$high) / sum(qc$provinces), 0)); addm("QLowShare", pct(sum(qc$low) / sum(qc$provinces), 0))
addm("CrossRMin", f2(min(xs$pearson_r))); addm("CrossRMax", f2(max(xs$pearson_r))); addm("CrossRMSDmin", f1(min(xs$rmsd_pct_of_mean))); addm("CrossRMSDmax", f1(max(xs$rmsd_pct_of_mean)))
addm("CrossRmedian", f2(median(xs$pearson_r)))
addm("IdentHarvest", sprintf("%s to %s", pct(min(dsrc$identical_share[dsrc$source == "harvst_stat"]), 0), pct(max(dsrc$identical_share[dsrc$source == "harvst_stat"]), 0)))
addm("PYshareMin", pct(min(dis$province_year_share_of_anomaly_variance), 0)); addm("PYshareMax", pct(max(dis$province_year_share_of_anomaly_variance), 0))
addm("RemovedMin", pct(min(itg$share_removed))); addm("RemovedMax", pct(max(itg$share_removed)))
addm("VPinterMin", pct(min(vp$interannual), 0)); addm("VPinterMax", pct(max(vp$interannual), 0)); addm("VPspatialMin", pct(min(vp$spatial), 0)); addm("VPspatialMax", pct(max(vp$spatial), 0))
addm("CVdetMin", f2(min(iav$yield_cv_detrended))); addm("CVdetMax", f2(max(iav$yield_cv_detrended))); addm("RainCVMin", f2(min(iav$rain_cv))); addm("RainCVMax", f2(max(iav$rain_cv)))
addm("TotalFitTested", sum(qc$fit_tested)); addm("TotalFitNom", sum(qc$fit_p05_raw)); addm("TotalFitQ", sum(qc$fit_q10)); addm("TotalFitExp", f1(0.05 * sum(qc$fit_tested)))
pcode <- c(rain_total = "RainTotal", max_dry_spell = "DrySpell", tmean = "Tmean", hot_days = "HotDays", rain_first30 = "RainFirst", srad_mean = "Srad")
for (i in seq_len(nrow(sa))) {
  k <- paste0(cname(sa$crop[i]), pcode[[sa$predictor[i]]])
  addm(paste0("Eff", k), formatC(sa$effect_pct_per_unit[i], format = "f", digits = 2)); addm(paste0("PA", k), fp(sa$p_cluster[i])); addm(paste0("Beta", k), f3(sa$std_beta[i]))
}
cs <- scp[startsWith(scp$scope, "country:"), ]; j <- which.max(cs$R2)
addm("ScopeMaxVal", f3(cs$R2[j])); addm("ScopeMaxCrop", CN[[cs$crop[j]]]); addm("ScopeMaxCountry", sub("country:", "", cs$scope[j]))
addm("ScopeMaxPct", f1(100 * cs$R2[j])); addm("ScopeMedianCountry", f3(median(cs$R2)))
rv <- c(rob$R2[!is.na(rob$R2)], rob$R2_min[!is.na(rob$R2_min)], rob$R2_max[!is.na(rob$R2_max)]); addm("RobMinPct", f1(100 * min(rv))); addm("RobMaxPct", f1(100 * max(rv)))
zs <- scp[startsWith(scp$scope, "zone:"), ]; addm("ZoneMaxPct", f1(100 * max(zs$R2)))
ss <- scp[startsWith(scp$scope, "source:"), ]; addm("SourceMaxPct", f1(100 * max(ss$R2)))
bb <- sa[sa$p_cluster < 0.05, ]; addm("NSigA", nrow(bb)); addm("NPredA", nrow(sa))
addm("CrossRatioMaxPct", f1(100 * max(abs(xs$mean_ratio_a_to_b - 1))))
writeLines(c("% generated by 66_make_quality_report_assets.R - do not edit", mac), file.path(REP, "numbers.tex"))

# ----------------------------------------------------------------- tables
tab(data.frame(CN[itg$crop], fi(itg$records), fi(itg$sentinel), fi(itg$iqr_outliers), pct(itg$share_removed), fi(itg$grids), fi(itg$grid_years),
               paste0(itg$year_min, "--", itg$year_max), itg$median_years_per_grid, pct(dup$share_with_multiple_sources), pct(dup$share_in_repeated_source_records)),
    "lrrrrrrcrrr", c("Crop", "Records", "Sentinel", "Outliers", "Removed", "Grid cells", "Grid-years", "Years", "Median yr/cell", "Multi-source", "Repeated"), "t_integrity.tex")
tab(data.frame(CN[iav$crop], iav$provinces, iav$median_n_years, f3(iav$yield_cv_raw), sprintf("%s (%s--%s)", f3(iav$yield_cv_detrended), f3(iav$yield_cv_detrended_q25), f3(iav$yield_cv_detrended_q75)),
               f3(iav$rain_cv), f2(iav$tmean_sd_C), f1(iav$dryspell_sd_days), f2(iav$lag1_autocorr), f2(iav$ratio_yield_cv_to_rain_cv)),
    "lrrrcrrrrr", c("Crop", "Provinces", "Years", "CV raw", "CV detrended (IQR)", "CV rain", "SD Tmean", "SD dry spell", "Lag-1 r", "CV ratio"), "t_iav.tex")
tab(data.frame(CN[vp$crop], pct(vp$spatial, 1), pct(vp$trend, 1), pct(vp$interannual, 1), pct(dis$province_year_share_of_anomaly_variance, 1), pct(dis$share_province_year_groups_identical, 1)),
    "lrrrrr", c("Crop", "Spatial", "Trend", "Interannual", "Province-year effect", "Identical-value groups"), "t_variance.tex")
tab(data.frame(CN[sc$crop], fi(sc$province_year_cells), sc$provinces,
               sprintf("%s [%s, %s]", f3(sc$A_R2), f3(sc$A_R2_boot_lo), f3(sc$A_R2_boot_hi)), fp(sc$A_wald_p), f3(sc$A_R2_climate_not_detrended),
               f3(sc$B0_R2), f3(sc$B1_province_trend_R2), f3(sc$B1_climate_increment_R2), fp(sc$B1_wald_p)),
    "lrrcrrrrrr", c("Crop", "Cells", "Prov.", "A: $R^2$ [95\\% CI]", "A: Wald $p$", "A, climate not detrended", "B0: $R^2$", "B1: province+trend $R^2$", "B1: climate increment", "B1: Wald $p$"), "t_spec.tex")
star <- function(p) ifelse(p < 0.001, "***", ifelse(p < 0.01, "**", ifelse(p < 0.05, "*", "")))
tab(data.frame(CN[sa$crop], PN[sa$predictor], paste0(f3(sa$std_beta), star(sa$p_cluster)), f3(sa$se_cluster), fp(sa$p_cluster), sprintf("[%s, %s]", f3(sa$boot_lo), f3(sa$boot_hi)),
               sprintf("%s per %s", formatC(sa$effect_pct_per_unit, format = "f", digits = 2, flag = "+"), gsub("MJ m-2 d-1", "MJ m$^{-2}$ d$^{-1}$", gsub(" C$", " $^\\\\circ$C", sa$unit))), f4 <- formatC(sa$drop_one_R2_loss, format = "f", digits = 4)),
    "llrrrcll", c("Crop", "Predictor", "Std. coefficient", "Cluster SE", "$p$", "Bootstrap 95\\% CI", "Effect on yield (\\%)", "$R^2$ lost if dropped"), "t_coefA.tex")
sbw <- sb[sb$spec == "B0", ]
tab(data.frame(CN[sbw$crop], PN[sbw$predictor], formatC(sbw$beta, format = "f", digits = 1), formatC(sbw$se_cluster, format = "f", digits = 1), fp(sbw$p_cluster),
               sprintf("%s kg ha$^{-1}$ per %s", formatC(sbw$effect_per_unit, format = "f", digits = 1, flag = "+"), gsub(" C$", " $^\\\\circ$C", gsub("MJ m-2 d-1", "MJ m$^{-2}$ d$^{-1}$", sbw$unit)))),
    "llrrrl", c("Crop", "Predictor", "Coefficient", "Cluster SE", "$p$", "Effect on yield"), "t_coefB0.tex")
sbw <- sb[sb$spec == "B1", ]
tab(data.frame(CN[sbw$crop], PN[sbw$predictor], formatC(sbw$beta, format = "f", digits = 1), formatC(sbw$se_cluster, format = "f", digits = 1), fp(sbw$p_cluster),
               sprintf("%s kg ha$^{-1}$ per %s", formatC(sbw$effect_per_unit, format = "f", digits = 1, flag = "+"), gsub(" C$", " $^\\\\circ$C", gsub("MJ m-2 d-1", "MJ m$^{-2}$ d$^{-1}$", sbw$unit)))),
    "llrrrl", c("Crop", "Predictor", "Coefficient", "Cluster SE", "$p$", "Effect on yield"), "t_coefB1.tex")
rb <- rob; rb$val <- ifelse(is.na(rb$R2), sprintf("%s to %s", f3(rb$R2_min), f3(rb$R2_max)), f3(rb$R2))
rb$variant <- sub("leave-one-country-out \\(min / max over (\\d+)\\)", "leave-one-country-out (range over \\1)", rb$variant)
tab(data.frame(CN[rb$crop], rb$variant, ifelse(is.na(rb$n_cells), "--", fi(rb$n_cells)), ifelse(is.na(rb$n_provinces), "--", rb$n_provinces), rb$val),
    "llrrr", c("Crop", "Variant", "Cells", "Provinces", "$R^2$ (Spec.\\ A)"), "t_robust.tex")
tab(data.frame(CN[xs$crop], paste(sub("_", " ", xs$source_a), "vs", sub("_", " ", xs$source_b)), fi(xs$shared_grid_years), xs$grids, f2(xs$pearson_r), f2(xs$mean_ratio_a_to_b), fi(xs$rmsd_kg_ha), f1(xs$rmsd_pct_of_mean)),
    "llrrrrrr", c("Crop", "Source pair (A vs B)", "Shared grid-years", "Cells", "Pearson $r$", "Mean A/B", "RMSD (kg ha$^{-1}$)", "RMSD (\\% of mean)"), "t_crosssource.tex")
tab(data.frame(CN[qc$crop], qc$provinces, qc$pass_years, qc$pass_integrity, qc$pass_variability, qc$pass_climate, qc$high, qc$medium, qc$low, qc$fit_tested, qc$fit_p05_raw, qc$fit_q10),
    "lrrrrrrrrrrr", c("Crop", "Prov.", "C1", "C2", "C3", "C4", "High", "Medium", "Low", "Tested", "$p<0.05$", "$q<0.10$"), "t_quality.tex")
sp <- scp; sp$crop <- CN[sp$crop]; sp$scope <- sub("source:", "source: ", sub("zone:", "rainfall zone: ", sub("country:", "country: ", sp$scope))); sp$scope <- gsub("_", " ", sp$scope)
tab(data.frame(sp$crop, sp$scope, fi(sp$n_cells), sp$n_provinces, f3(sp$R2)), "llrrr", c("Crop", "Subset", "Cells", "Provinces", "$R^2$ (Spec.\\ A)"), "t_scope.tex")
writeLines(paste0(apply(data.frame(sp$crop, sp$scope, fi(sp$n_cells), sp$n_provinces, f3(sp$R2)), 1, paste, collapse = " & "), " \\\\"), file.path(TAB, "t_scope_body.tex"))

# ----------------------------------------------------------------- maps
adm2 <- sf::st_make_valid(sf::st_read(file.path(PKG_ROOT, "shp", "westafrica.shp"), quiet = TRUE))
lk <- utils::read.csv(file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
u <- unique(lk[, c("country_shp", "region")]); dupn <- u$region[duplicated(u$region)]
cache <- file.path(QA, "province_polygons.rds")
if (file.exists(cache)) { prov <- readRDS(cache) } else {
  dis_by <- function(x, f) { k <- split(seq_len(nrow(x)), x[[f]]); g <- lapply(k, function(i) sf::st_union(sf::st_geometry(x)[i])); sf::st_sf(key = names(g), geometry = do.call(c, g), crs = sf::st_crs(x)) }
  adm2$pk <- paste(adm2$COUNTRY, adm2$NAME_1, sep = "||"); prov <- dis_by(adm2, "pk")
  prov$country <- sub("\\|\\|.*", "", prov$key); prov$name1 <- sub(".*\\|\\|", "", prov$key)
  saveRDS(prov, cache)
}
prov$province <- ifelse(prov$name1 %in% dupn, paste0(prov$name1, " (", prov$country, ")"), prov$name1)
ctry <- local({ k <- split(seq_len(nrow(adm2)), adm2$COUNTRY); g <- lapply(k, function(i) sf::st_union(sf::st_geometry(adm2)[i])); sf::st_sf(country = names(g), geometry = do.call(c, g), crs = sf::st_crs(adm2)) })
mt <- mean(pm$province %in% prov$province); message(sprintf("province polygons matched for %.1f%% of assessed provinces", 100 * mt))
base_theme <- theme_void(base_family = "sans") + theme(plot.title = element_text(size = 10, face = "bold", hjust = 0), legend.position = "right", legend.title = element_text(size = 8), legend.text = element_text(size = 7),
                                                       plot.margin = margin(2, 2, 2, 2))
map_panel <- function(cr, col, scale, title, outline = NULL) {
  d <- pm[pm$crop == cr, ]; g <- merge(prov, d, by = "province", all.x = TRUE)
  p <- ggplot() + geom_sf(data = g, aes(fill = .data[[col]]), colour = "grey70", linewidth = 0.08)
  if (!is.null(outline)) p <- p + geom_sf(data = g[!is.na(g[[outline]]) & g[[outline]], ], fill = NA, colour = "black", linewidth = 0.45)
  p + geom_sf(data = ctry, fill = NA, colour = "grey15", linewidth = 0.25) + scale + labs(title = title) + base_theme
}
grid_maps <- function(plots, file, w = 10, h = 6.2) {
  fig <- patchwork::wrap_plots(c(plots, list(patchwork::guide_area())), ncol = 3) + patchwork::plot_layout(guides = "collect") & theme(legend.position = "right")
  ggsave(file.path(FIG, file), fig, width = w, height = h, dpi = 300, bg = "white")
}
fillc <- function(name, lim, pal = "YlGnBu", dir = 1, trans = "identity")
  scale_fill_distiller(name = paste(strwrap(name, 26), collapse = "\n"), palette = pal, direction = dir, limits = lim, oob = scales::squish, na.value = "grey90", trans = trans,
                       guide = guide_colourbar(direction = "vertical", barheight = unit(1.6, "in"), barwidth = unit(0.18, "in")))
grid_maps(lapply(CROPS, function(cr) map_panel(cr, "n_years", fillc("Years of observations (province-year cells)", c(8, 39)), CN[[cr]])), "fig_coverage.png")
grid_maps(lapply(CROPS, function(cr) map_panel(cr, "cv_detrended", fillc("Interannual CV of detrended yield", c(0.05, 0.5), "YlOrRd"), CN[[cr]])), "fig_cv_maps.png")
grid_maps(lapply(CROPS, function(cr) map_panel(cr, "rain_cv", fillc("Interannual CV of seasonal rainfall", c(0.05, 0.4), "PuBu"), CN[[cr]])), "fig_raincv_maps.png")
pm$fit_R2c <- pm$fit_R2; pm$fit_sig <- !is.na(pm$fit_q) & pm$fit_q < 0.10
grid_maps(lapply(CROPS, function(cr) map_panel(cr, "fit_R2c", fillc("Variance of yield anomaly explained by rainfall and temperature (R²)", c(0, 0.6), "Blues"), CN[[cr]], outline = "fit_sig")), "fig_province_fit.png")
pm$quality_f <- pm$quality
qpl <- lapply(CROPS, function(cr) { d <- pm[pm$crop == cr, ]; g <- merge(prov, d, by = "province", all.x = TRUE)
  ggplot() + geom_sf(data = g, aes(fill = quality_f), colour = "grey70", linewidth = 0.08) + geom_sf(data = ctry, fill = NA, colour = "grey15", linewidth = 0.25) +
    scale_fill_manual(name = "Fitness for use", values = c(high = "#1b7837", medium = "#fee08b", low = "#d73027"), limits = c("high", "medium", "low"), na.value = "grey90", na.translate = FALSE) + labs(title = CN[[cr]]) + base_theme + theme(legend.position = "none") })
# one stand-alone legend (a panel with no 'high' province would otherwise draw a blank key and a second legend)
qleg <- ggplot(data.frame(x = 1, y = 1, k = factor(c("high", "medium", "low"), levels = c("high", "medium", "low"))), aes(x, y, fill = k)) + geom_tile() +
  scale_fill_manual(name = "Fitness for use", values = c(high = "#1b7837", medium = "#fee08b", low = "#d73027")) + coord_cartesian(xlim = c(10, 11)) +
  theme_void(base_family = "sans") + theme(legend.position = "inside", legend.position.inside = c(0.35, 0.5), legend.title = element_text(size = 9), legend.text = element_text(size = 8))
ggsave(file.path(FIG, "fig_quality_classes.png"), patchwork::wrap_plots(c(qpl, list(qleg)), ncol = 3), width = 10, height = 6.2, dpi = 300, bg = "white")

# ----------------------------------------------------------------- charts
th <- theme_bw(base_family = "sans", base_size = 10) + theme(panel.grid.minor = element_blank(), legend.position = "bottom")
vl <- rbind(data.frame(crop = vp$crop, part = "Spatial (between provinces)", share = vp$spatial), data.frame(crop = vp$crop, part = "Province trend", share = vp$trend),
            data.frame(crop = vp$crop, part = "Interannual residual", share = vp$interannual))
vl$part <- factor(vl$part, levels = c("Interannual residual", "Province trend", "Spatial (between provinces)")); vl$crop <- factor(CN[vl$crop], levels = CN)
p1 <- ggplot(vl, aes(crop, share, fill = part)) + geom_col(width = 0.7) + scale_fill_manual(values = c("Spatial (between provinces)" = "#4575b4", "Province trend" = "#fdae61", "Interannual residual" = "#d73027"), name = NULL) +
  scale_y_continuous(labels = scales::percent) + labs(x = NULL, y = "Share of raw yield variance", title = "a  Variance of raw yield") + th + guides(fill = guide_legend(nrow = 3))
cv <- rbind(data.frame(crop = pm$crop, what = "Yield, raw", v = pm$cv_raw), data.frame(crop = pm$crop, what = "Yield, detrended", v = pm$cv_detrended), data.frame(crop = pm$crop, what = "Seasonal rainfall", v = pm$rain_cv))
cv$crop <- factor(CN[cv$crop], levels = CN); cv$what <- factor(cv$what, levels = c("Yield, raw", "Yield, detrended", "Seasonal rainfall"))
p2 <- ggplot(cv, aes(crop, v, fill = what)) + geom_boxplot(outlier.size = 0.4, linewidth = 0.3, width = 0.7) + scale_fill_manual(values = c("Yield, raw" = "#bdbdbd", "Yield, detrended" = "#fc8d59", "Seasonal rainfall" = "#74add1"), name = NULL) +
  coord_cartesian(ylim = c(0, 0.8)) + labs(x = NULL, y = "Interannual coefficient of variation", title = "b  Interannual variability by province") + th + guides(fill = guide_legend(nrow = 3))
ggsave(file.path(FIG, "fig_variability.png"), p1 + p2 + plot_layout(widths = c(1, 1.3)), width = 10, height = 4.2, dpi = 300, bg = "white")

sc2 <- sc; sc2$crop <- factor(CN[sc2$crop], levels = rev(CN))
pa <- ggplot(sc2, aes(A_R2, crop)) + geom_pointrange(aes(xmin = A_R2_boot_lo, xmax = A_R2_boot_hi), colour = "#1b6ca8", size = 0.4) + scale_x_continuous(labels = scales::percent_format(accuracy = 0.1), limits = c(0, NA)) +
  labs(x = "Variance explained", y = NULL, title = "a  Spec. A: anomalies,\ninterannual (95% CI)") + th
pb <- ggplot(sc2, aes(B0_R2, crop)) + geom_point(colour = "#1b7837", size = 2.2) + scale_x_continuous(labels = scales::percent_format(accuracy = 1), limits = c(0, 0.5)) +
  labs(x = "Variance explained", y = NULL, title = "b  Spec. B0: actual values,\nspatial gradient") + th + theme(axis.text.y = element_blank())
pc <- ggplot(sc2, aes(B1_climate_increment_R2, crop)) + geom_point(colour = "#b2182b", size = 2.2) + scale_x_continuous(labels = scales::percent_format(accuracy = 0.1), limits = c(0, NA)) +
  labs(x = "Added variance explained", y = NULL, title = "c  Spec. B1: climate added to\nprovince effects and trend") + th + theme(axis.text.y = element_blank())
ggsave(file.path(FIG, "fig_specs.png"), pa + pb + pc + plot_layout(widths = c(1.15, 1, 1)), width = 10, height = 3.6, dpi = 300, bg = "white")

sa2 <- sa; sa2$crop <- factor(CN[sa2$crop], levels = CN); sa2$pred <- factor(gsub("\\$\\^\\\\circ\\$", "\u00b0", PN[sa2$predictor]), levels = rev(unique(gsub("\\$\\^\\\\circ\\$", "\u00b0", PN[sa2$predictor]))))
sa2$sig <- ifelse(sa2$p_cluster < 0.05, "p < 0.05", "not significant")
pf <- ggplot(sa2, aes(std_beta, pred, colour = sig)) + geom_vline(xintercept = 0, colour = "grey60") + geom_pointrange(aes(xmin = boot_lo, xmax = boot_hi), size = 0.35) +
  facet_wrap(~crop, scales = "free_y", ncol = 3) + scale_colour_manual(values = c("p < 0.05" = "#1b6ca8", "not significant" = "grey55"), name = NULL) +
  labs(x = "Standardised coefficient (relative yield change per 1 SD climate anomaly; bootstrap 95% CI)", y = NULL) + th
ggsave(file.path(FIG, "fig_coefficients.png"), pf, width = 10, height = 5, dpi = 300, bg = "white")

xs2 <- xs; xs2$crop <- factor(CN[xs2$crop], levels = CN); xs2$pair <- paste(sub("_", " ", xs2$source_a), "vs", sub("_", " ", xs2$source_b))
pr <- ggplot(xs2, aes(pearson_r, pair, colour = crop)) + geom_vline(xintercept = 0, colour = "grey60") + geom_point(size = 2.4) + scale_colour_brewer(palette = "Dark2", name = NULL) + labs(x = "Pearson correlation on shared grid-years", y = NULL, title = "a  Correlation") + th
pd <- ggplot(xs2, aes(rmsd_pct_of_mean, pair, colour = crop)) + geom_point(size = 2.4) + scale_colour_brewer(palette = "Dark2", name = NULL) + labs(x = "RMSD as % of the mean of the two sources", y = NULL, title = "b  Disagreement") + th + theme(axis.text.y = element_blank())
ggsave(file.path(FIG, "fig_crosssource.png"), pr + pd + plot_layout(guides = "collect") & theme(legend.position = "bottom"), width = 10, height = 3.8, dpi = 300, bg = "white")

# workflow diagram
bx <- data.frame(x = c(1.2, 1.2, 1.2, 3.8, 3.8, 6.4, 9, 9), y = c(3, 2, 1, 3, 1.5, 2.2, 3, 1.4),
  lab = c("Yield records\n(3 sources, 1979-2017)", "W5E5 daily weather\n(0.5 degree grid)", "FAO sowing calendar", "Clean, average sources,\ndetrend per grid cell",
          "Season window and\nclimate indicators\n(detrended per grid cell)", "Province-year cells\n(>= 3 cells, >= 8 years)", "Quality metrics: coverage,\nintegrity, source agreement,\ndisaggregation", "Regression Spec. A, B0, B1;\nprovince fits with FDR;\nfitness classes"))
ed <- data.frame(from = c(1, 2, 3, 4, 5, 6, 6), to = c(4, 5, 5, 6, 6, 7, 8))
ed$x <- bx$x[ed$from] + 0.95; ed$xend <- bx$x[ed$to] - 0.95; ed$y <- bx$y[ed$from]; ed$yend <- bx$y[ed$to]
pw <- ggplot() + geom_segment(data = ed, aes(x = x, xend = xend, y = y, yend = yend), arrow = arrow(length = unit(0.12, "inches")), colour = "grey30") +
  geom_label(data = bx, aes(x, y, label = lab), size = 3, label.size = 0.3, label.padding = unit(0.35, "lines"), family = "sans", fill = "white") + xlim(0, 10.5) + ylim(0.3, 3.6) + theme_void()
ggsave(file.path(FIG, "fig_workflow.png"), pw, width = 10, height = 3.6, dpi = 300, bg = "white")
cat("assets written to", REP, "\n")
