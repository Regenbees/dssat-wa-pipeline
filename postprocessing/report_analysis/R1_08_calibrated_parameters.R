# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R1_08_calibrated_parameters.R
# =============================================================================
# R1_08_calibrated_parameters.R - calibrated coefficients by country and crop (Results of Report 1).
# Source: 5_w5e5_final_run/calibration/<Crop>_final_parameters_per_province.csv (one final set per calibration unit, a province;
# provinces with the same name in several countries are one unit) and <Crop>_final_run_database.csv (cells of each unit).
# A unit is assigned to every country in which it has grid cells. Per country and crop the table gives the MEDIAN over its units.
#   Table of genetic coefficients   per crop: the calibrated coefficients (median over units)
#   Table of management factors     per crop: number of units, sowing offset (days), nitrogen factor (median)
#
#   Rscript R1_08_calibrated_parameters.R
# Output: transfer/results_report1/R1_calibrated_parameters_by_unit.csv, R1_calibrated_parameters_by_country.csv,
#   t_calib_genetic.tex and t_calib_mgmt.tex in REPORT_TABLES.

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R1_00_config.R"))
CAL <- file.path(PKG_ROOT, "5_w5e5_final_run", "calibration")
BS <- "\\"
CROP_ORDER <- c("Maize", "Rice", "Sorghum", "PearlMillet", "Cassava")
GEN <- list(Maize = c("P1", "P5", "G2", "G3"), Rice = c("P1", "P2R", "P5", "G1", "G2"), Sorghum = c("P1", "P5", "G1", "G2"),
            PearlMillet = c("P1", "P5", "G1", "G4", "P2R"), Cassava = c("NODWT", "LAXS", "B01ND", "B12ND", "LLIFA", "BR1FX"))
lk <- utils::read.csv(LOOKUP, stringsAsFactors = FALSE, encoding = "UTF-8")

rows <- list()
for (cr in CROP_ORDER) {
  p <- utils::read.csv(file.path(CAL, sprintf("%s_final_parameters_per_province.csv", cr)), stringsAsFactors = FALSE, encoding = "UTF-8")
  d <- utils::read.csv(file.path(CAL, sprintf("%s_final_run_database.csv", cr)), stringsAsFactors = FALSE, encoding = "UTF-8")
  d <- d[, c("region", "target_grid_ids")]
  # cells of each unit -> countries
  ex <- do.call(rbind, lapply(seq_len(nrow(d)), function(i) {
    g <- strsplit(d$target_grid_ids[i], ",")[[1]]; ct <- lk$country[match(g, lk$GridID)]
    t <- table(ct[!is.na(ct)]); if (!length(t)) return(NULL)
    data.frame(region = d$region[i], country = names(t), cells = as.vector(t), stringsAsFactors = FALSE)
  }))
  m <- merge(p, ex, by = "region")
  m$crop <- cr
  rows[[cr]] <- m
}
allp <- do.call(rbind, lapply(rows, function(x) { keep <- c("crop", "region", "country", "cells", "d", "r", "nRMSE", "sow_offset", "fert_factor", unique(unlist(GEN))); for (k in setdiff(keep, names(x))) x[[k]] <- NA; x[, keep] })
)
utils::write.csv(allp, file.path(OUT, "R1_calibrated_parameters_by_unit.csv"), row.names = FALSE)

countries <- sort(unique(allp$country))
med <- function(x) if (all(is.na(x))) NA_real_ else stats::median(x, na.rm = TRUE)
out <- list()
for (cr in CROP_ORDER) for (u in c(countries, "West Africa")) {
  x <- allp[allp$crop == cr & (u == "West Africa" | allp$country == u), ]
  if (u == "West Africa") x <- x[!duplicated(x$region), ]
  if (!nrow(x)) next
  r <- data.frame(crop = cr, country = u, units = length(unique(x$region)), sow_offset = med(x$sow_offset), fert_factor = med(x$fert_factor), stringsAsFactors = FALSE)
  for (g in GEN[[cr]]) r[[g]] <- med(x[[g]])
  out[[length(out) + 1L]] <- r
}
byc <- do.call(rbind, lapply(out, function(r) { for (k in unique(unlist(GEN))) if (is.null(r[[k]])) r[[k]] <- NA; r }))
utils::write.csv(byc, file.path(OUT, "R1_calibrated_parameters_by_country.csv"), row.names = FALSE)

