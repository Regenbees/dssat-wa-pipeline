# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-13 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/87_summarize_bisect.R
# =============================================================================
# WEATHER BISECT SUMMARY (2026-10-13): per weather variant, the share of valid (yield > 0) seasons and the mean valid
# yield on the same grid-years. Variants are built by hpc/test_weather_bisect.sh from hist-nat weather with chosen
# columns taken from historicalssp245.
#
#   Rscript scripts/87_summarize_bisect.R <PKG_ROOT> [out=results_bisect] [crop=Maize]

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("usage: Rscript scripts/87_summarize_bisect.R <PKG_ROOT> [out] [crop]")
g <- function(i, d) if (length(args) >= i && nzchar(args[i])) args[i] else d
PKG <- normalizePath(args[1]); OUT <- g(2, "results_bisect"); CROP <- g(3, "Maize")
vs <- list.dirs(file.path(PKG, OUT), recursive = FALSE, full.names = FALSE)
ok <- function(x) is.finite(x) & x > 0
tabs <- list()
for (v in vs) { f <- file.path(PKG, OUT, v, CROP, sprintf("%s_simulated_grid_year.csv.gz", CROP))
  if (file.exists(f)) { d <- utils::read.csv(gzfile(f), stringsAsFactors = FALSE); tabs[[v]] <- d[, c("GridID", "Year", "sim")] } }
if (!length(tabs)) stop("no tables under ", file.path(PKG, OUT))
key <- Reduce(intersect, lapply(tabs, function(d) paste(d$GridID, d$Year)))
cat(sprintf("%s: %d grid-years common to all %d variants\n\n", CROP, length(key), length(tabs)))
r <- do.call(rbind, lapply(names(tabs), function(v) { d <- tabs[[v]]; d <- d[paste(d$GridID, d$Year) %in% key, ]
  data.frame(variant = v, valid_pct = round(100 * mean(ok(d$sim)), 1), mean_valid_kg_ha = round(mean(d$sim[ok(d$sim)])), stringsAsFactors = FALSE) }))
ord <- c("hist-nat", "col_SRAD", "col_TMAX_TMIN", "col_RAIN", "col_SRAD_TMAX_TMIN_RAIN", "col_CO2", "historical")
r <- r[order(match(r$variant, ord, nomatch = 99)), ]
print(r, row.names = FALSE)
cat("\nReading: a variant whose valid share jumps to the historical level contains the column(s) that cause the failure.\n")
