# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/sowing_conditions_summary.R
# =============================================================================
# Summary of the sowing-condition test (sowing_conditions_build.R, PLANT=A, no forced sowing), all cells:
#   share of seasons sown, share sown on the FIRST day of the window (a sign the soil was still wet from the start of the
#   season, not wetted by rain), median sowing day after the window start, share of sown seasons with zero yield;
#   overall, by zone and by country, per cell, and maps of the share sown.
#   Rscript scripts/sowing_conditions_summary.R <package root> [--crop=Maize]
# Writes results_autoplant/sowing_test/: SOWING_TEST_SUMMARY.txt, sowing_test_overall.csv, sowing_test_by_zone.csv,
#   sowing_test_by_country.csv, sowing_test_by_cell.csv.gz, map_pct_sown_shift<k>.png
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CROP <- opt("crop", "Maize")
source(file.path(PKG, "scripts", "hpc_common.R"))
OUT <- file.path(PKG, "results_autoplant", "sowing_test"); RD <- file.path(OUT, CROP)
db <- utils::read.csv(file.path(PKG, "calibration_db", "autoplant", sprintf("%s_sowtest_db.csv", CROP)), stringsAsFactors = FALSE)
zone_of <- function(lat) as.character(cut(lat, c(-Inf, 8, 11, 14, Inf), labels = c("Humid coast (<8N)", "Guinea savanna (8-11N)", "Sudan savanna (11-14N)", "Sahel (>14N)")))

S <- do.call(rbind, lapply(seq_len(nrow(db)), function(i) {
  d <- file.path(RD, "summary_out", db$run_id[i])
  x <- tryCatch(read_summary(d), error = function(e) NULL)
  if (is.null(x)) { message("no Summary.OUT for ", db$run_id[i]); return(NULL) }
  tn <- names(x)[startsWith(names(x), "TNAM")][1]
  pd <- suppressWarnings(as.numeric(x$PDAT)); sd <- suppressWarnings(as.numeric(x$SDAT))
  yr <- floor(sd / 1000); sown <- is.finite(pd) & pd > 0 & floor(pd / 1000) >= yr & floor(pd / 1000) <= yr + 1
  data.frame(run_id = db$run_id[i], GridID = trimws(x[[tn]]), year = yr, sown = sown, pdoy = ifelse(sown, pd %% 1000, NA),
             yield = suppressWarnings(as.numeric(x$HWAM)), stringsAsFactors = FALSE)
}))
# every cell x year of every run: a season with no record in Summary.OUT counts as not sown
full <- expand.grid(run_id = unique(S$run_id), GridID = unique(wv$GridID), year = Y0:Y1, stringsAsFactors = FALSE)
S <- S[!duplicated(S[, c("run_id", "GridID", "year")]), ]
n_rec <- nrow(S); S <- merge(full, S, by = c("run_id", "GridID", "year"), all.x = TRUE)
n_missing <- sum(is.na(S$sown)); S$sown[is.na(S$sown)] <- FALSE
S <- merge(S, db[, c("run_id", "auto_ph2ol", "auto_ph2od", "win_shift")], by = "run_id")
S$first <- wv$first_doy[match(S$GridID, wv$GridID)] + S$win_shift
S$day <- S$pdoy - S$first
i <- match(S$GridID, adm$GridID); S$country <- adm$country_shp[i]; S$zone <- zone_of(adm$lat[i])

