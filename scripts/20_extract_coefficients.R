# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/20_extract_coefficients.R
# =============================================================================
# Extract the genetic-coefficient database from Variety_data.xlsx into two CSVs:
#
#   data/coefficients/cultivars.csv          known varieties to try (long form:
#                                            crop, country, cultivar, param, value)
#   data/coefficients/coefficient_ranges.csv allowable perturbation limits
#                                            (crop, param, min, max, step, target)
#
# These drive the calibration: each variety is a starting point; the ranges bound
# how far each coefficient may be perturbed. Excel coefficient names are mapped to
# the exact .CUL column names (e.g. millet/sorghum Excel "P20" -> CUL "P2O").
#
#   Rscript scripts/20_extract_coefficients.R [Variety_data.xlsx] [out_dir]

args <- commandArgs(trailingOnly = TRUE)
xlsx    <- if (length(args) >= 1) args[1] else "../Variety_data.xlsx"
out_dir <- if (length(args) >= 2) args[2] else "data/coefficients"

if (!requireNamespace("readxl", quietly = TRUE))
  install.packages("readxl", repos = "https://cloud.r-project.org")
suppressWarnings(suppressMessages(library(readxl)))
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# Excel coefficient column -> .CUL column, per crop (only calibratable params).
CROP_MAP <- list(
  Maize   = c(P1 = "P1", P2 = "P2", P5 = "P5", G2 = "G2", G3 = "G3", PHINT = "PHINT"),
  Millet  = c(P1 = "P1", P20 = "P2O", P2R = "P2R", P5 = "P5", G1 = "G1", G4 = "G4", PHINT = "PHINT"),
  Sorghum = c(P1 = "P1", P2 = "P2", P20 = "P2O", P2R = "P2R", P5 = "P5", G1 = "G1", PHINT = "PHINT"),
  Rice    = c(P1 = "P1", P2R = "P2R", P5 = "P5", P2O = "P2O", G1 = "G1", G2 = "G2",
              G3 = "G3", PHINT = "PHINT", THOT = "THOT", TCLDP = "TCLDP", TCLDF = "TCLDF"))

num <- function(x) suppressWarnings(as.numeric(x))

# ---- cultivars (long form) ---------------------------------------------------
cult <- list()

dssat <- as.data.frame(read_excel(xlsx, sheet = "DSSAT"))
for (crop in c("Maize", "Millet", "Sorghum")) {
  map <- CROP_MAP[[crop]]
  sub <- dssat[dssat$Crop == crop, ]
  for (i in seq_len(nrow(sub))) {
    for (xl in names(map)) {
      v <- num(sub[[xl]][i])
      if (!is.na(v))
        cult[[length(cult) + 1L]] <- data.frame(
          crop = crop, country = sub$Country[i], cultivar = sub$Cultivar[i],
          param = unname(map[[xl]]), value = v, source = sub$Source[i],
          stringsAsFactors = FALSE)
    }
  }
}

rice <- as.data.frame(read_excel(xlsx, sheet = "Rice"))
mapr <- CROP_MAP[["Rice"]]
for (i in seq_len(nrow(rice))) {
  if (is.na(rice$Cultivar[i]) || !nzchar(as.character(rice$Cultivar[i]))) next
  for (xl in names(mapr)) {
    if (!xl %in% names(rice)) next
    v <- num(rice[[xl]][i])
    if (!is.na(v))
      cult[[length(cult) + 1L]] <- data.frame(
        crop = "Rice", country = rice$Country[i], cultivar = rice$Cultivar[i],
        param = unname(mapr[[xl]]), value = v,
        source = if ("Source" %in% names(rice)) rice$Source[i] else NA,
        stringsAsFactors = FALSE)
  }
}

cultivars <- do.call(rbind, cult)
utils::write.csv(cultivars, file.path(out_dir, "cultivars.csv"), row.names = FALSE)

# ---- coefficient ranges ------------------------------------------------------
ranges <- list()

# Maize/Millet/Sorghum/Rice: data-driven range from the listed cultivars.
for (crop in unique(cultivars$crop)) {
  cc <- cultivars[cultivars$crop == crop, ]
  for (p in unique(cc$param)) {
    v <- cc$value[cc$param == p]
    lo <- min(v); hi <- max(v)
    if (lo == hi) { lo <- lo * 0.8; hi <- hi * 1.2 }   # single value -> +/-20%
    ranges[[length(ranges) + 1L]] <- data.frame(
      crop = crop, param = p, min = round(lo, 4), max = round(hi, 4),
      step = signif((hi - lo) / 10, 3), target = "cultivar",
      basis = "range across listed cultivars", stringsAsFactors = FALSE)
  }
}

# Cassava: explicit Max/Min from the sheet (rows 2 = Max, 3 = Min).
cass <- as.data.frame(read_excel(xlsx, sheet = "Cassava"))
cas_cols <- names(cass)[-1]
cas_cols <- cas_cols[!grepl("^\\.\\.\\.|^http", cas_cols)]
for (col in cas_cols) {
  p <- trimws(sub("\\(.*$", "", col))            # "B01ND (°Cd)" -> "B01ND"
  mx <- num(cass[[col]][2]); mn <- num(cass[[col]][3])
  if (is.na(mx) || is.na(mn)) next
  tgt <- if (p == "PARUE") "ecotype" else "cultivar"
  ranges[[length(ranges) + 1L]] <- data.frame(
    crop = "Cassava", param = p, min = mn, max = mx,
    step = signif((mx - mn) / 10, 3), target = tgt,
    basis = "Cassava sheet Max/Min", stringsAsFactors = FALSE)
}

coef_ranges <- do.call(rbind, ranges)
utils::write.csv(coef_ranges, file.path(out_dir, "coefficient_ranges.csv"), row.names = FALSE)

cat("Cultivars extracted:\n"); print(table(cultivars$crop))
cat(sprintf("\n%d cultivar-parameter values -> %s\n", nrow(cultivars),
            file.path(out_dir, "cultivars.csv")))
cat(sprintf("%d coefficient ranges -> %s\n", nrow(coef_ranges),
            file.path(out_dir, "coefficient_ranges.csv")))
