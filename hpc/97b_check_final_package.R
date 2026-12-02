# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-13
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/97b_check_final_package.R
# =============================================================================
# CHECK BEFORE THE FINAL ZIP. Reads only; writes the report to logs/FINAL_CHECK_<date>.txt and prints it.
#   1  Summary.OUT of the sowing-window tuning: every run of <Crop>_<set>_db.csv has its folder with a non-empty Summary.OUT, and every
#      Summary.OUT of a crop has the same column header (same DSSAT format); grid/, subnational/, national/ have one table per run
#   2  Summary.OUT of the W5E5 run with the chosen setting per cell (2_W5E5_best_parameters/summary_out): a file per crop for both runs
#      and the comparison with the W5E5 table (CHECK_against_W5E5_table.csv) at 99 % or more
#   3  WA_final_cluster: A_fixed_sowing_date and B_automatic_sowing_date have the same sections (1_ to 4_) and the same sub-sections in
#      1_calibration_W5E5; no broken links; the combined database is present
#
#   Rscript scripts/97b_check_final_package.R <PKG_ROOT> [--set=window_fao]
args <- commandArgs(trailingOnly = TRUE); pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/97b_check_final_package.R <PKG_ROOT> [--set=window_fao]")
getarg <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
PKG <- normalizePath(pos[1]); SET <- getarg("set", "window_fao")
TCROPS <- c("Maize", "Rice", "Sorghum", "PearlMillet")
rep_lines <- character(0); n_fail <- 0L
say <- function(...) { l <- sprintf(...); rep_lines <<- c(rep_lines, l); cat(l, "\n") }
ok <- function(cond, txt) { if (!isTRUE(cond)) n_fail <<- n_fail + 1L; say("  [%s] %s", if (isTRUE(cond)) " OK " else "FAIL", txt) }
header_of <- function(f) { h <- grep("^@", readLines(f, n = 12, warn = FALSE), value = TRUE)[1]; if (is.na(h)) NA_character_ else gsub("\\s+", " ", trimws(h)) }

say("FINAL PACKAGE CHECK %s  (%s)", format(Sys.time(), "%F %T"), PKG)

say("\n1  Summary.OUT of the sowing-window tuning (results_autoplant/%s)", SET)
for (cr in TCROPS) {
  d <- file.path(PKG, "results_autoplant", SET, cr); dbf <- file.path(PKG, "calibration_db", "autoplant", sprintf("%s_%s_db.csv", cr, SET))
  if (!dir.exists(d)) { ok(FALSE, sprintf("%s: folder %s missing", cr, d)); next }
  runs <- if (file.exists(dbf)) unique(utils::read.csv(dbf, stringsAsFactors = FALSE)$run_id) else character(0)
  sdirs <- list.dirs(file.path(d, "summary_out"), recursive = FALSE, full.names = FALSE)
  if (!length(runs)) runs <- sdirs
  f <- file.path(d, "summary_out", runs, "Summary.OUT"); have <- file.exists(f) & file.size(f) > 0
  ok(all(have), sprintf("%-11s %d runs expected, %d with a non-empty Summary.OUT%s", cr, length(runs), sum(have),
                        if (any(!have)) sprintf(" (missing e.g. %s)", paste(head(runs[!have], 3), collapse = ", ")) else ""))
  hd <- vapply(f[have], header_of, ""); nh <- length(unique(hd[!is.na(hd)]))
  ok(nh == 1L, sprintf("%-11s Summary.OUT header: %d format(s) across %d files", cr, nh, sum(have)))
  for (sub in c("grid", "subnational", "national")) { n <- length(list.files(file.path(d, sub), pattern = "\\.csv$"))
    ok(n == length(runs), sprintf("%-11s %s/: %d tables for %d runs", cr, sub, n, length(runs))) }
  ok(file.exists(file.path(d, "cell", sprintf("CELL_AUTOSOW_%s.csv", cr))), sprintf("%-11s cell/CELL_AUTOSOW_%s.csv (choice per cell)", cr, cr))
}

