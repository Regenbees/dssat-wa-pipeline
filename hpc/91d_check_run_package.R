# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-23
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/91d_check_run_package.R
# =============================================================================
# CHECK THE RUN PACKAGE AGAINST THE PROJECT RESULTS (2026-11-23): the Summary.OUT of a merged FileX folder, run with the package's own
# DSSAT (run_dssat.sh), compared grid cell by grid cell and year by year with the yields of the report database of the same simulation.
#
#   Rscript scripts/91d_check_run_package.R <PKG_ROOT> <output folder with Summary.OUT> <Crop> <grid-year table> [--result=<csv>]
#   e.g.  ... outputs/A_fixed_sowing_date/standard/w5e5_1979-2017/Sorghum Sorghum database_reports/standard/Sorghum/Sorghum_grid_year_w5e5.csv.gz
# Prints and appends to --result: cells, matched grid-years, % within 1 kg/ha, mean absolute difference. Exit 1 below 99 %.
args <- commandArgs(trailingOnly = TRUE); pos <- args[!startsWith(args, "--")]
if (length(pos) < 4) stop("usage: Rscript scripts/91d_check_run_package.R <PKG_ROOT> <output folder> <Crop> <grid-year table> [--result=<csv>]")
getarg <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
PKG <- normalizePath(pos[1]); OD <- pos[2]; CROP <- pos[3]; TAB <- pos[4]; RES <- getarg("result", NA)
source(file.path(PKG, "R", "pipeline.R")); load_autocal(file.path(PKG, "R"))
yc <- utils::read.csv(file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", CROP)), stringsAsFactors = FALSE)$yield_col[1]
s <- read_summary(OD); s <- s[, nzchar(names(s)), drop = FALSE]; names(s) <- sub("\\.+$", "", names(s))
tn <- names(s)[startsWith(names(s), "TNAM")][1]
hy <- suppressWarnings(as.integer(s$HYEAR)); py <- as.integer(substr(sprintf("%07d", as.integer(s$PDAT)), 1, 4))
a <- data.frame(GridID = trimws(s[[tn]]), year = ifelse(is.finite(hy) & hy > 0, hy, py), pkg = suppressWarnings(as.numeric(s[[yc]])))
w <- utils::read.csv(if (grepl("\\.gz$", TAB)) gzfile(TAB) else TAB, stringsAsFactors = FALSE)
w <- data.frame(GridID = w$GridID, year = as.integer(w$year), project = as.numeric(w$Yield))
m <- merge(a, w, by = c("GridID", "year"))
r <- data.frame(date = format(Sys.time(), "%F %T"), folder = OD, crop = CROP, table = TAB, summary_rows = nrow(a), cells_package = length(unique(a$GridID)),
                cells_table = length(unique(w$GridID)), matched_grid_years = nrow(m),
                within_1kg_pct = round(100 * mean(abs(m$pkg - m$project) <= 1, na.rm = TRUE), 2),
                mean_abs_difference_kg = round(mean(abs(m$pkg - m$project), na.rm = TRUE), 2))
print(r[, -c(1, 2, 4)], row.names = FALSE)
if (!is.na(RES)) utils::write.table(r, RES, sep = ",", row.names = FALSE, col.names = !file.exists(RES), append = file.exists(RES))
quit(status = if (is.finite(r$within_1kg_pct) && r$within_1kg_pct >= 99) 0L else 1L)
