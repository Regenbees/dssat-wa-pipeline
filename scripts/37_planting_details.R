# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-19 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/37_planting_details.R
# =============================================================================
# Make the PLANTING DETAILS explicit for every crop, and report them.
#
# The per-grid planting.csv shipped with PPOP/PPOE/PLRS/PLDP = -99, so
# build_filex fell back to whatever the crop's DSSAT template held -- the runs
# were agronomically fine but the database did not record what was actually
# used, and it could not be edited or calibrated. This copies the template's
# agronomy into planting.csv so every value is explicit, and writes a per-crop
# summary table.
#
# PLME/PLDS matter and differ by crop:
#   Maize/Millet/Sorghum  S = dry seed, R = rows
#   Rice                  T = transplanted, H = hills (PPOP 75 -> PPOE 25)
#   Cassava               V = vertically planted stakes, PLWT 450 kg/ha, SPRL 25 cm
#
#   Rscript scripts/37_planting_details.R [--write]

args <- commandArgs(trailingOnly = TRUE)
WRITE <- "--write" %in% args

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))
registry <- load_crops(file.path(root, "config", "crops.csv"))

CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
FIELDS <- c("PLME", "PLDS", "PPOP", "PPOE", "PLRS", "PLRD", "PLDP", "PLWT",
            "PAGE", "PENV", "PLPH", "SPRL")
TEXT_F <- c("PLME", "PLDS")

rows <- list()
for (crop in CROPS) {
  meta <- remap_dssat_paths(crop_meta(registry, crop), "C:/DSSAT48")
  sec <- get_section(read_filex_sections(meta$template), "PLANTING")
  sb <- sub_blocks(sec)[[1]]
  hdr <- sb$header; ln <- sb$rows[1]
  get1 <- function(k) {
    v <- tryCatch(trimws(get_line_text(ln, hdr, resolve_col(hdr, k))), error = function(e) NA)
    if (is.null(v) || !length(v) || !nzchar(v)) NA_character_ else v
  }
  vals <- vapply(FIELDS, get1, character(1))
  rows[[crop]] <- c(crop = crop, model = meta$run_module,
                    template = basename(meta$template), vals)

  if (WRITE) {
    f <- file.path(repo, "project", crop, "planting.csv")
    p <- read_input_csv(f)
    for (k in FIELDS) {
      v <- vals[[k]]
      if (is.na(v)) next
      p[[k]] <- if (k %in% TEXT_F) as.character(v) else suppressWarnings(as.numeric(v))
    }
    utils::write.csv(p, f, row.names = FALSE)
  }
}
tab <- as.data.frame(do.call(rbind, rows), stringsAsFactors = FALSE)
rownames(tab) <- NULL

out <- file.path(repo, "Outputs", "calibration")
dir.create(out, recursive = TRUE, showWarnings = FALSE)
utils::write.csv(tab, file.path(out, "planting_details_by_crop.csv"), row.names = FALSE)

lab <- c(PLME = "planting method", PLDS = "distribution",
         PPOP = "pop at seeding (pl/m2)", PPOE = "pop at emergence (pl/m2)",
         PLRS = "row spacing (cm)", PLRD = "row direction (deg)",
         PLDP = "sowing depth (cm)", PLWT = "planting material (kg/ha)",
         PAGE = "transplant age (d)", PENV = "transplant env (C)",
         PLPH = "plants per hill", SPRL = "stake/sprout length (cm)")

cat("=== PLANTING DETAILS PER CROP ===\n\n")
for (i in seq_len(nrow(tab))) {
  cat(sprintf("%s  (%s, from %s)\n", tab$crop[i], tab$model[i], tab$template[i]))
  for (k in FIELDS) {
    v <- tab[[k]][i]
    if (is.na(v) || v == "-99") next
    cat(sprintf("    %-5s %-26s %s\n", k, lab[[k]], v))
  }
  cat("\n")
}
cat(sprintf("%s -> %s\n", if (WRITE) "WRITTEN into each project/<crop>/planting.csv" else
            "(dry run - pass --write to update planting.csv)",
            file.path(out, "planting_details_by_crop.csv")))