agg <- function(by) {
  k <- interaction(S[, c("auto_ph2ol", "auto_ph2od", "win_shift", by)], drop = TRUE, sep = "|")
  do.call(rbind, lapply(split(S, k), function(z) data.frame(z[1, c("auto_ph2ol", "auto_ph2od", "win_shift", by), drop = FALSE],
    seasons = nrow(z), pct_sown = round(100 * mean(z$sown), 1), pct_sown_day0 = round(100 * mean(z$sown & z$day == 0), 1),
    median_day = stats::median(z$day, na.rm = TRUE), pct_zero_yield_of_sown = round(100 * mean(z$yield[z$sown] <= 0, na.rm = TRUE), 1),
    pct_cells_never_sown = round(100 * mean(tapply(z$sown, z$GridID, sum) == 0), 1), row.names = NULL)))
}
ov <- agg(character(0)); zn <- agg("zone"); ct <- agg("country")
o <- function(z) z[do.call(order, z[intersect(c("win_shift", "auto_ph2od", "auto_ph2ol", "zone", "country"), names(z))]), ]
ov <- o(ov); zn <- o(zn); ct <- o(ct)
utils::write.csv(ov, file.path(OUT, "sowing_test_overall.csv"), row.names = FALSE)
utils::write.csv(zn, file.path(OUT, "sowing_test_by_zone.csv"), row.names = FALSE)
utils::write.csv(ct, file.path(OUT, "sowing_test_by_country.csv"), row.names = FALSE)
cell <- aggregate(cbind(pct_sown = sown) ~ GridID + auto_ph2ol + auto_ph2od + win_shift, S, function(v) round(100 * mean(v), 1))
gz <- gzfile(file.path(OUT, "sowing_test_by_cell.csv.gz"), "w"); utils::write.csv(cell, gz, row.names = FALSE); close(gz)

# maps: share of seasons sown per cell, one panel per threshold x depth, one file per window shift
L <- sort(unique(db$auto_ph2ol)); D <- sort(unique(db$auto_ph2od)); pal <- grDevices::hcl.colors(10, "RdYlBu")
for (sh in sort(unique(db$win_shift))) {
  grDevices::png(file.path(OUT, sprintf("map_pct_sown_shift%+d.png", as.integer(sh))), width = 300 * length(D) + 120, height = 230 * length(L) + 60, res = 110)
  graphics::layout(cbind(matrix(seq_len(length(L) * length(D)), length(L), length(D), byrow = TRUE), length(L) * length(D) + 1), widths = c(rep(1, length(D)), 0.25))
  graphics::par(mar = c(1, 1, 2, 0.5), oma = c(0, 0, 2, 0))
  for (l in L) for (d in D) {
    z <- cell[cell$auto_ph2ol == l & cell$auto_ph2od == d & cell$win_shift == sh, ]; j <- match(z$GridID, adm$GridID)
    graphics::plot(adm$lon[j], adm$lat[j], pch = 15, cex = 0.55, col = pal[pmin(10, 1 + floor(z$pct_sown / 10))], asp = 1, axes = FALSE, xlab = "", ylab = "")
    graphics::box(col = "grey80"); graphics::title(sprintf(">= %g %% in top %g cm: %.0f %% sown", l, d, mean(z$pct_sown)), cex.main = 0.85, font.main = 1)
  }
  graphics::par(mar = c(4, 0.5, 4, 3)); graphics::image(1, seq(5, 95, 10), t(seq_len(10)), col = pal, axes = FALSE, xlab = "", ylab = "")
  graphics::axis(4, at = seq(0, 100, 20), las = 1, cex.axis = 0.8); graphics::mtext("% of seasons sown", 4, 2.2, cex = 0.7)
  graphics::mtext(sprintf("%s, no forced sowing, window %+d d", CROP, as.integer(sh)), outer = TRUE, cex = 0.9)
  grDevices::dev.off()
}

tx <- file.path(OUT, "SOWING_TEST_SUMMARY.txt"); sink(tx)
cat(sprintf("Sowing-condition test, %s, W5E5 1979-2017, all cells, PLANT=A (no forced sowing) (Ponraj, %s)\n", CROP, format(Sys.Date())))
cat("pct_sown_day0 = sown on the first day of the window (soil still wet from the season start, not wetted by rain)\n")
cat(sprintf("Seasons expected %d, with a record %d, without a record (counted as not sown) %d\n\n", nrow(full), n_rec, n_missing))
print(ov, row.names = FALSE)
cat("\nBy zone, window shift 0:\n"); print(zn[zn$win_shift == 0, ], row.names = FALSE)
cat("\nBy country: sowing_test_by_country.csv; per cell: sowing_test_by_cell.csv.gz; maps: map_pct_sown_shift*.png\n")
sink(); cat(readLines(tx), sep = "\n")
