# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-14 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/82_scenario_rasters.R
# =============================================================================
# RASTERS FOR THE SCENARIO ENSEMBLE (2026-10-11, year handling fixed 2026-10-14). Reads the compact grid-year yield tables
# written by the scenario run (results_scen_clean/<scenario>/<realization>/<Crop>/<Crop>_simulated_grid_year.csv.gz) and writes
#   per realization and crop (<out>/realizations/<scenario>/<realization>/):
#       <Crop>_yield_<y0>-<y1>.tif   multi-layer stack, one layer per harvest year (layer names = years)
#       <Crop>_yield_mean.tif        long-term mean over the years with a valid yield
#       <Crop>_yield_nvalid_years.tif  number of years behind that mean
#   per scenario and crop (<out>/ensemble/<scenario>/):
#       <Crop>_ens_mean_<y0>-<y1>.tif   mean over realizations, per year
#       <Crop>_ens_sd_<y0>-<y1>.tif     spread (standard deviation) over realizations, per year
#       <Crop>_ens_mean_longterm.tif    ensemble mean over all years
#   per crop (<out>/ensemble/difference/):
#       <Crop>_diff_historical_minus_histnat_<y0>-<y1>.tif   ensemble-mean difference per year (kg/ha)
#       <Crop>_diff_longterm.tif and <Crop>_diff_pct_longterm.tif   long-term difference, in kg/ha and in percent of hist-nat
#   and a table <out>/domain_mean_by_year.csv (domain-mean yield per scenario, crop, year: ensemble mean and spread).
# Yields <= 0 (DSSAT's -99 for a failed or missing season) are treated as missing in ALL products.
# Layers are HARVEST years (HYEAR): Cassava runs 1961-2019 and a few PearlMillet seasons that cross New Year end in 2019.
# The layer set of a crop is the UNION of the harvest years of all its realizations and both scenarios, so no realization is
# dropped and the two scenarios always share the same layers (a year without a value in a cell is NA there).
# 0.5 degree, EPSG:4326, the same grid as the calibration rasters.
#
#   Rscript scripts/82_scenario_rasters.R <PKG_ROOT> [results_root=results_scen] [--out=<results_root>/rasters] [--crops=A,B]
#
# Needs terra (module load R GDAL PROJ SQLITE GEOS on the cluster).

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/82_scenario_rasters.R <PKG_ROOT> [results_root=results_scen] [--out=...] [--crops=A,B]")
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
PKG <- normalizePath(pos[1]); ROOT <- file.path(PKG, if (length(pos) >= 2) pos[2] else "results_scen")
OUT <- getarg("out", file.path(ROOT, "rasters")); CROPS_ARG <- getarg("crops", NA)
suppressMessages(library(terra))
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)

