# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-14 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/24_apply_isimip_fertilizer.R
# =============================================================================
# Apply ISIMIP / GGCMI Phase 3 nitrogen application rates to the per-grid
# fertilizer inputs. N comes from the ISIMIP <CROP>_NRATE_05p.tif maps (kg N/ha);
# grids are the N highest total-cropland cells (from the <CROP>_Area_05p.tif maps).
#
# For each chosen grid the crop's mapped N is written as a SINGLE application at
# planting (urea, broadcast + incorporated), and NITRO/FERTI are switched on in
# simulation_controls. Phosphorus/potassium are left unset (ISIMIP prescribes N
# only; P assumed non-limiting). N == 0 or missing (crop not grown there) is
# skipped. Writes an audit CSV of everything applied.
#
#   Rscript scripts/24_apply_isimip_fertilizer.R [n_grids]

suppressMessages(library(terra))
args <- commandArgs(trailingOnly = TRUE)
n_grids <- if (length(args) >= 1) as.integer(args[1]) else 8L

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))   # dssat-autocal
repo <- normalizePath(file.path(root, ".."))       # PIK_Crop_Modeling
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))

proj  <- file.path(repo, "project")
ndir  <- file.path(repo, "04. CLIMAKID-WA (Agri Data)-20260707T095245Z-3-001",
                   "04. CLIMAKID-WA (Agri Data)",
                   "Crop Details_ Mask, Area, Irrigation, Nitrogen")
# project crop -> ISIMIP raster prefix
CROP_RAS <- c(Maize = "MAIZE", Rice = "RICE", Cassava = "CASSAVA",
              PearlMillet = "PMILL", Sorghum = "SORGH")

# application assumptions (DSSAT codes)
FMCD <- "FE005"   # urea
FACD <- "AP002"   # broadcast, incorporated
FDEP <- 10        # incorporation depth (cm)
FDAP <- 0         # days after planting (at planting)

# ---- 0. make sure every crop has a project folder (generate Sorghum if new) --
gm0 <- utils::read.csv(file.path(proj, "Maize", "grid_main.csv"), stringsAsFactors = FALSE)
coords <- data.frame(grid_id = gm0$grid_id, lon = gm0$lon, lat = gm0$lat,
                     stringsAsFactors = FALSE)
sow <- utils::read.csv(file.path(repo, "ISIMIP_Sowing", "ISIMIP_Sowing_Dates.csv"),
                       stringsAsFactors = FALSE)
registry <- load_crops(file.path(root, "config", "crops.csv"))
ranges <- tryCatch(utils::read.csv(file.path(root, "data/coefficients/coefficient_ranges_default.csv"),
                                   stringsAsFactors = FALSE), error = function(e) NULL)
cults  <- tryCatch(utils::read.csv(file.path(root, "data/coefficients/cultivars.csv"),
                                   stringsAsFactors = FALSE), error = function(e) NULL)

for (nm in names(CROP_RAS)) {
  cd <- file.path(proj, nm)
  if (dir.exists(cd)) next
  message("Generating missing crop inputs: ", nm)
  meta <- crop_meta(registry, nm)
  isimip_df <- data.frame(GridID = sow$GridID, crop = sow$crop,
                          planting_day = sow$planting_day, stringsAsFactors = FALSE)
  generate_crop_inputs(nm, meta, coords$grid_id, coords, cd,
    opts = list(dssat_dir = "C:/DSSAT48", isimip_df = isimip_df,
                dem_path = file.path(root, "data/dem/elevation.tif"),
                ranges_default = ranges, cultivars_long = cults,
                wsuffix = "7941", start_year = 1979, end_year = 2019,
                sim_type = "seasonal"))
}

# ---- 1. pick the N highest total-cropland grids -----------------------------
area <- rep(0, nrow(coords))
for (pfx in CROP_RAS) {
  a <- terra::extract(rast(file.path(ndir, paste0(pfx, "_Area_05p.tif"))),
                      coords[, c("lon", "lat")])[, 2]
  a[!is.finite(a)] <- 0; area <- area + a
}
top <- coords[order(-area)[seq_len(n_grids)], ]
top$country <- sow$Country[match(top$grid_id, sow$GridID)]
message(sprintf("Selected %d highest-cropland grids: %s",
                n_grids, paste(top$grid_id, collapse = ", ")))

# ---- 2. write each crop's N onto those grids --------------------------------
audit <- list()
for (nm in names(CROP_RAS)) {
  cd <- file.path(proj, nm)
  fert <- utils::read.csv(file.path(cd, "fertilizer.csv"), stringsAsFactors = FALSE,
                          check.names = FALSE)
  sc <- utils::read.csv(file.path(cd, "simulation_controls.csv"), stringsAsFactors = FALSE,
                        check.names = FALSE)
  # code columns must hold text
  for (cc in c("app1_FMCD", "app1_FACD")) fert[[cc]] <- as.character(fert[[cc]])
  Nvals <- terra::extract(rast(file.path(ndir, paste0(CROP_RAS[[nm]], "_NRATE_05p.tif"))),
                          top[, c("lon", "lat")])[, 2]
  applied <- 0L
  for (i in seq_len(nrow(top))) {
    g <- top$grid_id[i]; N <- round(Nvals[i], 1)
    ri <- which(fert$grid_id == g); si <- which(sc$grid_id == g)
    if (!length(ri) || !is.finite(N) || N <= 0) {
      audit[[length(audit) + 1L]] <- data.frame(crop = nm, grid_id = g,
        country = top$country[i], N_kg_ha = if (is.finite(N)) N else NA,
        applied = FALSE, stringsAsFactors = FALSE)
      next
    }
    fert$app1_FDAP[ri] <- FDAP; fert$app1_FAMN[ri] <- N
    fert$app1_FMCD[ri] <- FMCD; fert$app1_FACD[ri] <- FACD; fert$app1_FDEP[ri] <- FDEP
    if (length(si)) { sc$NITRO[si] <- "Y"; sc$FERTI[si] <- "R" }
    applied <- applied + 1L
    audit[[length(audit) + 1L]] <- data.frame(crop = nm, grid_id = g,
      country = top$country[i], N_kg_ha = N, applied = TRUE, stringsAsFactors = FALSE)
  }
  utils::write.csv(fert, file.path(cd, "fertilizer.csv"), row.names = FALSE)
  utils::write.csv(sc, file.path(cd, "simulation_controls.csv"), row.names = FALSE)
  message(sprintf("  %-12s N applied on %d/%d grids", nm, applied, nrow(top)))
}

aud <- do.call(rbind, audit)
outf <- file.path(proj, "_isimip_fertilizer_applied.csv")
utils::write.csv(aud, outf, row.names = FALSE)
cat("\n=== ISIMIP N applied (kg N/ha, urea at planting) ===\n")
print(aud[aud$applied, c("crop", "grid_id", "country", "N_kg_ha")], row.names = FALSE)
cat("\nAudit ->", outf, "\n")
