# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-08 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/77_final_validation.R
# =============================================================================
# FINAL PRODUCTION RUN, STEP 3: validation metrics of the final simulation (2026-10-08).
# Reads each province's archived Summary.OUT from the final run, cleans simulated
# yield exactly as the calibration scoring does (sentinel + per-grid IQR outliers,
# hpc_common.R flag_outliers), matches it to the observations and computes the
# calibration's own metrics (R2, r, d, MAE, RMSE, nRMSE, NSE, PBIAS, share within
# +/-30%) at four levels: GRID CELL, PROVINCE, COUNTRY and the whole DOMAIN, against
# BOTH observation sets (the detrended file the calibration used, and the actual,
# non-detrended file). Also compares every province with the score its set earned
# during calibration, as a reproducibility check.
#
#   Rscript scripts/77_final_validation.R <PKG_ROOT> [crops] [--table=finalrun] [--out=<PKG_ROOT>/results_finalrun/validation]
#
# Needs: calibration_db/<Crop>_<table>_best_per_region.csv (77_build_final_run.R) and the archived
#        <summary_out_dir>/<run_id>/Summary.OUT of each run. Run with the same environment as the
#        calibration (slurm/config.env: OBS_FILE, COMPARE_OBS_FILE).
# Writes under --out:
#   validation_<level>_<obsset>.csv     level = grid | province | country | domain; obsset = detrended | actual; all crops stacked
#   <Crop>_grid_year_sim_obs.csv        every grid-year: simulated yield, outlier flag, both observed values, phenology, region, country
#   phenology_province.csv              mean planting day and days after planting to emergence, anthesis and maturity per province
#   verification_vs_calibration.csv     per province: calibration-stage d, r, MAE, nRMSE against the same metrics recomputed here
# and, for the map scripts, <PKG_ROOT>/results_finalrun/<Crop>_region_validation_top10.csv (rank-1 rows).

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/77_final_validation.R <PKG_ROOT> [crops] [--table=finalrun] [--out=...]")
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
PKG <- normalizePath(pos[1])
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
TABLE <- getarg("table", "finalrun")
OUT <- getarg("out", file.path(PKG, "results_finalrun", "validation"))
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum"); if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
adm0 <- utils::read.csv(file.path(PKG, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
obs_label <- function(f) if (grepl("detrend", f)) "detrended" else "actual"

lv_acc <- list(); gy_files <- character(0); phen_acc <- list(); ver_acc <- list()
level_table <- function(m, by, crop) {
  do.call(rbind, lapply(split(m, m[[by]]), function(z) {
    v <- metrics_of(z$sim, z$yield)
    data.frame(crop = crop, level = by, unit = as.character(z[[by]][1]), n = nrow(z), n_grids = length(unique(z$GridID)), n_years = length(unique(z$Year)),
               sim_mean = round(mean(z$sim), 1), obs_mean = round(mean(z$yield), 1), t(round(v, 4)),
               pct_within_30 = round(100 * mean(z$within_30pct), 1), stringsAsFactors = FALSE) }))
}

for (crop in CROPS) {
  ff <- file.path(PKG, "calibration_db", sprintf("%s_%s_best_per_region.csv", crop, TABLE))
  if (!file.exists(ff)) { message(sprintf("%-12s no %s - skipping", crop, basename(ff))); next }
  fin <- utils::read.csv(ff, stringsAsFactors = FALSE)
  CROP <- crop
  source(file.path(PKG, "scripts", "hpc_common.R"), local = FALSE)
  db <- utils::read.csv(file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", crop)), stringsAsFactors = FALSE)
  yc <- db$yield_col[1]

  grids_of <- split(adm0$GridID, adm0$region)
  key <- paste(fin$final_run_id, fin$summary_out_dir, sep = "@@"); by_key <- split(seq_len(nrow(fin)), key)
  parts <- lapply(names(by_key), function(k) {
    p <- strsplit(k, "@@", fixed = TRUE)[[1]]; sdir <- file.path(PKG, p[2], p[1])
    if (!file.exists(file.path(sdir, "Summary.OUT"))) { message("  WARNING: missing ", file.path(sdir, "Summary.OUT")); return(NULL) }
    s <- collect_rows(sdir, yc); if (is.null(s) || !nrow(s)) return(NULL)
    regs <- fin$region[by_key[[k]]]; g2r <- stats::setNames(rep(regs, vapply(grids_of[regs], length, 1L)), unlist(grids_of[regs]))
    s <- s[s$GridID %in% names(g2r), , drop = FALSE]; if (!nrow(s)) return(NULL)
    s$region <- unname(g2r[s$GridID]); s$run_id <- p[1]; s
  })
  s <- do.call(rbind, parts)
  if (is.null(s) || !nrow(s)) { message(sprintf("%-12s no simulated output found - skipping", crop)); next }
  s$country <- adm0$country_shp[match(s$GridID, adm0$GridID)]
  s <- flag_outliers(s, "sim")                      # same sentinel + per-grid IQR cleaning as the calibration scoring
  op <- load_obs_pair()
  sets <- list(list(label = obs_label(Sys.getenv("OBS_FILE", "observations_dedup.csv")), obs = op$primary))
  if (!is.null(op$compare)) sets[[2]] <- list(label = obs_label(op$compare_file), obs = op$compare)
  cat(sprintf("\n=== %s: %d provinces, %d simulated grid-years from %d run(s); %d flagged as simulation outliers ===\n", crop, length(unique(s$region)), nrow(s), length(by_key), sum(s$outlier)))

  gy <- s[, c("GridID", "Year", "region", "country", "run_id", "sim", "outlier", intersect(c("PDOY", "EDAP", "ADAP", "MDAP", "EM2MAT"), names(s)))]
  for (st in sets) { o <- st$obs[, c("GridID", "Year", "yield")]; names(o)[3] <- paste0("obs_", st$label); gy <- merge(gy, o, by = c("GridID", "Year"), all.x = TRUE) }
  utils::write.csv(gy[order(gy$GridID, gy$Year), ], file.path(OUT, sprintf("%s_grid_year_sim_obs.csv", crop)), row.names = FALSE)

  sc <- s[!s$outlier, ]
  ph <- stats::aggregate(sc[, intersect(c("PDOY", "EDAP", "ADAP", "MDAP", "EM2MAT"), names(sc))], by = list(region = sc$region), FUN = function(x) round(mean(x, na.rm = TRUE), 1))
  phen_acc[[crop]] <- cbind(crop = crop, ph)

  for (si in seq_along(sets)) {
    st <- sets[[si]]; m <- merge(sc, st$obs[, c("GridID", "Year", "yield")], by = c("GridID", "Year")); if (!nrow(m)) { message("  no sim/obs overlap for ", st$label); next }
    m$within_30pct <- is.finite(m$sim) & is.finite(m$yield) & m$yield > 0 & abs(m$sim - m$yield) / m$yield <= 0.30
    m$domain <- "domain"; m$province <- m$region
    for (by in c("GridID", "province", "country", "domain")) {
      lt <- level_table(m, by, crop); lt$level <- c(GridID = "grid", province = "province", country = "country", domain = "domain")[[by]]; lt$obs_set <- st$label
      lv_acc[[length(lv_acc) + 1L]] <- lt
    }
    dm <- lv_acc[[length(lv_acc)]]
    cat(sprintf("  vs %-9s domain: n=%d | d %.3f r %.3f MAE %.0f nRMSE %.1f PBIAS %+.1f%% | %.0f%% within 30%%\n", st$label, dm$n, dm$d, dm$r, dm$MAE, dm$nRMSE, dm$PBIAS, dm$pct_within_30))
    if (si == 1L) {   # primary observations = the calibration's own: verification + map bridge
      pr <- lv_acc[[length(lv_acc) - 2L]]                   # the province table of this obs set (levels were appended in order grid, province, country, domain)
      pr <- pr[pr$level == "province", ]
      vf <- merge(fin[, c("region", "d", "r", "MAE", "nRMSE")], pr[, c("unit", "d", "r", "MAE", "nRMSE")], by.x = "region", by.y = "unit", suffixes = c("_calibration", "_final"))
      for (mm in c("d", "r", "MAE", "nRMSE")) vf[[paste0("delta_", mm)]] <- round(vf[[paste0(mm, "_final")]] - vf[[paste0(mm, "_calibration")]], 4)
      ver_acc[[crop]] <- cbind(crop = crop, vf)
      cat(sprintf("  reproducibility vs calibration (%d provinces): median |delta d| %.4f, |delta r| %.4f | within 0.01 in d: %d | max |delta d| %.4f\n", nrow(vf),
                  stats::median(abs(vf$delta_d), na.rm = TRUE), stats::median(abs(vf$delta_r), na.rm = TRUE), sum(abs(vf$delta_d) <= 0.01, na.rm = TRUE), max(abs(vf$delta_d), na.rm = TRUE)))
      br <- data.frame(rank = 1L, region = pr$unit, run_id = fin$final_run_id[match(pr$unit, fin$region)], pr[, intersect(c("R2", "r", "d", "RMSE", "MAE", "nRMSE", "NSE", "PBIAS", "pct_within_30", "n", "n_years"), names(pr))], stringsAsFactors = FALSE)
      utils::write.csv(br, file.path(PKG, "results_finalrun", sprintf("%s_region_validation_top10.csv", crop)), row.names = FALSE)
    }
  }
}
if (length(lv_acc)) {
  all <- do.call(rbind, lv_acc)
  for (lvl in unique(all$level)) for (os in unique(all$obs_set)) {
    z <- all[all$level == lvl & all$obs_set == os, setdiff(names(all), c("level", "obs_set"))]
    z <- z[order(z$crop, z$unit), ]; utils::write.csv(z, file.path(OUT, sprintf("validation_%s_%s.csv", lvl, os)), row.names = FALSE)
  }
}
if (length(phen_acc)) utils::write.csv(do.call(rbind, phen_acc), file.path(OUT, "phenology_province.csv"), row.names = FALSE)
if (length(ver_acc)) utils::write.csv(do.call(rbind, ver_acc), file.path(OUT, "verification_vs_calibration.csv"), row.names = FALSE)
cat("\n->", OUT, "\n")
