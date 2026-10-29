# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-19 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/40_build_validation_lookups.R
# =============================================================================
# Build the two lookups the validation needs, once, so every calibration run
# reuses them:
#
#  1. grid -> SUBNATIONAL REGION (admin-1, NAME_1) by point-in-polygon against
#     shp/westafrica.shp (16 countries, 181 admin-1 units, 1644 admin-2).
#
#  2. DE-DUPLICATED observed yields. The observed file holds up to FOUR records
#     for the same GridID x Year from three sources that disagree badly
#     (KAGO 2017 maize: MAPSPAM 916, Country_level 1476 and 583, harvst_stat
#     2900 kg/ha). Left as-is, a duplicated grid-year is silently weighted 2-4x
#     in every metric and "observed" is ambiguous. One record per GridID x Year
#     is kept, by source priority:
#         harvst_stat   - harvest survey statistics (most direct observation)
#         Country_level - official national statistics, disaggregated
#         MAPSPAM       - gridded allocation MODEL output (itself modelled)
#
#   Rscript scripts/40_build_validation_lookups.R [source_priority_csv]

suppressMessages(library(sf))
args <- commandArgs(trailingOnly = TRUE)
PRIORITY <- if (length(args) >= 1 && nzchar(args[1])) strsplit(args[1], ",")[[1]] else
              c("harvst_stat", "Country_level", "MAPSPAM")

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))
out_dir <- file.path(repo, "Outputs", "calibration"); dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# ---- 1. grid -> admin-1 ------------------------------------------------------
gm <- read_input_csv(file.path(repo, "project", "Maize", "grid_main.csv"))
adm <- ie_read_polys(file.path(repo, "shp", "westafrica.shp"))
a1 <- ie_admin_assign(gm, adm, "NAME_1")
a0 <- ie_admin_assign(gm, adm, "COUNTRY")
lk <- data.frame(GridID = gm$grid_id, lon = gm$lon, lat = gm$lat,
                 country_shp = a0$admin, region = a1$admin, stringsAsFactors = FALSE)
# grids whose centre falls outside every polygon (coastal cells) take their
# nearest assigned neighbour, so no grid is dropped from the regional summary
miss <- which(is.na(lk$region))
have <- which(!is.na(lk$region))
for (i in miss) {
  d <- (lk$lon[have] - lk$lon[i])^2 + (lk$lat[have] - lk$lat[i])^2
  j <- have[which.min(d)]
  lk$region[i] <- lk$region[j]; lk$country_shp[i] <- lk$country_shp[j]
}
utils::write.csv(lk, file.path(out_dir, "grid_admin_lookup.csv"), row.names = FALSE)
message(sprintf("grid -> admin: %d grids | %d countries | %d admin-1 regions (%d nearest-filled)",
                nrow(lk), length(unique(lk$country_shp)), length(unique(lk$region)), length(miss)))

# ---- 2. de-duplicated observations ------------------------------------------
obs <- utils::read.csv(file.path(repo, "Obs_data", "Combined_Country_harvst_spam_WA.csv"),
                       stringsAsFactors = FALSE)
obs <- obs[is.finite(obs$yield), ]
obs$.rank <- match(obs$Source, PRIORITY)
obs$.rank[is.na(obs$.rank)] <- length(PRIORITY) + 1L
key <- paste(obs$GridID, obs$Year, obs$Crop, sep = "\r")
o <- obs[order(key, obs$.rank), ]
ded <- o[!duplicated(paste(o$GridID, o$Year, o$Crop, sep = "\r")), ]
ded$.rank <- NULL
utils::write.csv(ded, file.path(out_dir, "observations_dedup.csv"), row.names = FALSE)

cat("\n=== de-duplication (source priority:", paste(PRIORITY, collapse = " > "), ") ===\n")
tab <- do.call(rbind, lapply(sort(unique(obs$Crop)), function(cr) {
  a <- obs[obs$Crop == cr, ]; b <- ded[ded$Crop == cr, ]
  data.frame(crop = cr, raw = nrow(a), kept = nrow(b), dropped = nrow(a) - nrow(b),
             pct_dropped = round(100 * (nrow(a) - nrow(b)) / max(1, nrow(a)), 1),
             stringsAsFactors = FALSE) }))
print(tab, row.names = FALSE)
cat("\nkept by source:\n"); print(table(ded$Source))
cat("\n-> ", file.path(out_dir, "grid_admin_lookup.csv"), "\n-> ",
    file.path(out_dir, "observations_dedup.csv"), "\n")