lk <- utils::read.csv(file.path(PKG, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
tmpl <- rast(ext(min(lk$lon) - .25, max(lk$lon) + .25, min(lk$lat) - .25, max(lk$lat) + .25), resolution = 0.5, crs = "EPSG:4326")
cell_of <- stats::setNames(cellFromXY(tmpl, cbind(lk$lon, lk$lat)), lk$GridID)
wr <- function(r, f) writeRaster(r, f, overwrite = TRUE, gdal = "COMPRESS=LZW", NAflag = -9999)
mk_stack <- function(m, years) { r <- rast(tmpl, nlyrs = length(years)); values(r) <- m; names(r) <- as.character(years); r }

fs <- list.files(ROOT, pattern = "_simulated_grid_year[.]csv[.]gz$", recursive = TRUE, full.names = TRUE)
fs <- fs[!grepl("/rasters", fs, fixed = TRUE)]   # also skips rasters_old_* folders
if (!length(fs)) stop("no simulated grid-year files under ", ROOT)
info <- do.call(rbind, lapply(fs, function(f) { p <- strsplit(substr(f, nchar(ROOT) + 2L, nchar(f)), "/", fixed = TRUE)[[1]]
  data.frame(file = f, scenario = p[1], realization = p[2], crop = p[3], stringsAsFactors = FALSE) }))
if (!is.na(CROPS_ARG)) info <- info[info$crop %in% strsplit(CROPS_ARG, ",")[[1]], ]
cat(sprintf("%d files: %d scenario(s), %d realization(s), %d crop(s)\n", nrow(info), length(unique(info$scenario)), length(unique(info$realization)), length(unique(info$crop))))

dom <- list(); ens_keep <- list()
for (cr in sort(unique(info$crop))) {
  zc <- info[info$crop == cr, ]
  dl <- lapply(seq_len(nrow(zc)), function(i) {
    d <- utils::read.csv(gzfile(zc$file[i]), stringsAsFactors = FALSE)
    d <- d[is.finite(d$sim) & d$sim > 0 & d$GridID %in% names(cell_of), c("GridID", "Year", "sim")]
    if (!nrow(d)) message("  no valid yields in ", zc$file[i])
    d })
  years <- sort(unique(unlist(lapply(dl, function(d) d$Year))))
  if (!length(years)) next
  rg <- sprintf("%d-%d", min(years), max(years))
  for (sc in sort(unique(zc$scenario))) {
    n_ok <- 0L; S <- Q <- N <- NULL
    for (i in which(zc$scenario == sc)) {
      d <- dl[[i]]; if (!nrow(d)) next
      m <- matrix(NA_real_, ncell(tmpl), length(years)); m[cbind(cell_of[d$GridID], match(d$Year, years))] <- d$sim
      od <- file.path(OUT, "realizations", sc, zc$realization[i]); dir.create(od, recursive = TRUE, showWarnings = FALSE)
      wr(mk_stack(m, years), file.path(od, sprintf("%s_yield_%s.tif", cr, rg)))
      nv <- rowSums(is.finite(m)); mn <- ifelse(nv > 0, rowSums(m, na.rm = TRUE) / pmax(nv, 1), NA_real_)
      wr(setValues(rast(tmpl), mn), file.path(od, sprintf("%s_yield_mean.tif", cr)))
      r_nv <- setValues(rast(tmpl), ifelse(nv > 0, nv, NA)); wr(r_nv, file.path(od, sprintf("%s_yield_nvalid_years.tif", cr)))
      mm <- m; mm[!is.finite(mm)] <- 0; fin <- is.finite(m) * 1
      if (is.null(S)) { S <- mm; Q <- mm^2; N <- fin } else { S <- S + mm; Q <- Q + mm^2; N <- N + fin }
      n_ok <- n_ok + 1L
    }
    if (n_ok == 0L) next
    mean_m <- ifelse(N > 0, S / pmax(N, 1), NA_real_)
    sd_m <- ifelse(N > 1, sqrt(pmax(Q / pmax(N, 1) - (S / pmax(N, 1))^2, 0) * N / pmax(N - 1, 1)), NA_real_)
    ed <- file.path(OUT, "ensemble", sc); dir.create(ed, recursive = TRUE, showWarnings = FALSE)
    wr(mk_stack(mean_m, years), file.path(ed, sprintf("%s_ens_mean_%s.tif", cr, rg)))
    wr(mk_stack(sd_m, years), file.path(ed, sprintf("%s_ens_sd_%s.tif", cr, rg)))
    lt <- rowMeans(mean_m, na.rm = TRUE); lt[is.nan(lt)] <- NA
    wr(setValues(rast(tmpl), lt), file.path(ed, sprintf("%s_ens_mean_longterm.tif", cr)))
    ens_keep[[paste(cr, sc)]] <- list(crop = cr, scenario = sc, mean = mean_m, years = years, lt = lt, n = n_ok)
    dom[[paste(cr, sc)]] <- data.frame(crop = cr, scenario = sc, year = years, realizations = n_ok,
      domain_mean_ens_mean = round(colMeans(mean_m, na.rm = TRUE), 1), domain_mean_ens_sd = round(apply(sd_m, 2, function(v) mean(v, na.rm = TRUE)), 1),
      valid_cells = colSums(is.finite(mean_m)), stringsAsFactors = FALSE)
    cat(sprintf("  %-12s %-18s %d realization(s), years %s, %d cells with data\n", cr, sc, n_ok, rg, sum(is.finite(lt))))
  }
  rm(dl); invisible(gc())
}
# hist-nat versus historical, per crop
for (cr in unique(info$crop)) {
  a <- ens_keep[[paste(cr, "historicalssp245")]]; b <- ens_keep[[paste(cr, "hist-nat")]]
  if (is.null(a) || is.null(b) || !identical(a$years, b$years)) next
  dd <- file.path(OUT, "ensemble", "difference"); dir.create(dd, recursive = TRUE, showWarnings = FALSE)
  rg <- sprintf("%d-%d", min(a$years), max(a$years))
  wr(mk_stack(a$mean - b$mean, a$years), file.path(dd, sprintf("%s_diff_historical_minus_histnat_%s.tif", cr, rg)))
  wr(setValues(rast(tmpl), a$lt - b$lt), file.path(dd, sprintf("%s_diff_longterm.tif", cr)))
  wr(setValues(rast(tmpl), ifelse(b$lt > 0, 100 * (a$lt - b$lt) / b$lt, NA)), file.path(dd, sprintf("%s_diff_pct_longterm.tif", cr)))
  dv <- a$lt - b$lt; cat(sprintf("  %-12s historical minus hist-nat, long-term: domain mean %+.0f kg/ha (%+.1f%%), cells %d\n", cr, mean(dv, na.rm = TRUE), 100 * mean(dv, na.rm = TRUE) / mean(b$lt, na.rm = TRUE), sum(is.finite(dv))))
}
if (length(dom)) { utils::write.csv(do.call(rbind, dom), file.path(OUT, "domain_mean_by_year.csv"), row.names = FALSE); cat("->", OUT, "\n") }