say("\n2  Summary.OUT of the W5E5 run with the chosen setting per cell")
for (rd in c("results_scen_autosow_std", "results_scen_adapt_autosow")) {
  d <- file.path(PKG, rd, "summary_out_best_setting")
  for (cr in TCROPS) { f <- file.path(d, sprintf("%s_best_setting_Summary.csv.gz", cr)); ok(file.exists(f) && file.size(f) > 0, sprintf("%-27s %s", rd, basename(f))) }
  cf <- file.path(d, "CHECK_against_W5E5_table.csv")
  if (!file.exists(cf)) { ok(FALSE, sprintf("%s: CHECK_against_W5E5_table.csv missing", rd)); next }
  ck <- utils::read.csv(cf, stringsAsFactors = FALSE)
  for (cr in TCROPS) { r <- ck[ck$crop == cr, ]
    ok(nrow(r) == 1 && r$identical_within_1kg_pct >= 99, sprintf("%-27s %-11s identical to the W5E5 table: %s", rd, cr, if (nrow(r)) sprintf("%.2f %% of %d grid-years", r$identical_within_1kg_pct, r$matched_grid_years) else "no check row")) }
}
say("  (info) the fixed-date final run kept no Summary.OUT (results_finalrun/<Crop>/summary_out is empty); its results are in the tables and rasters")

say("\n3  WA_final_cluster: the same structure in both sowing types")
W <- file.path(PKG, "WA_final_cluster"); A <- file.path(W, "A_fixed_sowing_date"); B <- file.path(W, "B_automatic_sowing_date")
if (!dir.exists(A) || !dir.exists(B)) ok(FALSE, "WA_final_cluster/A_fixed_sowing_date or B_automatic_sowing_date missing: run scripts/99_arrange_final.R") else {
  sa <- list.files(A); sb <- list.files(B)
  ok(identical(sort(sa), sort(sb)), sprintf("sections  A: %s | B: %s", paste(sa, collapse = ", "), paste(sb, collapse = ", ")))
  ca <- list.files(file.path(A, "1_calibration_W5E5")); cb <- list.files(file.path(B, "1_calibration_W5E5"))
  ok(identical(sort(ca), sort(cb)), sprintf("1_calibration_W5E5  A: %s | B: %s", paste(ca, collapse = ", "), paste(cb, collapse = ", ")))
  for (s in c("2_W5E5_best_parameters", "3_scenarios_MIROC6", "4_report_databases")) say("  (info) %-24s A: %s | B: %s", s, paste(list.files(file.path(A, s)), collapse = ", "), paste(list.files(file.path(B, s)), collapse = ", "))
  ok(!any(file.exists(file.path(W, c("1_calibration_W5E5", "2_W5E5_best_parameters", "3_scenarios_MIROC6", "4_report_databases")))), "no leftover sections of an earlier build at the top of WA_final_cluster")
  lk <- suppressWarnings(system2("find", c(shQuote(W), "-xtype", "l"), stdout = TRUE, stderr = FALSE))
  ok(!length(lk), sprintf("broken links: %d%s", length(lk), if (length(lk)) sprintf(" (e.g. %s)", paste(head(lk, 3), collapse = "; ")) else ""))
  ok(file.exists(file.path(W, "ALL_SIMULATIONS_database", "ALL_SIMULATIONS_country_year.csv")), "ALL_SIMULATIONS_database (one database of all simulations, both sowing types)")
  junk <- suppressWarnings(system2("find", c(shQuote(file.path(PKG, "database_reports")), "-name", shQuote("q!")), stdout = TRUE, stderr = FALSE))
  ok(!length(junk), sprintf("stray editor files in database_reports: %s", if (length(junk)) paste(junk, collapse = "; ") else "none"))
}

say("\nRESULT: %s", if (n_fail) sprintf("%d check(s) FAILED", n_fail) else "all checks passed")
dir.create(file.path(PKG, "logs"), showWarnings = FALSE)
writeLines(rep_lines, file.path(PKG, "logs", sprintf("FINAL_CHECK_%s.txt", format(Sys.Date()))))
quit(save = "no", status = if (n_fail) 1L else 0L)
