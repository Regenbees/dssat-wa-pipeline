# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/73_literature_coefficient_screen.R
# =============================================================================
# LITERATURE PLAUSIBILITY OF THE GENETIC COEFFICIENTS (2026-10-06), independent
# of how well a parameter set matches the observations. Answers: "which of the
# coefficient values in the database are supported by published West African
# calibrations?"
#
# Literature envelope per crop and coefficient (from the project's own table
# data/coefficients/literature_cultivars.csv, built from Variety_data.xlsx, plus
# data/coefficients/literature_ranges_supplement.csv for ranges that were
# published as min/max/mean rather than per cultivar):
#   envelope  = min to max over published cultivars   (a value outside it has no
#               published West African precedent)
#   core      = 10th to 90th percentile over cultivars (typical values; for the
#               supplement ranges, mean +/- 1 SD clipped to min/max)
# Every database row (calibration_db/<Crop>_calibration_db.csv) is then flagged
# by how many of its coefficients fall inside the envelope and the core. No
# simulation output is used.
#
#   Rscript scripts/73_literature_coefficient_screen.R [PKG_ROOT] [crops]
#           [--out=<dir>] [--winners=<dir holding <Crop>_final_best_per_region.csv>]
#
# PKG_ROOT holds calibration_db/ (default C:/ClusterSync/hpc_pik); the literature
# tables are read from the repo (data/coefficients/). With --winners the
# calibrated province winners (cluster file calibration_db/<Crop>_final_best_per_region.csv)
# are screened the same way.
# Outputs under --out (default <repo>/../Outputs/coefficients_literature):
#   literature_envelope.csv          envelope/core per coefficient + the database's own range and how much of it is inside
#   <Crop>_database_screen.csv       per database row: n coefficients, n inside envelope, n inside core, flags
#   literature_screen_summary.csv    one row per crop: share of rows fully inside envelope / core, by source
#   <Crop>_winners_screen.csv        (only with --winners) per province winner

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
getarg <- function(k, default) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else default }
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
REPO <- normalizePath(file.path(this_dir, ".."))
PKG_ROOT <- if (length(pos) >= 1) normalizePath(pos[1]) else "C:/ClusterSync/hpc_pik"
ONLY <- if (length(pos) >= 2 && nzchar(pos[2])) strsplit(pos[2], ",")[[1]] else NULL
OUT <- getarg("out", file.path(REPO, "..", "Outputs", "coefficients_literature"))
WIN <- getarg("winners", NA)
WIN_SUFFIX <- getarg("winners-suffix", "final_best_per_region")   # litfinal_best_per_region screens the literature-constrained rounds (75)
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")
if (!is.null(ONLY)) CROPS <- intersect(CROPS, ONLY)

lit <- utils::read.csv(file.path(REPO, "data", "coefficients", "literature_cultivars.csv"), stringsAsFactors = FALSE)
sup_f <- file.path(REPO, "data", "coefficients", "literature_ranges_supplement.csv")
sup <- if (file.exists(sup_f)) utils::read.csv(sup_f, stringsAsFactors = FALSE) else NULL

# ---- envelope per crop x coefficient -----------------------------------------
env <- list()
for (k in split(lit, list(lit$crop, lit$param), drop = TRUE)) {
  v <- k$value[is.finite(k$value)]
  env[[length(env) + 1L]] <- data.frame(crop = k$crop[1], param = k$param[1], basis = "cultivar values", n_values = length(v),
    n_cultivars = length(unique(k$cultivar_name)), min = min(v), core_lo = unname(stats::quantile(v, .1)), median = stats::median(v),
    core_hi = unname(stats::quantile(v, .9)), max = max(v), stringsAsFactors = FALSE)
}
if (!is.null(sup)) for (i in seq_len(nrow(sup))) {   # supplement REPLACES a thin per-cultivar envelope when it is wider/better documented
  s <- sup[i, ]; j <- which(vapply(env, function(e) e$crop == s$crop && e$param == s$param, NA))
  row <- data.frame(crop = s$crop, param = s$param, basis = paste0("published range: ", s$source), n_values = s$n_clones, n_cultivars = s$n_clones,
    min = s$min, core_lo = max(s$min, s$mean - s$sd), median = s$mean, core_hi = min(s$max, s$mean + s$sd), max = s$max, stringsAsFactors = FALSE)
  if (length(j)) env[[j[1]]] <- row else env[[length(env) + 1L]] <- row
}
env <- do.call(rbind, env)

