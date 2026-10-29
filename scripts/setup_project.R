# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/setup_project.R
# =============================================================================
# ============================================================================
# setup_project.R  --  build a full DSSAT calibration project FROM SCRATCH.
#
# Give it the crops, a shapefile of the grid, and where the weather files live;
# it creates one folder per crop containing every input file, pre-filled from
# the grid + ISIMIP calendar, ready to edit and run.
#
#   Rscript scripts/setup_project.R \
#     --crops=Maize,Rice,Sorghum,PearlMillet,Cassava \
#     --shapefile=../shp/westafrica_grid.dbf \
#     --weather_dir=../Weather/W5E5 \
#     [--obs=../Obs_data/Combined_Country_harvst_spam_WA.csv] \
#     [--isimip=../ISIMIP_Sowing/ISIMIP_Sowing_Dates.csv] \
#     [--year=2000] [--wsuffix=7941] [--out=project]
#
# Produces, per crop:
#   project/<Crop>/grid_database.csv   grid_id, cultivar, soil, weather(=GridID+suffix), planting date, coords
#   project/<Crop>/sowing_dates.csv    crop calendar (ISIMIP planting DOY)
#   project/<Crop>/fertilizer.csv      multi-application, default none (-99)
#   project/<Crop>/irrigation.csv      multi-application, default rainfed
#   project/<Crop>/tillage.csv         default none (-99)
#   project/<Crop>/observations.csv    GridID -> observed yield (if --obs given)
#   project/<Crop>/config.yaml         calibration config for this crop
#   project/project.yaml               top-level summary (crops, paths)
# ============================================================================

args <- commandArgs(trailingOnly = TRUE)
getarg <- function(key, default = NULL) {
  hit <- grep(paste0("^--", key, "="), args, value = TRUE)
  if (length(hit)) sub(paste0("^--", key, "="), "", hit[1]) else default
}

crops    <- strsplit(getarg("crops", "Maize"), ",")[[1]]
shapefile <- getarg("shapefile", "../shp/westafrica_grid.dbf")
weather_dir <- getarg("weather_dir", "../Weather/W5E5")
obs_csv  <- getarg("obs", NA)
isimip   <- getarg("isimip", "../ISIMIP_Sowing/ISIMIP_Sowing_Dates.csv")
year     <- as.integer(getarg("year", "2000"))
wsuffix  <- getarg("wsuffix", "7941")
out_root <- getarg("out", "project")

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))
source(file.path(root, "R", "observations_prep.R"))

registry <- load_crops(file.path(root, "config", "crops.csv"))
coef_ranges <- tryCatch(load_coef_ranges(file.path(root, "data/coefficients/coefficient_ranges.csv")),
                        error = function(e) NULL)

if (!requireNamespace("foreign", quietly = TRUE))
  install.packages("foreign", repos = "https://cloud.r-project.org")
grid <- foreign::read.dbf(shapefile, as.is = TRUE)
gid <- intersect(c("GridID", "grid_id", "ID"), names(grid))[1]
lon <- intersect(c("Long", "Lon", "lon", "X"), names(grid))[1]
lat <- intersect(c("Lat", "lat", "Y"), names(grid))[1]
grid_coords <- data.frame(grid_id = as.character(grid[[gid]]),
                          lon = grid[[lon]], lat = grid[[lat]], stringsAsFactors = FALSE)

sow <- if (file.exists(isimip)) utils::read.csv(isimip, stringsAsFactors = FALSE) else
       data.frame(GridID = character(0), crop = character(0), planting_day = integer(0))

dir.create(out_root, recursive = TRUE, showWarnings = FALSE)
`%||%` <- function(a, b) if (is.null(a) || is.na(a) || !nzchar(as.character(a))) b else a

