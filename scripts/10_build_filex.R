# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/10_build_filex.R
# =============================================================================
# Generate DSSAT experiment files (FileX) and batch files from the grid
# database. One FileX is produced per crop, with one treatment per grid cell.
#
#   Rscript scripts/10_build_filex.R [grid_db.csv] [out_dir] [crops.csv]
#
# Defaults: data/grid/grid_database_template.csv -> experiments/ using config/crops.csv

args <- commandArgs(trailingOnly = TRUE)
db_path   <- if (length(args) >= 1) args[1] else "data/grid/grid_database_template.csv"
out_dir   <- if (length(args) >= 2) args[2] else "experiments"
crops_csv <- if (length(args) >= 3) args[3] else "config/crops.csv"

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))

source(file.path(root, "R", "pipeline.R"))
load_autocal(file.path(root, "R"))

registry <- load_crops(crops_csv)
db <- load_grid_database(db_path)

dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
manifest <- list()

for (crop in unique(db$crop)) {
  meta <- crop_meta(registry, crop)
  rows <- db[db$crop == crop, , drop = FALSE]
  if (!file.exists(meta$template)) {
    warning(sprintf("Template for %s not found: %s -- skipping", crop, meta$template))
    next
  }
  # DSSAT reconstructs the FileX name from the 8-char experiment code in
  # *EXP.DETAILS (the cassava/CSYCA model enforces this), so the filename base
  # must be exactly 8 characters and match that code: GRID + crop + serial.
  out_path <- file.path(out_dir, sprintf("GRID%s01.%s", toupper(meta$cr), meta$ext))
  build_filex(meta, rows, out_path)

  # convenience batch file for this crop (all its treatments)
  batch <- file.path(out_dir, sprintf("DSSBatch_%s.v48", crop))
  writeLines(c(sprintf("$BATCH(%s)", toupper(crop)), "",
               "@FILEX                                                                                        TRTNO     RP     SQ     OP     CO",
               vapply(seq_len(nrow(rows)), function(t)
                 sprintf("%-89s%7d%7d%7d%7d%7d", basename(out_path), t, 1L, 0L, 0L, 0L),
                 character(1))),
             batch)

  manifest[[length(manifest) + 1L]] <- data.frame(
    crop = crop, filex = basename(out_path), run_module = meta$run_module,
    cultivar_file = meta$cultivar_file, n_treatments = nrow(rows),
    stringsAsFactors = FALSE)
  cat(sprintf("Built %-12s -> %s  (%d treatments)\n", crop, out_path, nrow(rows)))
}

if (length(manifest)) {
  man <- do.call(rbind, manifest)
  utils::write.csv(man, file.path(out_dir, "manifest.csv"), row.names = FALSE)
  cat("\nManifest written to:", file.path(out_dir, "manifest.csv"), "\n")
} else {
  cat("\nNo FileX generated (no matching crops/templates).\n")
}
