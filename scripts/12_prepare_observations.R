# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/12_prepare_observations.R
# =============================================================================
# Build a GridID-keyed observed-yield file for one crop from the combined
# West-Africa yield table, ready to validate/calibrate against.
#
#   Rscript scripts/12_prepare_observations.R <crop> [obs_csv] [out_csv] \
#           [source] [year_from] [year_to] [agg]
#
# crop   : registry crop name (Rice|Maize|Sorghum|PearlMillet|Cassava)
# source : harvst_stat | MAPSPAM | Country_level | all  (default all)
# agg    : mean | median | none  (none = one row per GridID x year)
#
# Example:
#   Rscript scripts/12_prepare_observations.R Maize \
#       ../Obs_data/Combined_Country_harvst_spam_WA.csv \
#       data/observations/Maize_obs.csv MAPSPAM 2000 2010 mean

args <- commandArgs(trailingOnly = TRUE)
crop     <- if (length(args) >= 1) args[1] else stop("crop required")
obs_csv  <- if (length(args) >= 2) args[2] else "../Obs_data/Combined_Country_harvst_spam_WA.csv"
out_csv  <- if (length(args) >= 3) args[3] else sprintf("data/observations/%s_obs.csv", crop)
source   <- if (length(args) >= 4 && args[4] != "all") strsplit(args[4], ",")[[1]] else NULL
yr_from  <- if (length(args) >= 5) as.integer(args[5]) else NA
yr_to    <- if (length(args) >= 6) as.integer(args[6]) else NA
agg      <- if (length(args) >= 7) args[7] else "mean"
years    <- if (!is.na(yr_from) && !is.na(yr_to)) c(yr_from, yr_to) else NULL

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
source(file.path(root, "R", "observations_prep.R"))

obs <- prepare_observations(obs_csv, crop, source = source, years = years, agg = agg)

dir.create(dirname(out_csv), recursive = TRUE, showWarnings = FALSE)
utils::write.csv(obs, out_csv, row.names = FALSE)

cat(sprintf("Crop %s: %d grid cells with observed yield (agg=%s%s%s)\n",
            crop, length(unique(obs$GridID)), agg,
            if (!is.null(source)) paste0(", source=", paste(source, collapse = "+")) else "",
            if (!is.null(years)) paste0(", years=", years[1], "-", years[2]) else ""))
cat(sprintf("yield_obs range: %.0f - %.0f kg/ha (mean %.0f)\n",
            min(obs$yield_obs), max(obs$yield_obs), mean(obs$yield_obs)))
cat("Written to:", out_csv, "\n")
