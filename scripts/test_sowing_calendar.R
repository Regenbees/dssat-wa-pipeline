# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-09-28 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/test_sowing_calendar.R
# =============================================================================
# FAST SANITY CHECK for the updated FAO sowing calendar (2026-09-28 request) -
# no DSSAT run needed, just confirms the merge (32_apply_fao_sowing_calendar.R)
# produced a sane, usable file: every crop has full coverage (direct FAO
# value or interpolated from the nearest FAO grids), values are plausible
# day-of-year numbers, and a handful of real grids show the OLD (ISIMIP+
# World Bank) vs NEW (FAO, direct or interpolated) nominal sowing date side
# by side so a human can eyeball whether the change looks reasonable before
# spending cluster time on it.
#
# This is the FIRST thing to run after regenerating sowing_window_fao_2026.csv
# - the real end-to-end test (actually running DSSAT with the new calendar) is
# scripts/run_sowing_test.sh, which this script's output should look sane
# BEFORE you bother running.
#
#   Rscript scripts/test_sowing_calendar.R [PKG_ROOT]

args <- commandArgs(trailingOnly = TRUE)
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
PKG_ROOT <- if (length(args) >= 1) normalizePath(args[1]) else normalizePath(file.path(this_dir, "..", "..", "hpc_pik"))

OLD_F <- file.path(PKG_ROOT, "inputs", "sowing", "sowing_window_combined.csv")
NEW_F <- file.path(PKG_ROOT, "inputs", "sowing", "sowing_window_fao_2026.csv")
if (!file.exists(NEW_F)) stop("not found: ", NEW_F, " - run scripts/32_apply_fao_sowing_calendar.R first")

old <- utils::read.csv(OLD_F, stringsAsFactors = FALSE)
new <- utils::read.csv(NEW_F, stringsAsFactors = FALSE)
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")

cat("=== 1. coverage + plausibility per crop ===\n")
for (crop in CROPS) {
  z <- new[new$crop == crop, ]
  n_direct <- sum(z$source == "FAO (direct)", na.rm = TRUE)
  n_interp <- sum(grepl("interpolated", z$source), na.rm = TRUE)
  bad <- sum(!is.finite(z$sowing_doy) | z$sowing_doy < 1 | z$sowing_doy > 365)
  cat(sprintf("%-12s %5d grids | %5d direct FAO, %5d interpolated | sowing_doy range %d-%d | %d implausible value(s)\n",
              crop, nrow(z), n_direct, n_interp,
              min(z$sowing_doy, na.rm = TRUE), max(z$sowing_doy, na.rm = TRUE), bad))
  if (bad > 0) message("  ^ ", crop, " has ", bad, " sowing_doy value(s) outside 1-365 - check FAO_sowing_dates.csv's sow.st/sow.end for that crop")
}

cat("\n=== 2. old (ISIMIP+World Bank) vs new (FAO, direct or interpolated) nominal sowing DOY, 3 sample grids per crop ===\n")
set.seed(1)
for (crop in CROPS) {
  z_new <- new[new$crop == crop, ]
  sample_ids <- sample(z_new$GridID, min(3, nrow(z_new)))
  for (gid in sample_ids) {
    o <- old[old$crop == crop & old$GridID == gid, "sowing_doy"]
    n <- new[new$crop == crop & new$GridID == gid, ]
    o_txt <- if (length(o)) o[1] else "(no old value)"
    tag <- if (n$source == "FAO (direct)") "direct" else "interpolated"
    cat(sprintf("  %-12s %-6s  old=%-14s  new(FAO,%s)=%s\n", crop, gid, o_txt, tag, n$sowing_doy[1]))
  }
}

cat("\nIf this all looks reasonable, run scripts/run_sowing_test.sh next for the real end-to-end DSSAT check.\n")