summ <- list(); env_out <- list()
for (crop in CROPS) {
  f <- file.path(PKG_ROOT, "calibration_db", sprintf("%s_calibration_db.csv", crop))
  if (!file.exists(f)) { message(crop, ": no ", f); next }
  db <- utils::read.csv(f, stringsAsFactors = FALSE)
  e <- env[env$crop == crop, ]
  ps <- intersect(e$param, names(db))                       # coefficients that are both in the literature and varied in the database
  if (!length(ps)) { message(crop, ": no coefficient in common with the literature table"); next }
  inenv <- inco <- matrix(NA, nrow(db), length(ps), dimnames = list(NULL, ps))
  for (p in ps) {
    ep <- e[e$param == p, ]; x <- db[[p]]
    inenv[, p] <- ifelse(is.na(x), NA, x >= ep$min - 1e-9 & x <= ep$max + 1e-9)
    inco[, p]  <- ifelse(is.na(x), NA, x >= ep$core_lo - 1e-9 & x <= ep$core_hi + 1e-9)
  }
  # a row only has to satisfy the coefficients it actually sets (permutation rows can leave some at the cultivar default = NA)
  nset <- rowSums(!is.na(inenv)); n_in_env <- rowSums(inenv, na.rm = TRUE); n_in_core <- rowSums(inco, na.rm = TRUE)
  res <- data.frame(run_id = db$run_id, source = db$source, cultivar_name = db$cultivar_name, db[, ps, drop = FALSE],
                    n_params = nset, n_in_envelope = n_in_env, n_in_core = n_in_core,
                    all_in_envelope = nset > 0 & n_in_env == nset, all_in_core = nset > 0 & n_in_core == nset, stringsAsFactors = FALSE)
  utils::write.csv(res, file.path(OUT, sprintf("%s_database_screen.csv", crop)), row.names = FALSE)
  # per-coefficient: the database's own range vs the literature and how much of the database is inside
  for (p in ps) {
    ep <- e[e$param == p, ]; x <- db[[p]]
    env_out[[length(env_out) + 1L]] <- cbind(ep, data.frame(db_min = min(x, na.rm = TRUE), db_max = max(x, na.rm = TRUE),
      db_range_over_lit_range = round((max(x, na.rm = TRUE) - min(x, na.rm = TRUE)) / max(ep$max - ep$min, 1e-9), 2),
      pct_db_rows_in_envelope = round(100 * mean(inenv[, p], na.rm = TRUE), 1), pct_db_rows_in_core = round(100 * mean(inco[, p], na.rm = TRUE), 1), row.names = NULL))
  }
  by_src <- tapply(res$all_in_envelope, res$source, mean)
  cat(sprintf("\n=== %s: %d database rows, coefficients compared: %s ===\n", crop, nrow(db), paste(ps, collapse = ", ")))
  cat(sprintf("  rows with ALL coefficients inside the literature envelope: %d (%.1f%%) | inside the core band: %d (%.1f%%)\n",
              sum(res$all_in_envelope), 100 * mean(res$all_in_envelope), sum(res$all_in_core), 100 * mean(res$all_in_core)))
  print(data.frame(source = names(by_src), rows = as.vector(table(res$source)[names(by_src)]), pct_all_in_envelope = round(100 * as.vector(by_src), 1)), row.names = FALSE)
  summ[[crop]] <- data.frame(crop = crop, db_rows = nrow(db), coefficients_compared = paste(ps, collapse = "+"),
    rows_all_in_envelope = sum(res$all_in_envelope), pct_all_in_envelope = round(100 * mean(res$all_in_envelope), 1),
    rows_all_in_core = sum(res$all_in_core), pct_all_in_core = round(100 * mean(res$all_in_core), 2), stringsAsFactors = FALSE)

  if (!is.na(WIN)) {
    wf <- file.path(WIN, sprintf("%s_%s.csv", crop, WIN_SUFFIX))
    if (file.exists(wf)) {
      w <- utils::read.csv(wf, stringsAsFactors = FALSE); pw <- intersect(ps, names(w))
      wi <- sapply(pw, function(p) { ep <- e[e$param == p, ]; ifelse(is.na(w[[p]]), NA, w[[p]] >= ep$min - 1e-9 & w[[p]] <= ep$max + 1e-9) })
      wc <- sapply(pw, function(p) { ep <- e[e$param == p, ]; ifelse(is.na(w[[p]]), NA, w[[p]] >= ep$core_lo - 1e-9 & w[[p]] <= ep$core_hi + 1e-9) })
      wset <- rowSums(!is.na(wi))   # a winner only has to satisfy the coefficients it actually sets
      wo <- data.frame(region = w$region, final_round = w$final_round, w[, pw, drop = FALSE], n_params = wset,
                       n_in_envelope = rowSums(wi, na.rm = TRUE), n_in_core = rowSums(wc, na.rm = TRUE),
                       all_in_envelope = wset > 0 & rowSums(wi, na.rm = TRUE) == wset, stringsAsFactors = FALSE)
      utils::write.csv(wo, file.path(OUT, sprintf("%s_winners_screen.csv", crop)), row.names = FALSE)
      cat(sprintf("  province winners fully inside envelope: %d of %d (%.0f%%); inside core on all coefficients: %d\n",
                  sum(wo$all_in_envelope), nrow(wo), 100 * mean(wo$all_in_envelope), sum(wset > 0 & rowSums(wc, na.rm = TRUE) == wset)))
      for (p in pw) { ep <- e[e$param == p, ]; v <- w[[p]]
        cat(sprintf("    %-6s lit %g-%g | winners: below %d, inside %d, above %d (of %d set) | median %g\n", p, ep$min, ep$max,
                    sum(v < ep$min - 1e-9, na.rm = TRUE), sum(wi[, p], na.rm = TRUE), sum(v > ep$max + 1e-9, na.rm = TRUE),
                    sum(!is.na(v)), stats::median(v, na.rm = TRUE))) }
    } else message("  (no ", wf, ")")
  }
}
if (length(env_out)) {
  eo <- do.call(rbind, env_out); utils::write.csv(eo, file.path(OUT, "literature_envelope.csv"), row.names = FALSE)
  cat("\n=== literature envelope vs the database's own range ===\n")
  print(eo[, c("crop", "param", "n_cultivars", "min", "core_lo", "median", "core_hi", "max", "db_min", "db_max", "db_range_over_lit_range", "pct_db_rows_in_envelope")], row.names = FALSE)
}
if (length(summ)) { s <- do.call(rbind, summ); utils::write.csv(s, file.path(OUT, "literature_screen_summary.csv"), row.names = FALSE); cat("\n"); print(s, row.names = FALSE) }
cat("\n->", normalizePath(OUT), "\n")
