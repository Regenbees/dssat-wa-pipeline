# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-14 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/25_apply_isimip_histsoc_fertilizer.R
# =============================================================================
# Apply ISIMIP histsoc N fertilizer (LUH2 NetCDF) to the per-grid fertilizer
# inputs. N per grid = MEDIAN over 1979-2014 of the crop's LUH2 crop-functional-
# type (CFT) rate, from n-fertilizer-5crops_histsoc_annual_1850_2014.nc.
#
# Crop -> CFT:  Maize/Sorghum/PearlMillet = c4ann ; Rice = c3ann ;
#               Cassava = c3ann (treated as ANNUAL, per user).
#
# DSSAT note: FAMN holds ELEMENTAL N (kg N/ha); FMCD=FE005 tells DSSAT the
# material is urea (DSSAT converts internally). The urea product mass
# (kg urea/ha = N / 0.46) is written to the audit for reporting only -- it is
# NOT put into FAMN. Single basal application at planting; P/K left unset.
#
#   Rscript scripts/25_apply_isimip_histsoc_fertilizer.R [n_grids]

suppressMessages(library(terra))
args <- commandArgs(trailingOnly = TRUE)
n_grids <- if (length(args) >= 1) as.integer(args[1]) else 8L

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
repo <- normalizePath(file.path(root, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))

proj <- file.path(repo, "project")
ncf  <- file.path(repo, "fertlizer", "n-fertilizer-5crops_histsoc_annual_1850_2014.nc")
ndir <- file.path(repo, "04. CLIMAKID-WA (Agri Data)-20260707T095245Z-3-001",
                  "04. CLIMAKID-WA (Agri Data)",
                  "Crop Details_ Mask, Area, Irrigation, Nitrogen")

CROP_CFT <- c(Maize = "fertl_c4ann", Sorghum = "fertl_c4ann", PearlMillet = "fertl_c4ann",
              Rice = "fertl_c3ann", Cassava = "fertl_c3ann")   # cassava = annual
AREA_PFX <- c(Maize = "MAIZE", Rice = "RICE", Cassava = "CASSAVA",
              PearlMillet = "PMILL", Sorghum = "SORGH")
UREA_N <- 0.46                 # urea is 46% N
Y0 <- 1979; Y1 <- 2014         # median window (file ends 2014)
FMCD <- "FE005"; FACD <- "AP002"; FDEP <- 10; FDAP <- 0

# layers for 1850..2014 -> index = year-1849
lyr <- (Y0:Y1) - 1849

gm0 <- utils::read.csv(file.path(proj, "Maize", "grid_main.csv"), stringsAsFactors = FALSE)
coords <- data.frame(grid_id = gm0$grid_id, lon = gm0$lon, lat = gm0$lat, stringsAsFactors = FALSE)
sow <- utils::read.csv(file.path(repo, "ISIMIP_Sowing", "ISIMIP_Sowing_Dates.csv"),
                       stringsAsFactors = FALSE)

# 8 highest total-cropland grids (same selection as before)
area <- rep(0, nrow(coords))
for (pfx in AREA_PFX) { a <- terra::extract(rast(file.path(ndir, paste0(pfx, "_Area_05p.tif"))),
  coords[, c("lon", "lat")])[, 2]; a[!is.finite(a)] <- 0; area <- area + a }
top <- coords[order(-area)[seq_len(n_grids)], ]
top$country <- sow$Country[match(top$grid_id, sow$GridID)]
message("Grids: ", paste(top$grid_id, collapse = ", "))

# median N per crop over 1979-2014
Nmed <- list()
for (nm in names(CROP_CFT)) {
  r <- rast(ncf, subds = CROP_CFT[[nm]])[[lyr]]
  m <- terra::extract(r, top[, c("lon", "lat")])[, -1]
  Nmed[[nm]] <- apply(as.matrix(m), 1, stats::median, na.rm = TRUE)
}

audit <- list()
for (nm in names(CROP_CFT)) {
  cd <- file.path(proj, nm)
  fert <- utils::read.csv(file.path(cd, "fertilizer.csv"), stringsAsFactors = FALSE, check.names = FALSE)
  sc <- utils::read.csv(file.path(cd, "simulation_controls.csv"), stringsAsFactors = FALSE, check.names = FALSE)
  for (cc in c("app1_FMCD", "app1_FACD")) fert[[cc]] <- as.character(fert[[cc]])
  applied <- 0L
  for (i in seq_len(nrow(top))) {
    g <- top$grid_id[i]; N <- round(Nmed[[nm]][i], 1); urea <- round(N / UREA_N, 1)
    ri <- which(fert$grid_id == g); si <- which(sc$grid_id == g)
    ok <- length(ri) && is.finite(N) && N > 0
    if (ok) {
      fert$app1_FDAP[ri] <- FDAP; fert$app1_FAMN[ri] <- N          # ELEMENTAL N
      fert$app1_FMCD[ri] <- FMCD; fert$app1_FACD[ri] <- FACD; fert$app1_FDEP[ri] <- FDEP
      if (length(si)) { sc$NITRO[si] <- "Y"; sc$FERTI[si] <- "R" }
      applied <- applied + 1L
    }
    audit[[length(audit) + 1L]] <- data.frame(crop = nm, cft = CROP_CFT[[nm]],
      grid_id = g, country = top$country[i], N_kg_ha = ifelse(is.finite(N), N, NA),
      urea_kg_ha = ifelse(is.finite(N), urea, NA), applied = ok, stringsAsFactors = FALSE)
  }
  utils::write.csv(fert, file.path(cd, "fertilizer.csv"), row.names = FALSE)
  utils::write.csv(sc, file.path(cd, "simulation_controls.csv"), row.names = FALSE)
  message(sprintf("  %-12s N applied on %d/%d grids", nm, applied, nrow(top)))
}
aud <- do.call(rbind, audit)
outf <- file.path(proj, "_isimip_histsoc_fertilizer_applied.csv")
utils::write.csv(aud, outf, row.names = FALSE)
cat("\n=== ISIMIP histsoc median 1979-2014 N -> urea (FAMN = N, material = urea) ===\n")
print(aud[aud$applied, c("crop", "grid_id", "country", "N_kg_ha", "urea_kg_ha")], row.names = FALSE)
cat("\nAudit ->", outf, "\n")
