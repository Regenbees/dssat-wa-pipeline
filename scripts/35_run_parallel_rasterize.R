# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-17 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/35_run_parallel_rasterize.R
# =============================================================================
# Run every crop's seasonal (.SNX) simulations IN PARALLEL and write yield
# rasters. One DSSAT process per chunk, each in its own working directory
# (DSSAT writes its .OUT files to the cwd, so concurrent runs must not share one).
#
# Timing: a 99-grid x 41-year chunk takes ~65 s (with the daily outputs off).
# 120 chunks / W workers -> ~65*120/W seconds.
#
# YIELD COLUMN differs by crop:
#   cereals -> HWAM  (kg dry matter/ha)
#   cassava -> HWAHF (kg FRESH weight/ha): cassava has no maturity, is harvested
#              on a reported date, and observed cassava stats are fresh weight.
#
#   Rscript scripts/35_run_parallel_rasterize.R [workers] [crops] [max_chunks]

suppressMessages({library(terra); library(parallel)})
args <- commandArgs(trailingOnly = TRUE)
W    <- if (length(args) >= 1) as.integer(args[1]) else max(1L, parallel::detectCores() - 4L)
sel  <- if (length(args) >= 2 && nzchar(args[2])) strsplit(args[2], ",")[[1]] else
          c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
maxc <- if (length(args) >= 3) as.integer(args[3]) else NA_integer_

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))

EXE <- "C:/DSSAT48/DSCSM048.EXE"
snx_root <- file.path(repo, "Outputs", "snx")
work     <- file.path(repo, "Outputs", "runs_par")
ras_dir  <- file.path(repo, "Outputs", "rasters")
wdir     <- file.path(repo, "Weather", "W5E5")
sol      <- file.path(repo, "Soil_DSSAT", "WAF.SOL")
dir.create(work, recursive = TRUE, showWarnings = FALSE)
dir.create(ras_dir, recursive = TRUE, showWarnings = FALSE)

YIELD_COL <- c(Maize = "HWAM", Rice = "HWAM", Cassava = "HWAHF",
               PearlMillet = "HWAM", Sorghum = "HWAM")

# ---- job list: one per (crop, .SNX chunk) -----------------------------------
jobs <- list()
for (crop in sel) {
  fx <- list.files(file.path(snx_root, crop), pattern = "[.]SNX$", full.names = TRUE)
  if (!is.na(maxc)) fx <- head(fx, maxc)
  for (f in fx) jobs[[length(jobs) + 1L]] <- list(crop = crop, snx = f)
}
message(sprintf("%d jobs (%d crops) on %d workers -- ~%.0f min",
                length(jobs), length(sel), W, 65 * length(jobs) / W / 60))

run_one <- function(j) {
  base <- tools::file_path_sans_ext(basename(j$snx))
  d <- file.path(work, paste0(j$crop, "_", base))
  dir.create(d, recursive = TRUE, showWarnings = FALSE)
  unlink(list.files(d, full.names = TRUE))
  file.copy(j$snx, d); if (file.exists(sol)) file.copy(sol, file.path(d, "WA.SOL"))
  ln <- readLines(j$snx, warn = FALSE)
  # weather stations this chunk needs
  i <- grep("@L ID_FIELD", ln)[1]; k <- grep("^@L", ln); k <- k[k > i][1]
  ws <- unique(na.omit(vapply(strsplit(trimws(ln[(i + 1):(k - 1)]), "\\s+"),
                              function(x) if (length(x) >= 3) x[3] else NA_character_, "")))
  file.copy(file.path(wdir, paste0(ws, ".WTH")), d)
  # treatments
  it <- grep("^\\*TREATMENTS", ln)[1]; jt <- grep("^\\*", ln); jt <- jt[jt > it][1]
  ntrt <- sum(grepl("^\\s*[0-9]+\\s", ln[(it + 2):(jt - 1)]))
  bl <- c("$BATCH", "", paste0("@FILEX", strrep(" ", 88), "TRTNO     RP     SQ     OP     CO"))
  for (t in seq_len(ntrt))
    bl <- c(bl, sprintf("%-89s%7d%7d%7d%7d%7d", basename(j$snx), t, 1L, 0L, 0L, 0L))
  writeLines(bl, file.path(d, "DSSBatch.v48"))
  old <- setwd(d); on.exit(setwd(old), add = TRUE)
  system2(EXE, c("N", "DSSBatch.v48"), stdout = FALSE, stderr = FALSE)
  s <- file.path(d, "Summary.OUT")
  if (!file.exists(s)) return(NULL)
  # keep ONLY Summary.OUT in this chunk dir (read_summary() reads a directory);
  # drop the staged weather + other outputs to free disk
  unlink(setdiff(list.files(d, full.names = TRUE), s), recursive = TRUE)
  d
}

