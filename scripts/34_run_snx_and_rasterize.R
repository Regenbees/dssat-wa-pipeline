# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-17 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/34_run_snx_and_rasterize.R
# =============================================================================
# Run the seasonal (.SNX) simulations for every crop and write a yield raster.
#
# Weather is 1.3 GB, so it is staged ONCE into a shared run directory; each
# crop's .SNX have unique names (GRIDMZ.. / GRIDRI.. / GRIDCS.. / GRIDML.. /
# GRIDSG..) so they can share it. Summary.OUT is moved to Summary_<crop>.OUT
# after each crop.
#
# YIELD COLUMN differs by crop:
#   cereals -> HWAM  (kg dry matter/ha)
#   cassava -> HWAHF (kg FRESH weight/ha) -- cassava has no maturity, is
#              harvested on a reported date, and observed cassava statistics are
#              fresh weight. HWAM/HWAH are dry (~22% of fresh).
#
#   Rscript scripts/34_run_snx_and_rasterize.R [crop1,crop2,...] [max_files]

suppressMessages(library(terra))
args <- commandArgs(trailingOnly = TRUE)
sel  <- if (length(args) >= 1 && nzchar(args[1])) strsplit(args[1], ",")[[1]] else
          c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
maxf <- if (length(args) >= 2) as.integer(args[2]) else NA_integer_   # limit .SNX (testing)

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))

EXE <- "C:/DSSAT48/DSCSM048.EXE"
snx_root <- file.path(repo, "Outputs", "snx")
run_dir  <- file.path(repo, "Outputs", "runs_snx")
ras_dir  <- file.path(repo, "Outputs", "rasters")
dir.create(run_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(ras_dir, recursive = TRUE, showWarnings = FALSE)

YIELD_COL <- c(Maize = "HWAM", Rice = "HWAM", Cassava = "HWAHF",
               PearlMillet = "HWAM", Sorghum = "HWAM")

# ---- stage the shared inputs once -------------------------------------------
wth <- list.files(file.path(repo, "Weather", "W5E5"), pattern = "[.]WTH$", full.names = TRUE)
have <- list.files(run_dir, pattern = "[.]WTH$")
if (length(have) < length(wth)) {
  message(sprintf("staging %d weather files (once) ...", length(wth)))
  file.copy(wth, run_dir, overwrite = FALSE)
}
sol <- file.path(repo, "Soil_DSSAT", "WAF.SOL")
if (file.exists(sol)) file.copy(sol, file.path(run_dir, "WA.SOL"), overwrite = TRUE)

gm <- read_input_csv(file.path(repo, "project", "Maize", "grid_main.csv"))

res <- list()
for (crop in sel) {
  sd <- file.path(snx_root, crop)
  fx <- list.files(sd, pattern = "[.]SNX$", full.names = TRUE)
  if (!length(fx)) { message("skip (no .SNX): ", crop); next }
  if (!is.na(maxf)) fx <- head(fx, maxf)
  file.copy(fx, run_dir, overwrite = TRUE)

  # batch for this crop only
  lines <- c("$BATCH", "", paste0("@FILEX", strrep(" ", 88),
                                  "TRTNO     RP     SQ     OP     CO"))
  ntrt_of <- function(path) {                       # rows in the TREATMENTS block
    ln <- readLines(path, warn = FALSE)
    i <- grep("^\\*TREATMENTS", ln)[1]
    j <- grep("^\\*", ln); j <- j[j > i][1]
    sum(grepl("^\\s*[0-9]+\\s", ln[(i + 2):(j - 1)]))
  }
  for (f in basename(fx)) {
    for (t in seq_len(ntrt_of(file.path(run_dir, f))))
      lines <- c(lines, sprintf("%-89s%7d%7d%7d%7d%7d", f, t, 1L, 0L, 0L, 0L))
  }
  writeLines(lines, file.path(run_dir, "DSSBatch.v48"))

  t0 <- Sys.time()
  old <- setwd(run_dir); unlink(list.files(".", pattern = "[.]OUT$"))
  system2(EXE, c("N", "DSSBatch.v48"), stdout = FALSE, stderr = FALSE)
  setwd(old)
  mins <- round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 1)

  s <- tryCatch(read_summary(run_dir), error = function(e) NULL)
  if (is.null(s)) { message(sprintf("%-12s FAILED (no Summary.OUT)", crop)); next }
  file.rename(file.path(run_dir, "Summary.OUT"),
              file.path(run_dir, sprintf("Summary_%s.OUT", crop)))

  yc <- YIELD_COL[[crop]]
  tn <- names(s)[startsWith(names(s), "TNAM")][1]
  s$grid <- trimws(s[[tn]]); s$y <- suppressWarnings(as.numeric(s[[yc]]))
  s <- s[is.finite(s$y) & s$y >= 0, ]
  agg <- aggregate(y ~ grid, s, mean)                       # mean over the 41 seasons
  agg$lon <- gm$lon[match(agg$grid, gm$grid_id)]
  agg$lat <- gm$lat[match(agg$grid, gm$grid_id)]
  agg <- agg[is.finite(agg$lon), ]

  tif <- file.path(ras_dir, sprintf("%s_yield_%s_1979-2019_mean.tif", crop, yc))
  write_yield_raster(data.frame(lon = agg$lon, lat = agg$lat, sim = agg$y), tif,
                     varname = sprintf("%s_%s", crop, yc))
  utils::write.csv(agg[, c("grid", "lon", "lat", "y")],
                   file.path(ras_dir, sprintf("%s_yield_by_grid.csv", crop)), row.names = FALSE)

  message(sprintf("%-12s %5.1f min | %6d season-runs | %4d grids | %-5s mean %5.0f (%.0f-%.0f) kg/ha -> %s",
                  crop, mins, nrow(s), nrow(agg), yc, mean(agg$y), min(agg$y), max(agg$y), basename(tif)))
  res[[crop]] <- data.frame(crop = crop, minutes = mins, runs = nrow(s), grids = nrow(agg),
                            yield_col = yc, mean = round(mean(agg$y)),
                            min = round(min(agg$y)), max = round(max(agg$y)),
                            raster = basename(tif), stringsAsFactors = FALSE)
}
out <- do.call(rbind, res)
if (!is.null(out)) { cat("\n=== simulated + rasterised ===\n"); print(out, row.names = FALSE)
  utils::write.csv(out, file.path(ras_dir, "_run_summary.csv"), row.names = FALSE) }
