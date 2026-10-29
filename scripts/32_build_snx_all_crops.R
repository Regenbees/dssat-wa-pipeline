# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-17 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/32_build_snx_all_crops.R
# =============================================================================
# Build seasonal-analysis FileX (.SNX) for every crop, from the per-grid input
# CSVs (which carry the combined ISIMIP + World Bank sowing dates and windows).
#
#   Planting:  AUTOMATIC for the cereals -- PLANT=F, i.e. plant when the soil
#              conditions are met inside the grid's sowing window, forced on the
#              last day if they never are.
#              CASSAVA is the exception: PLANT=R (reported date) + a reported
#              harvest ~12 months on. The MANIHOT-Cassava model records NO yield
#              under automatic planting (verified 0/25 vs 25/25).
#   .SNX:      same FileX layout; "SN" in EXP.DETAILS (crop comes from CULTIVARS
#              CR); run with   DSCSM048.EXE N DSSBatch.v48   (no model code).
#
#   Rscript scripts/32_build_snx_all_crops.R [start_year] [end_year] [chunk] [crops]

args <- commandArgs(trailingOnly = TRUE)
Y0    <- if (length(args) >= 1) as.integer(args[1]) else 1979L
Y1    <- if (length(args) >= 2) as.integer(args[2]) else 2019L
CHUNK <- if (length(args) >= 3) as.integer(args[3]) else 99L
ONLY  <- if (length(args) >= 4 && nzchar(args[4])) strsplit(args[4], ",")[[1]] else NULL

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))
registry <- load_crops(file.path(root, "config", "crops.csv"))

CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)
# default cultivar per crop (must exist in that crop's .CUL)
# default cultivar per crop -- MUST exist in that crop's .CUL. Pearl millet has
# no IB0001 (in MLCER048.CUL "IB0001" is the ECOTYPE column; its cultivar codes
# are 990001/990002), which failed every millet run with "Error in Cultivar entry".
DEF_CUL <- c(Maize = "IB0035", Rice = "IB0001", Cassava = "UC0006",
             PearlMillet = "990001", Sorghum = "IB0001")
HARVEST_DAP <- 360L          # cassava: full ~12-month cycle
# per-grid initial-conditions layers, matched to the per-grid SoilGrids soils
ic_f <- file.path(repo, "Soil_DSSAT", "initial_conditions_layers.csv")
IC <- if (file.exists(ic_f)) utils::read.csv(ic_f, stringsAsFactors = FALSE) else NULL
SOL <- file.path(repo, "Soil_DSSAT", "WAF.SOL")
out_root <- file.path(repo, "Outputs", "snx")
nyers <- max(1L, Y1 - Y0 + 1L)

info_all <- list()
for (crop in CROPS) {
  cd <- file.path(repo, "project", crop)
  if (!dir.exists(cd)) { message("skip (no inputs): ", crop); next }
  meta <- remap_dssat_paths(crop_meta(registry, crop), "C:/DSSAT48")
  gdb <- assemble_grid_db(cd, crop, DEF_CUL[[crop]], Y0)
  od <- file.path(out_root, crop)
  dir.create(od, recursive = TRUE, showWarnings = FALSE)
  unlink(list.files(od, full.names = TRUE))

  # one .SNX per chunk of <=CHUNK grids (DSSAT allows 99 treatments per FileX)
  idx <- split(seq_len(nrow(gdb)), ceiling(seq_len(nrow(gdb)) / CHUNK))
  info <- list()
  for (k in seq_along(idx)) {
    base <- sprintf("GRID%s%02d", toupper(meta$cr), k)      # 8 chars: GRID+CR+NN
    f <- file.path(od, paste0(base, ".SNX"))
    build_filex(meta, gdb[idx[[k]], ], f, nyers = nyers, start_year = Y0,
                harvest_dap = HARVEST_DAP, ic_layers = IC)
    info[[k]] <- list(filex = basename(f), ntrt = length(idx[[k]]))
  }
  # seasonal batch: plain $BATCH header, no model code on the command line
  lines <- c("$BATCH", "",
    paste0("@FILEX", strrep(" ", 88), "TRTNO     RP     SQ     OP     CO"))
  for (fi in info) for (t in seq_len(fi$ntrt))
    lines <- c(lines, sprintf("%-89s%7d%7d%7d%7d%7d", fi$filex, t, 1L, 0L, 0L, 0L))
  writeLines(lines, file.path(od, "DSSBatch.v48"))
  # DSSAT derives the soil FILE NAME from the first 2 chars of the soil ID
  # (WAF...000 -> WA.SOL), and finds it in the run directory.
  if (file.exists(SOL)) file.copy(SOL, file.path(od, "WA.SOL"), overwrite = TRUE)

  pl <- read_input_csv(file.path(cd, "simulation_controls.csv"))$PLANT[1]
  message(sprintf("%-12s %4d grids -> %2d .SNX  (PLANT=%s, NYERS=%d)  %s",
                  crop, nrow(gdb), length(info), pl, nyers, od))
  info_all[[crop]] <- data.frame(crop = crop, grids = nrow(gdb), files = length(info),
                                 plant = pl, dir = od, stringsAsFactors = FALSE)
}
res <- do.call(rbind, info_all)
cat("\n=== .SNX built ===\n"); print(res, row.names = FALSE)
cat("\nRun a crop with:  cd <dir> && DSCSM048.EXE N DSSBatch.v48\n")
cat("(weather must be staged into the run dir; see run_grid())\n")