fmt <- function(v) ifelse(is.na(v), "--", ifelse(abs(v) >= 100, sprintf("%.0f", v), ifelse(abs(v) >= 1, sprintf("%.1f", v), sprintf("%.3f", v))))
units <- countries   # West Africa row not shown in the report tables
write_rows <- function(file, cols_of) {
  L <- character(0)
  for (u in units) {
    cl <- unlist(lapply(CROP_ORDER, function(cr) { x <- byc[byc$crop == cr & byc$country == u, ]; if (!nrow(x)) return(rep("--", length(cols_of(cr)))); cols_of(cr, x) }))
    if (u == "West Africa") cl <- paste0(BS, "textbf{", cl, "}")
    L <- c(L, paste0(if (u == "West Africa") paste0(BS, "textbf{West Africa}") else u, " & ", paste(cl, collapse = " & "), " ", BS, BS), paste0(BS, "hline"))
  }
  L[length(L)] <- paste0(L[length(L)], "%")
  writeLines(enc2utf8(L), file, useBytes = TRUE)
}
gen_cols <- function(cr, x = NULL) if (is.null(x)) GEN[[cr]] else vapply(GEN[[cr]], function(g) fmt(x[[g]]), "")
mg_cols <- function(cr, x = NULL) if (is.null(x)) c("n", "o", "f") else c(as.character(x$units), sprintf("%.0f", x$sow_offset), sprintf("%.2f", x$fert_factor))
write_rows(file.path(REPORT_TABLES, "t_calib_genetic.tex"), gen_cols)
write_rows(file.path(REPORT_TABLES, "t_calib_mgmt.tex"), mg_cols)

# ---- calibration performance (province level, at calibration) by country and crop
perf <- list()
for (cr in CROP_ORDER) {
  x <- rows[[cr]]
  for (u in countries) {
    y <- x[x$country == u & !duplicated(paste(x$region, x$country)), ]
    if (!nrow(y)) next
    perf[[length(perf) + 1L]] <- data.frame(crop = cr, country = u, units = nrow(y), d_median = stats::median(y$d, na.rm = TRUE), r_median = stats::median(y$r, na.rm = TRUE),
                                            nrmse_median = stats::median(y$nRMSE, na.rm = TRUE), share_d_above_0.5 = 100 * mean(y$d > 0.5, na.rm = TRUE), stringsAsFactors = FALSE)
  }
}
pf <- do.call(rbind, perf)
utils::write.csv(pf, file.path(OUT, "R1_calibration_performance_by_country.csv"), row.names = FALSE)
L <- character(0)
for (u in countries) {
  cl <- unlist(lapply(CROP_ORDER, function(cr) {
    z <- pf[pf$crop == cr & pf$country == u, ]
    if (!nrow(z)) return(rep("--", 3))
    c(sprintf("%.2f", z$d_median), sprintf("%.2f", z$r_median), sprintf("%.0f", z$nrmse_median))
  }))
  L <- c(L, paste0(u, " & ", paste(cl, collapse = " & "), " ", BS, BS), paste0(BS, "hline"))
}
L[length(L)] <- paste0(L[length(L)], "%")
writeLines(enc2utf8(L), file.path(REPORT_TABLES, "t_calib_perf.tex"), useBytes = TRUE)
log_msg("units by crop: %s", paste(sprintf("%s %d", CROP_ORDER, vapply(CROP_ORDER, function(c) length(unique(allp$region[allp$crop == c])), 1L)), collapse = "; "))
log_msg("done")
