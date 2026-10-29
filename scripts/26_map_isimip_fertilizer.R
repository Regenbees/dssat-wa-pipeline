# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-14 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/26_map_isimip_fertilizer.R
# =============================================================================
# Map the ISIMIP histsoc N-fertilizer NetCDF over West Africa: median 1979-2014
# N (kg N/ha) for each LUH2 crop functional type used by the project's crops.
# Saves one PNG per CFT + a combined panel, with admin boundaries and the 8
# fertilised grids marked. Run:  Rscript scripts/26_map_isimip_fertilizer.R

suppressMessages(library(terra))
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))

ncf <- file.path(repo, "fertlizer", "n-fertilizer-5crops_histsoc_annual_1850_2014.nc")
outdir <- file.path(repo, "fertlizer", "maps"); dir.create(outdir, showWarnings = FALSE)
adm <- tryCatch(vect(file.path(repo, "shp", "westafrica.shp")), error = function(e) NULL)

# CFT -> which project crops use it (for the title)
CFT <- c(fertl_c4ann = "C4 annual  (Maize / Sorghum / Pearl Millet)",
         fertl_c3ann = "C3 annual  (Rice / Cassava)",
         fertl_c3per = "C3 perennial  (reference)")
Y0 <- 1979; Y1 <- 2014; lyr <- (Y0:Y1) - 1849
ext_wa <- ext(-18, 16.5, 3, 20)                       # West Africa window

# the 8 fertilised grids
g8 <- c("NSZX","GGLG","AHQH","DZWE","AZTW","JDZR","BHIC","FLAS")
gm <- utils::read.csv(file.path(repo, "project", "Maize", "grid_main.csv"))
pts <- vect(gm[gm$grid_id %in% g8, c("lon","lat")], geom = c("lon","lat"), crs = "EPSG:4326")

med <- list()
for (v in names(CFT)) {
  r <- crop(rast(ncf, subds = v)[[lyr]], ext_wa)
  med[[v]] <- app(r, fun = function(x) median(x, na.rm = TRUE))
}
rng <- range(unlist(lapply(med, function(r) values(r))), na.rm = TRUE)
message(sprintf("N range over WA: %.1f - %.1f kg N/ha", rng[1], rng[2]))
brks <- seq(0, ceiling(rng[2]), length.out = 11)
cols <- hcl.colors(length(brks) - 1, "YlOrRd", rev = TRUE)

one_map <- function(r, title, file) {
  png(file, width = 1100, height = 900, res = 130)
  plot(r, col = cols, breaks = brks, main = title,
       plg = list(title = "kg N/ha"), mar = c(2, 2, 3, 4))
  if (!is.null(adm)) plot(adm, add = TRUE, border = "grey35", lwd = 0.4)
  plot(pts, add = TRUE, pch = 21, bg = "cyan", col = "black", cex = 1.4)
  dev.off()
}
for (v in names(CFT)) {
  f <- file.path(outdir, paste0("Nfert_", sub("fertl_", "", v), "_median1979-2014.png"))
  one_map(med[[v]], paste0("ISIMIP histsoc N (median 1979-2014)\n", CFT[[v]]), f)
  message("  + ", f)
}
# combined panel
png(file.path(outdir, "Nfert_ALL_median1979-2014.png"), width = 1700, height = 620, res = 120)
par(mfrow = c(1, 3))
for (v in names(CFT)) {
  plot(med[[v]], col = cols, breaks = brks, main = CFT[[v]], plg = list(title = "kg N/ha"))
  if (!is.null(adm)) plot(adm, add = TRUE, border = "grey35", lwd = 0.4)
  plot(pts, add = TRUE, pch = 21, bg = "cyan", col = "black", cex = 1.2)
}
dev.off()
message("Maps -> ", outdir)
