# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/build_default_ranges.R
# =============================================================================
# Build the DEFAULT genetic-coefficient range database for ALL DSSAT crops by
# reading every .CUL in the DSSAT Genotype folder: the crop, its own coefficient
# columns, and the authoritative MINIMA (999991) / MAXIMA (999992) bounds.
#
# Output (committed to the repo, region-independent):
#   data/coefficients/coefficient_ranges_default.csv
#     crop, model, param, min, max, step, fixed, source
#
# Where a crop/parameter has no MINIMA/MAXIMA row, min/max are left blank and
# flagged so they can be filled from literature.
#
#   Rscript scripts/build_default_ranges.R [genotype_dir] [out_csv]

args <- commandArgs(trailingOnly = TRUE)
geno_dir <- if (length(args) >= 1) args[1] else "C:/DSSAT48/Genotype"
out_csv  <- if (length(args) >= 2) args[2] else "data/coefficients/coefficient_ranges_default.csv"

this_dir <- dirname(sub("^--file=", "",
                        grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
source(file.path(root, "R", "pipeline.R")); load_autocal(file.path(root, "R"))

# Sensitivity table (curated from literature; see data/references/) sets the
# calibration step: high-sensitivity coefficients get a finer step so their
# strong yield effect is resolved, low-sensitivity a coarser step.
sens_path <- file.path(root, "data/coefficients/sensitivity.csv")
sens <- if (file.exists(sens_path)) utils::read.csv(sens_path, stringsAsFactors = FALSE) else
        data.frame(model = character(0), param = character(0), sensitivity = character(0))
STEP_DIV <- c(high = 40, medium = 20, low = 10)   # (max-min)/divisor

files <- list.files(geno_dir, pattern = "\\.CUL$", full.names = TRUE)
rows <- list()

for (f in files) {
  lines <- readLines(f, warn = FALSE)
  hidx <- grep("^@VAR#", lines)
  if (length(hidx) == 0) next
  header <- lines[hidx[1]]
  params <- header_names(header)[-(1:4)]              # drop VAR#, NAME, EXP, ECO#
  params <- params[nzchar(params)]

  # crop name from the file's title line (e.g. "*MAIZE CULTIVAR COEFFICIENTS: ...")
  title <- lines[grep("^\\*", lines)[1]]
  crop <- trimws(sub("\\s*CULTIVAR.*", "", sub("^\\*\\s*", "", toupper(title))))
  if (!nzchar(crop) || nchar(crop) > 25) crop <- toupper(tools::file_path_sans_ext(basename(f)))
  model <- toupper(tools::file_path_sans_ext(basename(f)))

  mm <- tryCatch(cul_minmax(f), error = function(e) NULL)

  for (p in params) {
    mn <- NA_real_; mx <- NA_real_
    if (!is.null(mm) && p %in% mm$param) {
      mn <- mm$cul_min[mm$param == p]; mx <- mm$cul_max[mm$param == p]
    }
    have <- is.finite(mn) && is.finite(mx)
    sv <- sens$sensitivity[sens$model == model & sens$param == p]
    sclass <- if (length(sv)) sv[1] else NA_character_
    div <- if (!is.na(sclass) && sclass %in% names(STEP_DIV)) STEP_DIV[[sclass]] else 20
    rows[[length(rows) + 1L]] <- data.frame(
      crop = crop, model = model, param = p,
      min = mn, max = mx,
      step = if (have && mx > mn) signif((mx - mn) / div, 2) else NA_real_,
      sensitivity = if (is.na(sclass)) "unrated" else sclass,
      fixed = have && mn == mx,
      source = if (have) "DSSAT .CUL MINIMA/MAXIMA" else "MISSING - needs literature",
      stringsAsFactors = FALSE)
  }
}

db <- do.call(rbind, rows)
dir.create(dirname(out_csv), recursive = TRUE, showWarnings = FALSE)
utils::write.csv(db, out_csv, row.names = FALSE)

cat(sprintf("Default range database: %d crops, %d coefficient rows -> %s\n",
            length(unique(db$crop)), nrow(db), out_csv))
cat(sprintf("  with DSSAT bounds : %d rows (%d crops)\n",
            sum(db$source != "MISSING - needs literature"),
            length(unique(db$crop[db$source != "MISSING - needs literature"]))))
miss <- unique(db$crop[db$source == "MISSING - needs literature"])
cat(sprintf("  MISSING bounds    : %d rows across crops: %s\n",
            sum(db$source == "MISSING - needs literature"),
            if (length(miss)) paste(miss, collapse = ", ") else "none"))
cat(sprintf("  fixed (min==max)  : %d rows\n", sum(db$fixed)))
