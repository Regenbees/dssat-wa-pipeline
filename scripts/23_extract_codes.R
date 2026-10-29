# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-13 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/23_extract_codes.R
# =============================================================================
# Extract the DSSAT FileX pick-list codes from DETAIL.CDE into a shareable CSV
# (data/codes/dssat_codes.csv) so the input editor's dropdowns work without a
# DSSAT install on the machine running the app.
#
#   Rscript scripts/23_extract_codes.R [DSSAT_DIR]
args <- commandArgs(trailingOnly = TRUE)
dssat_dir <- if (length(args) >= 1) args[1] else "C:/DSSAT48"

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
source(file.path(root, "R", "dssat_codes.R"))

det <- file.path(dssat_dir, "DETAIL.CDE")
if (!file.exists(det)) stop("DETAIL.CDE not found in ", dssat_dir)
codes <- parse_detail_cde(det)

out_dir <- file.path(root, "data", "codes"); dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
out <- file.path(out_dir, "dssat_codes.csv")
utils::write.csv(codes, out, row.names = FALSE)
cat(sprintf("Wrote %d codes across %d kinds -> %s\n", nrow(codes),
            length(unique(codes$kind)), out))
print(as.data.frame(table(kind = codes$kind)), row.names = FALSE)
