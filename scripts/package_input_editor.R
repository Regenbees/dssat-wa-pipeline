# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-13 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/package_input_editor.R
# =============================================================================
# Assemble a SELF-CONTAINED, shareable copy of the map-based input editor so a
# colleague can run it and select inputs on the existing per-grid CSV formats.
#
#   Rscript scripts/package_input_editor.R [dest_dir]
#
# Produces <dest>/ containing:
#   app_inputs.R, run_input_editor.R, R/, config/, data/codes, data/coefficients,
#   project/ (the example per-crop input CSVs), shp/ (example admin + grid shapes),
#   README.md, install_deps.R
# Zip that folder and send it.

args <- commandArgs(trailingOnly = TRUE)
this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))          # dssat-autocal
repo <- normalizePath(file.path(root, ".."))              # PIK_Crop_Modeling
dest <- if (length(args) >= 1) args[1] else file.path(repo, "dist", "dssat-input-editor")

message("Packaging input editor -> ", dest)
if (dir.exists(dest)) unlink(dest, recursive = TRUE)
dir.create(dest, recursive = TRUE, showWarnings = FALSE)

cp <- function(from, to_rel, recursive = FALSE) {
  if (!file.exists(from)) { message("  skip (missing): ", from); return(invisible()) }
  to <- file.path(dest, to_rel); dir.create(dirname(to), recursive = TRUE, showWarnings = FALSE)
  if (recursive) { dir.create(to, recursive = TRUE, showWarnings = FALSE)
    file.copy(list.files(from, full.names = TRUE), to, recursive = TRUE, overwrite = TRUE) }
  else file.copy(from, to, overwrite = TRUE)
  message("  + ", to_rel)
}

# --- the app + everything it sources at runtime ---
cp(file.path(root, "app_inputs.R"),        "app_inputs.R")
cp(file.path(root, "run_input_editor.R"),  "run_input_editor.R")
cp(file.path(root, "R"),                   "R", recursive = TRUE)
cp(file.path(root, "config"),              "config", recursive = TRUE)
cp(file.path(root, "data", "codes"),       "data/codes", recursive = TRUE)
cp(file.path(root, "data", "coefficients"),"data/coefficients", recursive = TRUE)

# --- example inputs (the existing CSV formats) + example shapefiles ---
cp(file.path(repo, "project"), "project", recursive = TRUE)   # per-crop input CSVs
cp(file.path(repo, "shp"),     "shp",     recursive = TRUE)   # admin + grid shapefiles

# --- helper: install the R packages the app needs ---
writeLines(c(
  "# Install the packages the input editor needs, then run run_input_editor.R",
  'pkgs <- c("shiny","leaflet","leaflet.extras","shinyFiles","DT","sf","terra","foreign","readxl","writexl")',
  'for (p in pkgs) if (!requireNamespace(p, quietly = TRUE)) install.packages(p)',
  'cat("Done. Now:  Rscript run_input_editor.R\\n")'),
  file.path(dest, "install_deps.R"))

writeLines(c(
  "# DSSAT Grid Input Editor (shareable)",
  "",
  "Select grids on a map and fill DSSAT management inputs (fertilizer, irrigation,",
  "cultivar, tillage, ...). Values are written back into the per-grid input CSVs.",
  "",
  "## Run",
  "1. Install R (>= 4.2).",
  "2. In this folder:  `Rscript install_deps.R`  (first time only)",
  "3. `Rscript run_input_editor.R`  (opens in your browser)",
  "",
  "## Use",
  "- Pick the **Project folder** (defaults to the bundled `project/`) and a **Crop**, then **Load**.",
  "- Optionally browse the **Admin boundary shapefile** (`shp/westafrica.shp`) to select grids by country/state.",
  "- **Select grids**: draw a rectangle/polygon, click cells, or pick an admin unit.",
  "- **Fill inputs**: choose a category, tick fields, pick from the DSSAT dropdowns, **Apply to selected grids**.",
  "  Allocated grids turn **green**; the **Allocation progress** panel shows how many are done / remain.",
  "- **Save CSVs** to write your choices back into `project/<crop>/*.csv`.",
  "",
  "## Files",
  "- `project/<crop>/` - the input CSVs you edit (grid_main, planting, fertilizer, irrigation, ...).",
  "- `shp/` - example admin boundary + grid shapefiles.",
  "- The `.CSX` (DSSAT FileX) is built from these CSVs separately by the main tool - this app only prepares the CSVs."),
  file.path(dest, "README.md"))

# drop stray lock / temp files that came along in the copy
junk <- list.files(dest, pattern = "\\.lock$|\\.sr\\.lock|~\\$", recursive = TRUE,
                   full.names = TRUE, all.files = TRUE)
if (length(junk)) unlink(junk)

# report size
fs <- list.files(dest, recursive = TRUE)
message(sprintf("Done: %d files, %.1f MB at %s", length(fs),
        sum(file.info(file.path(dest, fs))$size, na.rm = TRUE) / 1e6, dest))
