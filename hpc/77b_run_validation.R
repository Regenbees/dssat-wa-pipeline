# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-08
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/77b_run_validation.R
# =============================================================================
# VALIDATION DATABASE OF A SCENARIO RUN ON W5E5 WEATHER (for example the automatic-sowing run), in the SAME form as the validation
# of the fixed-date final run (77_final_validation.R, results_finalrun/validation), so both sowing types can be compared file by file.
# Reads the W5E5 tables of the run (<run>/w5e5/w5e5/<Crop>/<Crop>_simulated_grid_year.csv.gz; Year = harvest year, as in the
# calibration), cleans the simulated yield as the calibration scoring does (hpc_common.R flag_outliers), matches every grid-year
# with the grid observations and computes R2, r, d, MAE, RMSE, nRMSE, NSE, PBIAS and the share within +/-30 % at grid cell, province,
# country and domain level, against both observation sets (detrended = OBS_FILE, actual = COMPARE_OBS_FILE of slurm/config.env).
# Crops without a table in the run (for example cassava in the sowing adaptation run) are left out.
#
#   source slurm/config.env && Rscript scripts/77b_run_validation.R <PKG_ROOT> [--run=results_scen_autosow_std] [--out=<run>/validation]
#   --from=results_finalrun/validation [--out=results_finalrun/validation_all_crops]
#        instead reads the <Crop>_grid_year_sim_obs.csv of an existing validation folder (the fixed-date final run): rebuilds the
#        summary tables of ALL crops there (2026-11-08: the summaries in results_finalrun/validation hold only rice since the rice
#        update rerun of 24 October; the per-grid-year files of all crops are complete). Writes to a new folder, nothing is overwritten.
#
# Writes under --out:
#   validation_<level>_<obsset>.csv     level = grid | province | country | domain; obsset = detrended | actual; all crops stacked
#   <Crop>_grid_year_sim_obs.csv        every grid-year: simulated yield, outlier flag, both observed values, phenology, region, country
#   phenology_province.csv              mean planting day and days after planting to emergence, anthesis and maturity per province
#   compare_with_fixed_date.csv         country and domain accuracy of this run next to the fixed-date final run (results_finalrun/validation)
args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/77b_run_validation.R <PKG_ROOT> [--run=results_scen_autosow_std] [--out=...]")
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
PKG <- normalizePath(pos[1])
RUN <- getarg("run", "results_scen_autosow_std"); FROM <- getarg("from", "")
OUT <- getarg("out", if (nzchar(FROM)) file.path(PKG, "results_finalrun", "validation_all_crops") else file.path(PKG, RUN, "validation"))
if (nzchar(FROM) && normalizePath(file.path(PKG, FROM), mustWork = FALSE) == normalizePath(OUT, mustWork = FALSE)) stop("--out must differ from --from (nothing is overwritten)")
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
adm0 <- utils::read.csv(file.path(PKG, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
obs_label <- function(f) if (grepl("detrend", f)) "detrended" else "actual"
PHEN_COLS <- c("PDOY", "EDAP", "ADAP", "MDAP", "EM2MAT")

level_table <- function(m, by, crop) {
  do.call(rbind, lapply(split(m, m[[by]]), function(z) {
    v <- metrics_of(z$sim, z$yield)
    data.frame(crop = crop, level = by, unit = as.character(z[[by]][1]), n = nrow(z), n_grids = length(unique(z$GridID)), n_years = length(unique(z$Year)),
               sim_mean = round(mean(z$sim), 1), obs_mean = round(mean(z$yield), 1), t(round(v, 4)),
               pct_within_30 = round(100 * mean(z$within_30pct), 1), stringsAsFactors = FALSE) }))
}

lv_acc <- list(); phen_acc <- list()
for (crop in CROPS) {
  f <- if (nzchar(FROM)) file.path(PKG, FROM, sprintf("%s_grid_year_sim_obs.csv", crop)) else file.path(PKG, RUN, "w5e5", "w5e5", crop, sprintf("%s_simulated_grid_year.csv.gz", crop))
  if (!file.exists(f)) { message(sprintf("%-12s no table %s - left out", crop, f)); next }
  CROP <- crop
  source(file.path(PKG, "scripts", "hpc_common.R"), local = FALSE)
  s <- utils::read.csv(if (grepl("\\.gz$", f)) gzfile(f) else f, stringsAsFactors = FALSE)
  s <- s[, setdiff(names(s), c("outlier", "outlier_reason", "country", grep("^obs_", names(s), value = TRUE)))]   # recomputed below
  s <- s[is.finite(s$Year), , drop = FALSE]
  if (!"region" %in% names(s)) s$region <- adm0$region[match(s$GridID, adm0$GridID)]
  if (!"run_id" %in% names(s)) s$run_id <- NA_character_
  s$country <- adm0$country_shp[match(s$GridID, adm0$GridID)]
  s <- flag_outliers(s, "sim")                      # same sentinel + per-grid IQR cleaning as the calibration scoring
  op <- load_obs_pair()
  sets <- list(list(label = obs_label(Sys.getenv("OBS_FILE", "observations_dedup.csv")), obs = op$primary))
  if (!is.null(op$compare)) sets[[2]] <- list(label = obs_label(op$compare_file), obs = op$compare)
  cat(sprintf("\n=== %s: %d provinces, %d grid cells, %d simulated grid-years; %d flagged as simulation outliers ===\n",
              crop, length(unique(s$region)), length(unique(s$GridID)), nrow(s), sum(s$outlier)))

  gy <- s[, c("GridID", "Year", "region", "country", "run_id", "sim", "outlier", intersect(PHEN_COLS, names(s)))]
  for (st in sets) { o <- st$obs[, c("GridID", "Year", "yield")]; names(o)[3] <- paste0("obs_", st$label); gy <- merge(gy, o, by = c("GridID", "Year"), all.x = TRUE) }
  utils::write.csv(gy[order(gy$GridID, gy$Year), ], file.path(OUT, sprintf("%s_grid_year_sim_obs.csv", crop)), row.names = FALSE)

  sc <- s[!s$outlier, ]
  pc <- intersect(PHEN_COLS, names(sc))
  if (length(pc)) { ph <- stats::aggregate(sc[, pc, drop = FALSE], by = list(region = sc$region), FUN = function(x) round(mean(x, na.rm = TRUE), 1))
    phen_acc[[crop]] <- cbind(crop = crop, ph) }

  for (st in sets) {
    m <- merge(sc, st$obs[, c("GridID", "Year", "yield")], by = c("GridID", "Year")); if (!nrow(m)) { message("  no sim/obs overlap for ", st$label); next }
    m$within_30pct <- is.finite(m$sim) & is.finite(m$yield) & m$yield > 0 & abs(m$sim - m$yield) / m$yield <= 0.30
    m$domain <- "domain"; m$province <- m$region
    for (by in c("GridID", "province", "country", "domain")) {
      lt <- level_table(m, by, crop); lt$level <- c(GridID = "grid", province = "province", country = "country", domain = "domain")[[by]]; lt$obs_set <- st$label
      lv_acc[[length(lv_acc) + 1L]] <- lt
    }
    dm <- lv_acc[[length(lv_acc)]]
    cat(sprintf("  vs %-9s domain: n=%d | R2 %.3f d %.3f r %.3f MAE %.0f nRMSE %.1f PBIAS %+.1f%% | %.0f%% within 30%%\n",
                st$label, dm$n, dm$R2, dm$d, dm$r, dm$MAE, dm$nRMSE, dm$PBIAS, dm$pct_within_30))
  }
}
if (!length(lv_acc)) stop("no table found (", if (nzchar(FROM)) FROM else file.path(RUN, "w5e5", "w5e5"), ")")
all <- do.call(rbind, lv_acc)
for (lvl in unique(all$level)) for (os in unique(all$obs_set)) {
  z <- all[all$level == lvl & all$obs_set == os, setdiff(names(all), c("level", "obs_set"))]
  z <- z[order(z$crop, z$unit), ]; utils::write.csv(z, file.path(OUT, sprintf("validation_%s_%s.csv", lvl, os)), row.names = FALSE)
}
if (length(phen_acc)) utils::write.csv(do.call(rbind, phen_acc), file.path(OUT, "phenology_province.csv"), row.names = FALSE)

# side by side with the fixed-date final run (same metrics, same observations)
FV <- file.path(PKG, "results_finalrun", if (dir.exists(file.path(PKG, "results_finalrun", "validation_all_crops"))) "validation_all_crops" else "validation"); cmp <- list()
if (nzchar(FROM)) FV <- ""                           # rebuilding the fixed-date validation itself: no comparison
for (lvl in c("country", "domain")) for (os in unique(all$obs_set)) {
  ff <- file.path(FV, sprintf("validation_%s_%s.csv", lvl, os)); if (!nzchar(FV) || !file.exists(ff)) next
  fx <- utils::read.csv(ff, stringsAsFactors = FALSE); au <- all[all$level == lvl & all$obs_set == os, ]
  k <- c("crop", "unit"); v <- intersect(c("n", "sim_mean", "obs_mean", "R2", "r", "d", "nRMSE", "PBIAS", "pct_within_30"), intersect(names(fx), names(au)))
  m <- merge(fx[, c(k, v)], au[, c(k, v)], by = k, suffixes = c("_fixed", "_auto"))
  if (nrow(m)) cmp[[length(cmp) + 1L]] <- cbind(level = lvl, obs_set = os, m)
}
if (length(cmp)) {
  cm <- do.call(rbind, cmp); cm <- cm[order(cm$level, cm$obs_set, cm$crop, cm$unit), ]
  utils::write.csv(cm, file.path(OUT, "compare_with_fixed_date.csv"), row.names = FALSE)
  d <- cm[cm$level == "domain", ]
  cat("\n=== domain accuracy, fixed date against this run ===\n")
  for (i in seq_len(nrow(d))) cat(sprintf("  %-12s %-9s  R2 %.3f -> %.3f | d %.3f -> %.3f | PBIAS %+6.1f -> %+6.1f %% | mean yield %5.0f -> %5.0f kg/ha\n",
                                          d$crop[i], d$obs_set[i], d$R2_fixed[i], d$R2_auto[i], d$d_fixed[i], d$d_auto[i],
                                          d$PBIAS_fixed[i], d$PBIAS_auto[i], d$sim_mean_fixed[i], d$sim_mean_auto[i]))
}
cat("\n->", OUT, "\n")
