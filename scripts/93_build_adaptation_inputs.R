# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-20 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/93_build_adaptation_inputs.R
# =============================================================================
# ADAPTATION INPUTS (2026-10-20): the phenology that places the supplemental irrigation events by crop stage.
# For every crop and province, the median emergence (EDAP), anthesis (ADAP) and maturity (MDAP) day after planting simulated in the
# W5E5 final run (final_package/validation/phenology_province.csv, written by 77_final_validation.R). Written to
# inputs/adaptation/phenology_by_run.csv, which hpc_common.R (apply_management) reads. Without the file a crop-wide fallback is NOT
# possible and the schedule falls back to fixed days, so build it before the rice recalibration and the adaptation runs.
#
#   Rscript scripts/93_build_adaptation_inputs.R <PKG_ROOT> [--source=<phenology_province.csv>]

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/93_build_adaptation_inputs.R <PKG_ROOT> [--source=...]")
PKG_ROOT <- normalizePath(pos[1])
m <- grep("^--source=", args, value = TRUE)
cands <- c(if (length(m)) sub("^--source=", "", m[1]), file.path(PKG_ROOT, "final_package", "validation", "phenology_province.csv"),
           file.path(PKG_ROOT, "results_finalrun", "validation", "phenology_province.csv"))
src <- cands[file.exists(cands)][1]
if (is.na(src)) stop("no phenology_province.csv found; looked in: ", paste(cands, collapse = ", "))
ph <- utils::read.csv(src, stringsAsFactors = FALSE)
need <- c("crop", "region", "EDAP", "ADAP", "MDAP")
if (!all(need %in% names(ph))) stop("the source needs the columns ", paste(need, collapse = ", "), "; found ", paste(names(ph), collapse = ", "))
out <- ph[, need]; out <- out[is.finite(out$MDAP) | is.finite(out$ADAP), ]
dir.create(file.path(PKG_ROOT, "inputs", "adaptation"), recursive = TRUE, showWarnings = FALSE)
f <- file.path(PKG_ROOT, "inputs", "adaptation", "phenology_by_run.csv"); utils::write.csv(out, f, row.names = FALSE)
cat(sprintf("%d crop-province rows from %s -> %s\n", nrow(out), src, f))
print(do.call(rbind, lapply(split(out, out$crop), function(z) data.frame(crop = z$crop[1], provinces = nrow(z), median_ADAP = stats::median(z$ADAP, na.rm = TRUE), median_MDAP = stats::median(z$MDAP, na.rm = TRUE)))), row.names = FALSE)