for (crop in crops) {
  meta <- crop_meta(registry, crop)
  crop_dir <- file.path(out_root, crop)
  dir.create(crop_dir, recursive = TRUE, showWarnings = FALSE)

  # --- which grids for this crop: those with observations, else all ---
  obs_aligned <- NULL
  if (!is.na(obs_csv) && file.exists(obs_csv)) {
    od <- prepare_observations(obs_csv, crop, agg = "mean")
    grids <- od$GridID
    coords <- data.frame(grid_id = od$GridID, lon = od$Lon, lat = od$Lat)
    obs_aligned <- data.frame(TRNO = seq_along(grids), GridID = od$GridID,
                              yield_obs = od$yield_obs, country = od$country)
  } else {
    grids <- grid_coords$grid_id
    coords <- grid_coords
  }

  # --- management tables (crop calendar pre-filled from ISIMIP) ---
  mtab <- crop_management_tables(grids, sow, crop)
  write_management_tables(mtab, crop_dir)

  # --- grid database (defaults; cultivar/soil are placeholders to refine) ---
  tv <- extract_filex(meta$template)
  doy <- mtab$sowing_dates$planting_doy
  doy[doy == -99] <- 152L
  cmap <- setNames(coords$lon, coords$grid_id); cmapy <- setNames(coords$lat, coords$grid_id)
  gdb <- data.frame(
    grid_id = grids, crop = crop,
    cultivar = tv$cultivar, cultivar_name = tv$cultivar_name, soil_id = tv$soil_id,
    weather = paste0(grids, wsuffix),
    plant_date = sprintf("%04d%03d", year, as.integer(doy)),
    irrigation = "rainfed", nitrogen = "none",
    plant_pop = -99, row_spacing = -99, plant_depth = -99,
    lat = cmapy[grids], lon = cmap[grids], elev = -99, stringsAsFactors = FALSE)
  utils::write.csv(gdb, file.path(crop_dir, "grid_database.csv"), row.names = FALSE)

  if (!is.null(obs_aligned))
    utils::write.csv(obs_aligned, file.path(crop_dir, "observations.csv"), row.names = FALSE)

  # --- per-crop calibration config ---
  params <- if (!is.null(coef_ranges) && crop %in% coef_ranges$crop)
    ranges_to_parameters(coef_ranges, crop) else list()
  cfg <- list(
    dssat = list(install_dir = "C:/DSSAT48", executable = "DSCSM048.EXE",
                 module = meta$run_module, batch_crop = toupper(crop)),
    experiment = list(
      filex = paste0("experiments/GRID", toupper(meta$cr), "01.", meta$ext),
      weather_dir = normalizePath(weather_dir, mustWork = FALSE),
      cultivar = list(file = meta$cultivar_file, var_code = tv$cultivar)),
    observations = list(path = "observations.csv", key = "GridID", sim_key = "TNAM"),
    targets = list(list(sim = "HWAM", obs = "yield_obs", weight = 1.0)),
    parameters = params,
    calibration = list(method = "lhs", samples = 200, objective = "rrmse"),
    output = list(work_dir = "runs", history_csv = "history/history.csv",
                  best_json = "history/best.json"))
  if (requireNamespace("yaml", quietly = TRUE))
    writeLines(yaml::as.yaml(cfg), file.path(crop_dir, "config.yaml"))

  cat(sprintf("  %-12s %5d grids -> %s\n", crop, length(grids), crop_dir))
}

# top-level project summary
proj <- list(crops = crops, shapefile = normalizePath(shapefile, mustWork = FALSE),
             weather_dir = normalizePath(weather_dir, mustWork = FALSE),
             weather_suffix = wsuffix, simulation_year = year,
             observations = if (is.na(obs_csv)) "none" else normalizePath(obs_csv, mustWork = FALSE))
if (requireNamespace("yaml", quietly = TRUE))
  writeLines(yaml::as.yaml(proj), file.path(out_root, "project.yaml"))

cat(sprintf("\nProject ready at %s/ (%d crops). Edit the per-crop input CSVs, then\n", out_root, length(crops)))
cat("  Rscript scripts/10_build_filex.R <crop>/grid_database.csv <crop>/experiments config/crops.csv\n")
