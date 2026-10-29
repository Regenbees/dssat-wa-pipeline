# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-08-25 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/50_classify_region_variance.R
# =============================================================================
# SPATIAL RESOLUTION CLASSIFICATION for round-2 calibration (2026-08-24
# request): decide, PER REGION, whether grids within it behave similarly
# enough to share ONE round-2 parameter search ("region" resolution - pool
# all its grids), or whether they're too different and each needs its OWN
# separate search ("grid" resolution) - based on the ACTUAL SPATIAL
# VARIABILITY of observed yield across grids within that region, not a
# blanket assumption either way.
#
# Purely data-driven: uses only the observations file + grid-admin lookup,
# no simulation results needed, so this can run before or independently of
# any calibration.
#
# Method: for each grid, its own multi-year MEAN observed yield (temporal
# variation within a grid is a separate, already-handled concern - see
# 48_second_round_refinement.R's per-grid temporal ranking; this step is
# about variation BETWEEN grids). For each region, the coefficient of
# variation (CV = SD/mean) of those grid-level means across every grid in
# that region - a scale-independent measure of how differently grids behave
# within the same region. CV <= 0.25 (default) -> "region" (pool); CV > 0.25
# -> "grid" (per-grid). A region with only 1 grid has nothing to be
# heterogeneous ACROSS, so it's trivially classified "region" (pooling a
# single grid with itself changes nothing).
#
#   Rscript scripts/50_classify_region_variance.R <PKG_ROOT> [crops] [--cv-threshold=0.25]

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/50_classify_region_variance.R <PKG_ROOT> [crops] [--cv-threshold=0.25]")
PKG_ROOT <- normalizePath(pos[1])
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
cv_arg <- grep("^--cv-threshold=", args, value = TRUE)
CV_THRESHOLD <- if (length(cv_arg)) as.numeric(sub("^--cv-threshold=", "", cv_arg[1])) else 0.25

CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
OBS_CROP <- c(Maize = "Maize", Rice = "Rice", Cassava = "Cassava", PearlMillet = "Millet", Sorghum = "Sorghum")
Y0 <- 1979L; Y1 <- 2019L

adm <- utils::read.csv(file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)
obs_file <- Sys.getenv("OBS_FILE", "observations_dedup.csv")
obs_all <- utils::read.csv(file.path(PKG_ROOT, "inputs", "obs", obs_file), stringsAsFactors = FALSE)

OUT_DIR <- file.path(PKG_ROOT, "calibration_db")
dir.create(OUT_DIR, recursive = TRUE, showWarnings = FALSE)

summary_rows <- list()
for (crop in CROPS) {
  # is.finite() alone does NOT exclude a literal 0 (or -99/-999) - this
  # codebase's convention (flag_outliers(), hpc_common.R) treats yield <= 0
  # as a MISSING-DATA SENTINEL, not a genuine zero-yield observation, so a
  # grid-year using 0 as a placeholder must be excluded here too, not
  # averaged in as if it were real (2026-08-25 request).
  o <- obs_all[obs_all$Year >= Y0 & obs_all$Year <= Y1 & is.finite(obs_all$yield) & obs_all$yield > 0 &
              obs_all$Crop == OBS_CROP[[crop]], c("GridID", "yield")]
  if (!nrow(o)) { message(sprintf("%-12s no observations found (Crop==%s) - skipping", crop, OBS_CROP[[crop]])); next }

  grid_mean <- stats::aggregate(yield ~ GridID, data = o, FUN = mean)
  grid_mean$region <- adm$region[match(grid_mean$GridID, adm$GridID)]
  grid_mean <- grid_mean[!is.na(grid_mean$region), ]
  if (!nrow(grid_mean)) { message(sprintf("%-12s no grid could be matched to a region - skipping", crop)); next }

  units <- do.call(rbind, lapply(split(grid_mean, grid_mean$region), function(z) {
    n <- nrow(z)
    cv <- if (n < 2) 0 else stats::sd(z$yield) / mean(z$yield)
    if (n < 2 || is.finite(cv) && cv <= CV_THRESHOLD) {
      # POOL: one unit covering the whole region
      data.frame(unit_id = z$region[1], resolution = "region", region = z$region[1],
                grid_ids = paste(z$GridID, collapse = ","), n_grids = n, cv = round(cv, 3),
                stringsAsFactors = FALSE)
    } else {
      # SPLIT: one unit PER GRID in this region
      data.frame(unit_id = z$GridID, resolution = "grid", region = z$region[1],
                grid_ids = z$GridID, n_grids = 1L, cv = round(cv, 3), stringsAsFactors = FALSE)
    }
  }))
  rownames(units) <- NULL

  out_f <- file.path(OUT_DIR, sprintf("%s_spatial_units.csv", crop))
  utils::write.csv(units, out_f, row.names = FALSE)

  n_region_units <- sum(units$resolution == "region")
  n_grid_units <- sum(units$resolution == "grid")
  n_grids_pooled <- sum(units$n_grids[units$resolution == "region"])
  message(sprintf("%-12s %d region(s) total -> %d pooled region-unit(s) (%d grids) + %d per-grid unit(s) (CV>%.2f) -> %s",
                  crop, length(unique(grid_mean$region)), n_region_units, n_grids_pooled, n_grid_units, CV_THRESHOLD, out_f))
  summary_rows[[crop]] <- data.frame(crop = crop, n_regions = length(unique(grid_mean$region)),
    n_region_units = n_region_units, n_grid_units = n_grid_units,
    total_units = nrow(units), stringsAsFactors = FALSE)
}

if (length(summary_rows)) {
  s <- do.call(rbind, summary_rows)
  cat("\n=== spatial resolution classification (CV threshold", CV_THRESHOLD, ") ===\n")
  print(s, row.names = FALSE)
  cat("\ntotal calibration units across all crops:", sum(s$total_units), "\n")
} else {
  cat("\nNo crop produced any spatial units.\n")
}
