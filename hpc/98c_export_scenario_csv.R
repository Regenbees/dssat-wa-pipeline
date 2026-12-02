# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-16
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/98c_export_scenario_csv.R
# =============================================================================
# ONE CSV PER CLIMATE SCENARIO with the six columns
#     GridID, YEAR, YIELDTHA, CROP, GCM, SCENARIO
# all five crops stacked in each file, for each sowing type (fixed and automatic) of a run (default: standard).
#
#   SCENARIO  W5E5         observed weather (W5E5), 1979-2017
#             hist         MIROC6 historical (factual)
#             hist-nat     MIROC6 hist-nat (counterfactual, natural forcing only)
#             hist_lowCO2  MIROC6 historical weather with CO2 held at 284 ppm (the CO2 run)
#   GCM       W5E5, or MIROC6_<realization> (MIROC6_r1i1p1f1 ... MIROC6_r50i1p1f1)
#   YEAR      harvest year;  YIELDTHA  simulated yield in t/ha (kg/ha / 1000; 0 = failed season; cassava fresh roots)
#   CROP      Maize, Rice, Sorghum, PearlMillet, Cassava
#
# Read from the report databases (database_reports/<run>/<Crop>/<Crop>_grid_year_<scenario>.csv.gz, 98_build_report_database.R),
# which are not changed. hist_lowCO2 exists only for the standard run (database co2_284 / autosow_co2_284).
# Output: <out>/<sowing_type>_sowing_date/<run>/WA_<SCENARIO>.csv (existing files kept unless --force). Each written file is
# checked: header, number of rows, crops, years, and no missing yield; the result goes to <out>/EXPORT_CHECK.csv.
#
#   Rscript scripts/98c_export_scenario_csv.R <PKG_ROOT> [--out=<PKG_ROOT>/database_reports/scenario_csv] [--run=standard]
#           [--sowing=fixed,automatic] [--gzip] [--force]
suppressMessages(library(data.table))
args <- commandArgs(trailingOnly = TRUE); pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/98c_export_scenario_csv.R <PKG_ROOT> [--run=standard] [--sowing=fixed,automatic] [--gzip] [--force]")
getarg <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
PKG <- normalizePath(pos[1]); DB <- file.path(PKG, "database_reports")
OUT <- getarg("out", file.path(DB, "scenario_csv")); RUN <- getarg("run", "standard")
SOW <- strsplit(getarg("sowing", "fixed,automatic"), ",")[[1]]; GZ <- "--gzip" %in% args; FORCE <- "--force" %in% args
CROPS <- c("Maize", "Rice", "Sorghum", "PearlMillet", "Cassava")
HEAD <- c("GridID", "YEAR", "YIELDTHA", "CROP", "GCM", "SCENARIO")
log_msg <- function(...) { cat(format(Sys.time(), "%H:%M:%S"), sprintf(...), "\n"); flush.console() }

# report database folder of each run and sowing type (98_build_report_database.R names)
db_of <- function(sow, run, co2 = FALSE) {
  if (co2) return(if (sow == "fixed") "co2_284" else "autosow_co2_284")
  if (sow == "fixed") return(run)
  c(standard = "autosow_std", adapt_fert_L2 = "autosow_adapt_fert_L2", adapt_irr = "autosow_adapt_irr", adapt_both_L2 = "autosow_adapt_both_L2", adapt_sowing = "adapt_autosow")[[run]]
}
# SCENARIO label -> (database scenario label, from the CO2 database?)
SCEN <- list(W5E5 = c("w5e5", FALSE), hist = c("historical", FALSE), `hist-nat` = c("hist-nat", FALSE), hist_lowCO2 = c("historicalLowCO2", TRUE))

checks <- list()
for (sow in SOW) for (sc in names(SCEN)) {
  lab <- SCEN[[sc]][1]; co2 <- as.logical(SCEN[[sc]][2])
  if (co2 && RUN != "standard") { log_msg("%s %s: hist_lowCO2 exists only for the standard run - skipped", sow, RUN); next }
  dbf <- tryCatch(db_of(sow, RUN, co2), error = function(e) NA_character_)
  if (is.na(dbf) || !dir.exists(file.path(DB, dbf))) { log_msg("%s %s %s: no report database folder %s - skipped", sow, RUN, sc, dbf); next }
  of <- file.path(OUT, sprintf("%s_sowing_date", sow), RUN, sprintf("WA_%s.csv%s", sc, if (GZ) ".gz" else ""))
  if (file.exists(of) && !FORCE) { log_msg("%s exists - kept (--force rewrites)", of); next }
  dir.create(dirname(of), recursive = TRUE, showWarnings = FALSE); tmp <- paste0(of, ".part"); unlink(tmp)
  n <- 0L; crops_done <- character(0); yr <- integer(0); nmiss <- 0L
  for (cr in CROPS) {
    f <- Sys.glob(file.path(DB, dbf, cr, sprintf("%s_grid_year_%s.csv*", cr, lab)))[1]
    if (is.na(f)) { log_msg("  %s %s %s: no table for %s", sow, RUN, sc, cr); next }
    x <- fread(f, select = c("GridID", "year", "Yield", "crop", "gcm"), showProgress = FALSE)
    y <- data.table(GridID = x$GridID, YEAR = as.integer(x$year), YIELDTHA = round(as.numeric(x$Yield) / 1000, 4), CROP = cr,
                    GCM = fifelse(tolower(x$gcm) == "w5e5", "W5E5", sub("^miroc6_", "MIROC6_", x$gcm, ignore.case = TRUE)), SCENARIO = sc)
    fwrite(y, tmp, append = n > 0L, col.names = n == 0L, compress = if (GZ) "gzip" else "none")
    n <- n + nrow(y); crops_done <- c(crops_done, cr); yr <- range(c(yr, y$YEAR), na.rm = TRUE); nmiss <- nmiss + sum(!is.finite(y$YIELDTHA))
    log_msg("  %-9s %-11s %-11s %-11s %10s rows", sow, RUN, sc, cr, format(nrow(y), big.mark = ","))
    rm(x, y); invisible(gc()) }
  if (!n) { unlink(tmp); next }
  file.rename(tmp, of)
  hd <- names(fread(of, nrows = 0))
  checks[[length(checks) + 1L]] <- data.table(sowing_type = sow, run = RUN, SCENARIO = sc, file = of, header_ok = identical(hd, HEAD), rows = n,
    crops = paste(crops_done, collapse = ","), year_min = yr[1], year_max = yr[2], missing_yield = nmiss, size_MB = round(file.size(of) / 1e6, 1))
  log_msg("%s: %s rows, %s, header %s", of, format(n, big.mark = ","), paste(crops_done, collapse = ","), if (identical(hd, HEAD)) "OK" else "WRONG")
}
if (length(checks)) { ck <- rbindlist(checks); cf <- file.path(OUT, "EXPORT_CHECK.csv")
  if (file.exists(cf)) { o <- fread(cf); ck <- rbind(o[!paste(sowing_type, run, SCENARIO) %in% paste(ck$sowing_type, ck$run, ck$SCENARIO)], ck, fill = TRUE) }
  fwrite(ck, cf); print(ck[, .(sowing_type, run, SCENARIO, header_ok, rows, crops, year_min, year_max, missing_yield, size_MB)]) }
log_msg("done: %s", OUT)