t0 <- Sys.time()
cl <- makeCluster(W)
clusterExport(cl, c("work", "sol", "wdir", "EXE", "run_one"), envir = environment())
outs <- parLapplyLB(cl, jobs, function(j) tryCatch(run_one(j), error = function(e) NULL))
stopCluster(cl)
message(sprintf("all runs done in %.1f min", as.numeric(difftime(Sys.time(), t0, units = "mins"))))

# ---- aggregate + rasterise ---------------------------------------------------
gm <- read_input_csv(file.path(repo, "project", "Maize", "grid_main.csv"))
res <- list()
for (crop in sel) {
  ds <- list.dirs(work, recursive = FALSE)
  ds <- ds[grepl(sprintf("/%s_GRID", crop), ds) & file.exists(file.path(ds, "Summary.OUT"))]
  if (!length(ds)) { message("no output for ", crop); next }
  s <- do.call(rbind, lapply(ds, function(f) {
    x <- tryCatch(read_summary(f), error = function(e) NULL)
    if (is.null(x)) return(NULL)
    tn <- names(x)[startsWith(names(x), "TNAM")][1]
    yc <- YIELD_COL[[crop]]
    data.frame(grid = trimws(x[[tn]]), y = suppressWarnings(as.numeric(x[[yc]])),
               stringsAsFactors = FALSE) }))
  s <- s[is.finite(s$y) & s$y >= 0, ]
  agg <- aggregate(y ~ grid, s, mean)
  agg$lon <- gm$lon[match(agg$grid, gm$grid_id)]
  agg$lat <- gm$lat[match(agg$grid, gm$grid_id)]
  agg <- agg[is.finite(agg$lon), ]
  yc <- YIELD_COL[[crop]]
  tif <- file.path(ras_dir, sprintf("%s_yield_%s_1979-2019_mean.tif", crop, yc))
  write_yield_raster(data.frame(lon = agg$lon, lat = agg$lat, sim = agg$y), tif,
                     varname = sprintf("%s_%s", crop, yc))
  utils::write.csv(agg[, c("grid", "lon", "lat", "y")],
                   file.path(ras_dir, sprintf("%s_yield_by_grid.csv", crop)), row.names = FALSE)
  res[[crop]] <- data.frame(crop = crop, season_runs = nrow(s), grids = nrow(agg),
    yield_col = yc, mean = round(mean(agg$y)), min = round(min(agg$y)),
    max = round(max(agg$y)), raster = basename(tif), stringsAsFactors = FALSE)
  message(sprintf("%-12s %6d runs | %4d grids | %-5s mean %5.0f kg/ha -> %s",
                  crop, nrow(s), nrow(agg), yc, mean(agg$y), basename(tif)))
}
out <- do.call(rbind, res)
if (!is.null(out)) { cat("\n=== simulated + rasterised ===\n"); print(out, row.names = FALSE)
  utils::write.csv(out, file.path(ras_dir, "_run_summary.csv"), row.names = FALSE) }
