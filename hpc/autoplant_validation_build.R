# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_validation_build.R
# =============================================================================
# Run database for the validation of automatic sowing on ALL cells with the calibrated best combinations: the rows of
# calibration_db/<Crop>_final_run_db.csv (coefficients, nitrogen, calibrated sowing offset of every province), each on its
# province's cells. Cells of provinces without a calibrated set get the set of the NEAREST covered cell (by lon/lat), so
# every one of the 2,359 cells is simulated.
#   Rscript scripts/autoplant_validation_build.R <package root> [--crop=Maize]
# Writes calibration_db/autoplant/<Crop>_validation_db.csv and <Crop>_validation_cells.csv (cell -> run, filled or not).
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CROP <- opt("crop", "Maize")
fr <- utils::read.csv(file.path(PKG, "calibration_db", sprintf("%s_final_run_db.csv", CROP)), stringsAsFactors = FALSE)
if (!"target_grid_ids" %in% names(fr)) stop("final_run_db has no target_grid_ids column")
ll <- utils::read.csv(file.path(PKG, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE)

cells <- do.call(rbind, lapply(seq_len(nrow(fr)), function(i)
  data.frame(GridID = strsplit(fr$target_grid_ids[i], ",")[[1]], row = i, filled = FALSE, stringsAsFactors = FALSE)))
cells <- cells[!duplicated(cells$GridID), ]
miss <- setdiff(ll$GridID, cells$GridID)
if (length(miss)) {
  a <- ll[match(cells$GridID, ll$GridID), c("lon", "lat")]; b <- ll[match(miss, ll$GridID), c("lon", "lat")]
  nn <- vapply(seq_len(nrow(b)), function(k) which.min((a$lon - b$lon[k])^2 + (a$lat - b$lat[k])^2), 1L)
  cells <- rbind(cells, data.frame(GridID = miss, row = cells$row[nn], filled = TRUE, stringsAsFactors = FALSE))
}
cells$region_cell <- ll$region[match(cells$GridID, ll$GridID)]
cells$region_set <- if ("region" %in% names(fr)) fr$region[cells$row] else NA
fr$target_grid_ids <- vapply(seq_len(nrow(fr)), function(i) paste(cells$GridID[cells$row == i], collapse = ","), "")
fr$run_id <- sprintf("VAL_%03d", seq_len(nrow(fr)))
od <- file.path(PKG, "calibration_db", "autoplant"); dir.create(od, recursive = TRUE, showWarnings = FALSE)
utils::write.csv(fr, file.path(od, sprintf("%s_validation_db.csv", CROP)), row.names = FALSE)
cells$run_id <- fr$run_id[cells$row]
utils::write.csv(cells[, c("GridID", "run_id", "region_cell", "region_set", "filled")], file.path(od, sprintf("%s_validation_cells.csv", CROP)), row.names = FALSE)
cat(sprintf("%s: %d runs (provinces with a calibrated set), %d cells: %d of their own province, %d filled from the nearest covered cell\n",
            CROP, nrow(fr), nrow(cells), sum(!cells$filled), sum(cells$filled)))
