# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/31_build_multiyear_filex.R
# =============================================================================
# Generate multi-year (seasonal) FileX for a crop into an output folder, WITHOUT
# running -- so the FileX can be reviewed first. Each treatment (grid) is
# simulated for `nyers` consecutive seasons from `start_year` (e.g. 1979-2019),
# using the multi-year weather file.
#
#   Rscript scripts/31_build_multiyear_filex.R <crop> <grid_database.csv> <out_dir> \
#           [start_year] [nyers] [max_grids]
#
# Example (41 years, 1979-2019):
#   Rscript scripts/31_build_multiyear_filex.R Maize project/Maize/grid_database.csv \
#           ../Outputs/filex/Maize 1979 41

args <- commandArgs(trailingOnly = TRUE)
crop       <- if (length(args) >= 1) args[1] else stop("crop required")
gdb_csv    <- if (length(args) >= 2) args[2] else stop("grid_database.csv required")
out_dir    <- if (length(args) >= 3) args[3] else sprintf("../Outputs/filex/%s", crop)
start_year <- if (length(args) >= 4) as.integer(args[4]) else 1979L
nyers      <- if (length(args) >= 5) as.integer(args[5]) else 41L
max_grids  <- if (length(args) >= 6) as.integer(args[6]) else NA

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))

registry <- load_crops(file.path(root, "config", "crops.csv"))
meta <- crop_meta(registry, crop)

gdb <- utils::read.csv(gdb_csv, stringsAsFactors = FALSE)
if (!is.na(max_grids) && nrow(gdb) > max_grids) gdb <- gdb[seq_len(max_grids), ]

# force the planting YEAR to start_year, keeping each grid's day-of-year
doy <- as.integer(substr(gsub("[^0-9]", "", gdb$plant_date), 5, 7))
doy[is.na(doy) | doy <= 0] <- 152L
gdb$plant_date <- sprintf("%04d%03d", start_year, doy)

info <- build_filex_chunked(meta, gdb, out_dir, chunk = 99,
                            nyers = nyers, start_year = start_year)

cat(sprintf("Generated %d FileX for %s (%d grids, %d seasons %d-%d) -> %s\n",
            length(info), crop, nrow(gdb), nyers, start_year, start_year + nyers - 1L, out_dir))
for (fi in info) cat(sprintf("  %s  (%d treatments)\n", fi$filex, fi$ntrt))
