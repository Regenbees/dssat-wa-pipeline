# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-28 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/46_merge_full_permutation.R
# =============================================================================
# Merge the full-permutation rows (scripts/45) into each crop's production
# calibration_db (real + literature cultivars only, grid_sample disabled --
# scripts/36_build_calibration_db.R run with n_lhs=0). This is the FINAL
# production design: real/literature cultivars x 3 fert x 7 sow, PLUS the
# sensitivity-informed full-permutation combinations, replacing the earlier
# random grid_sample rows entirely (2026-07-27 request).
#
#   Rscript scripts/46_merge_full_permutation.R

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, ".."))
repo <- normalizePath(file.path(root, ".."))
OUT_DIR <- file.path(repo, "Outputs", "calibration")

crops <- c("Maize", "Rice", "Sorghum", "PearlMillet", "Cassava")
summary_rows <- list()

for (crop in crops) {
  base <- read.csv(file.path(OUT_DIR, sprintf("%s_calibration_db.csv", crop)), stringsAsFactors = FALSE)
  perm <- read.csv(file.path(OUT_DIR, sprintf("%s_full_permutation.csv", crop)), stringsAsFactors = FALSE)

  # give the base rows the 4 new management columns (NA -- unset, matching
  # every other production row's existing NA-safe convention in hpc_common.R)
  for (cc in c("density_pct", "fert_abs_kg", "rue_pct", "harvest_dap"))
    if (!(cc %in% names(base))) base[[cc]] <- NA_real_

  # give the permutation rows the result/status columns the base rows carry
  # (NA -- filled in by the calibrator after running, same as every base row)
  missing_cols <- setdiff(names(base), names(perm))
  for (cc in missing_cols) perm[[cc]] <- NA

  perm <- perm[, names(base)]
  merged <- rbind(base, perm)

  out_f <- file.path(OUT_DIR, sprintf("%s_calibration_db.csv", crop))
  write.csv(merged, out_f, row.names = FALSE)

  message(sprintf("%-12s base=%6d + full_permutation=%6d -> %6d total runs",
                  crop, nrow(base), nrow(perm), nrow(merged)))
  summary_rows[[crop]] <- data.frame(crop = crop, base = nrow(base),
    full_permutation = nrow(perm), total = nrow(merged), stringsAsFactors = FALSE)
}
s <- do.call(rbind, summary_rows)
cat("\n=== merged production calibration_db ===\n")
print(s, row.names = FALSE)
cat("\nGrand total (all 5 crops):", sum(s$total), "\n")
