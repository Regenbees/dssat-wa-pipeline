# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/13_build_grid_db_from_obs.R
# =============================================================================
# Build a per-crop grid database + aligned observations from the observed-yield
# table, ready to generate FileX (scripts/10) and validate against.
#
#   Rscript scripts/13_build_grid_db_from_obs.R <crop> <year> \
#           [obs_csv] [source] [out_dir] [plant_doy]
#
# crop  : registry crop name (Rice|Maize|Sorghum|PearlMillet|Cassava)
# year  : simulation year to plant/simulate (weather file must cover it)
# source: harvst_stat | MAPSPAM | Country_level | all   (default all)
#
# Writes:
#   data/grid/<crop>_griddb.csv          -> feed to scripts/10_build_filex.R
#   data/observations/<crop>_obs.csv     -> validation target (join by TRNO)
#
# NOTE: cultivar & soil default to the crop template (single value) as
# PLACEHOLDERS -- replace with per-grid values when available. WSTA=GridID, so
# per-grid weather files <GridID><YYNN>.WTH must exist in the DSSAT Weather dir.

args <- commandArgs(trailingOnly = TRUE)
crop    <- if (length(args) >= 1) args[1] else stop("crop required")
year    <- if (length(args) >= 2) as.integer(args[2]) else stop("year required")
obs_csv <- if (length(args) >= 3) args[3] else "../Obs_data/Combined_Country_harvst_spam_WA.csv"
source  <- if (length(args) >= 4 && args[4] != "all") strsplit(args[4], ",")[[1]] else NULL
out_dir <- if (length(args) >= 5) args[5] else "data"
doy     <- if (length(args) >= 6) as.integer(args[6]) else NULL
wsuffix <- if (length(args) >= 7) args[7] else "7941"

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))
source(file.path(root, "R", "observations_prep.R"))
source(file.path(root, "R", "grid_database_build.R"))

registry <- load_crops(file.path(root, "config", "crops.csv"))
meta <- crop_meta(registry, crop)

obs_df <- prepare_observations(obs_csv, crop, source = source, agg = "mean")
res <- grid_db_from_observations(obs_df, crop, meta, year = year, plant_doy = doy,
                                 weather_suffix = wsuffix)

db_path  <- file.path(out_dir, "grid", sprintf("%s_griddb.csv", crop))
obs_path <- file.path(out_dir, "observations", sprintf("%s_obs.csv", crop))
dir.create(dirname(db_path), recursive = TRUE, showWarnings = FALSE)
dir.create(dirname(obs_path), recursive = TRUE, showWarnings = FALSE)
utils::write.csv(res$db, db_path, row.names = FALSE)
utils::write.csv(res$obs, obs_path, row.names = FALSE)

cat(sprintf("Crop %s, year %d: %d grid cells\n", crop, year, nrow(res$db)))
cat(sprintf("  cultivar (default) : %s\n", res$db$cultivar[1]))
cat(sprintf("  soil (default)     : %s\n", res$db$soil_id[1]))
cat(sprintf("  planting date      : %s (DOY %s)\n", res$db$plant_date[1],
            sub("^[0-9]{4}", "", res$db$plant_date[1])))
cat(sprintf("  WSTA               : GridID -> <GridID>%02d??.WTH expected\n", year %% 100))
cat("Grid database  :", db_path, "\n")
cat("Observations   :", obs_path, "\n")
cat("\nNext: Rscript scripts/10_build_filex.R", db_path, "experiments config/crops.csv\n")
