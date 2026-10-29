# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_database/02_build_rasters.R
# =============================================================================
# 02_build_rasters.R - rasters in the same file structure as the W5E5 final run.
#
# W5E5 structure (per crop):   <Crop>_yield_<year>.tif   one layer per harvest year
#                              <Crop>_yield_<y0>-<y1>.tif  all-year stack (layer names = years)
#                              <Crop>_yield_mean.tif     long-term mean
# This script writes the same files for every realization of the two MIROC scenarios, by cutting the
# per-realization stacks of the scenario package into single-year files, and copies the W5E5 files
# unchanged:
#   transfer/rasters/<scenario>/<gcm>/<Crop>/...        scenario = historical | hist-nat | w5e5
#   transfer/rasters/ensemble/<scenario|difference>/    ensemble mean, sd and difference products
#   transfer/rasters/raster_index.csv                   every file with scenario, gcm, crop, year
# Value convention (kept as produced, see README): scenario rasters have failed seasons (yield <= 0) as
# NA; the W5E5 rasters are the raw model output. Units kg/ha, 0.5 degree, EPSG:4326, Float32.
# Existing files are skipped, so the script can be restarted.
#
#   Rscript 02_build_rasters.R [crop1,crop2]

suppressMessages(library(terra))
.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "00_config.R"))
args <- commandArgs(trailingOnly = TRUE)
crops <- if (length(args)) strsplit(args[1], ",")[[1]] else CROPS
terraOptions(progress = 0)

idx <- list()
add_idx <- function(file, scenario, gcm, crop, kind, year = NA_integer_)
  idx[[length(idx) + 1L]] <<- data.frame(file = sub(paste0("^", OUT, "/"), "", file), scenario = scenario, gcm = gcm, crop = crop, kind = kind, year = year, stringsAsFactors = FALSE)

# ---- MIROC realizations
for (sc in names(SCENARIOS)) {
  label <- SCENARIOS[[sc]]
  reals <- list.dirs(file.path(SRC$rasters, sc), recursive = FALSE, full.names = FALSE)
  reals <- reals[order(as.integer(sub("^r([0-9]+)i.*$", "\\1", reals)))]
  for (r in reals) {
    gcm <- paste0(GCM_PREFIX, r)
    for (crop in crops) {
      sdir <- file.path(SRC$rasters, sc, r)
      stk <- list.files(sdir, pattern = sprintf("^%s_yield_[0-9]{4}-[0-9]{4}\\.tif$", crop), full.names = TRUE)
      if (length(stk) != 1L) stop(sprintf("%s %s %s: expected one stack file, found %d", sc, r, crop, length(stk)))
      ddir <- file.path(OUT, "rasters", label, gcm, crop); dir.create(ddir, recursive = TRUE, showWarnings = FALSE)
      x <- rast(stk); yrs <- as.integer(names(x))
      if (anyNA(yrs)) stop("layer names are not years in ", stk)
      for (i in seq_along(yrs)) {
        f <- file.path(ddir, sprintf("%s_yield_%d.tif", crop, yrs[i]))
        if (!file.exists(f)) { z <- x[[i]]; names(z) <- as.character(yrs[i]); writeRaster(z, f, datatype = "FLT4S", overwrite = TRUE) }
        add_idx(f, label, gcm, crop, "year", yrs[i])
      }
      for (src in c(stk, file.path(sdir, sprintf("%s_yield_mean.tif", crop)), file.path(sdir, sprintf("%s_yield_nvalid_years.tif", crop)))) {
        if (!file.exists(src)) stop("missing raster: ", src)
        f <- file.path(ddir, basename(src)); if (!file.exists(f)) file.copy(src, f)
        add_idx(f, label, gcm, crop, if (grepl("nvalid", src)) "valid_years" else if (grepl("mean", src)) "mean" else "stack")
      }
    }
    log_msg("%-10s %-22s done", label, gcm)
  }
}

# ---- W5E5 final run: copied unchanged
for (crop in crops) {
  src <- list.files(file.path(SRC$w5e5_tables, crop), pattern = "\\.tif$", full.names = TRUE)
  ddir <- file.path(OUT, "rasters", W5E5_LABEL, W5E5_LABEL, crop); dir.create(ddir, recursive = TRUE, showWarnings = FALSE)
  for (s in src) {
    f <- file.path(ddir, basename(s)); if (!file.exists(f)) file.copy(s, f)
    b <- basename(s); yr <- suppressWarnings(as.integer(sub(sprintf("^%s_yield_([0-9]{4})\\.tif$", crop), "\\1", b)))
    kind <- if (grepl("_mean\\.tif$", b)) "mean" else if (grepl("nvalid_years\\.tif$", b)) "valid_years" else if (grepl("[0-9]{4}-[0-9]{4}\\.tif$", b)) "stack" else "year"
    add_idx(f, W5E5_LABEL, W5E5_LABEL, crop, kind, if (kind == "year") yr else NA_integer_)
  }
  log_msg("%-10s %-22s %-12s %d files", W5E5_LABEL, W5E5_LABEL, crop, length(src))
}

# ---- ensemble products (existing; folder names follow the scenario labels)
ens <- list.dirs(SRC$ensemble, recursive = FALSE, full.names = FALSE)
for (e in ens) {
  label <- if (e %in% names(SCENARIOS)) SCENARIOS[[e]] else e
  ddir <- file.path(OUT, "rasters", "ensemble", label); dir.create(ddir, recursive = TRUE, showWarnings = FALSE)
  for (s in list.files(file.path(SRC$ensemble, e), pattern = "\\.tif$", full.names = TRUE)) {
    f <- file.path(ddir, basename(s)); if (!file.exists(f)) file.copy(s, f)
    add_idx(f, label, "ensemble", sub("_.*$", "", basename(s)), "ensemble")
  }
}

ix <- do.call(rbind, idx)
write.csv(ix, file.path(OUT, "rasters", "raster_index.csv"), row.names = FALSE)
log_msg("done: %d raster files indexed (%d single-year files)", nrow(ix), sum(ix$kind == "year"))
