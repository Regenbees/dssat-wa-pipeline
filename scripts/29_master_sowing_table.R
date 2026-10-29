# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-17 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/29_master_sowing_table.R
# =============================================================================
# Master sowing-date table: one row per grid, ONE COLUMN PER CROP, so the sowing
# dates of all crops can be compared at a glance. All pixels are RAINFED, so the
# ISIMIP 2015soc *noirr* calendars are used.
#
# Writes (at the repo root, outside project/):
#   sowing_dates_master.xlsx   sheets: sowing_doy, sowing_calendar,
#                                      planting_window, summary, descriptions
#   sowing_dates_master.csv    (the sowing_doy sheet)
#
#   Rscript scripts/29_master_sowing_table.R [half_window_days]

args <- commandArgs(trailingOnly = TRUE)
HW <- if (length(args) >= 1) as.integer(args[1]) else 20L

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")

cal <- utils::read.csv(file.path(repo, "ISIMIP_CropCalendar", "sowing_dates_2015soc.csv"),
                       stringsAsFactors = FALSE)
cal <- cal[cal$irrigation == "rainfed", ]        # all pixels are rainfed

base <- unique(cal[, c("GridID", "Country", "Lon", "Lat")])
base <- base[order(base$GridID), ]

# ---- sheet 1: sowing day-of-year, one column per crop -----------------------
sow <- base
for (cr in CROPS) {
  cc <- cal[cal$crop == cr, ]
  sow[[cr]] <- cc$planting_day[match(sow$GridID, cc$GridID)]
}

# ---- sheet 2: the same as readable calendar dates ---------------------------
doy_lab <- function(d) ifelse(is.na(d), NA_character_,
  format(as.Date(d - 1, origin = "2001-01-01"), "%d-%b"))   # non-leap reference year
cald <- base
for (cr in CROPS) cald[[cr]] <- doy_lab(sow[[cr]])

# ---- sheet 3: the DSSAT automatic-planting window (sowing +/- HW) -----------
win <- base
for (cr in CROPS) {
  s <- sow[[cr]]
  f <- s - HW; l <- s + HW
  f[!is.na(f) & f < 1] <- 1                       # clamp (never triggers: min sow 32)
  roll <- !is.na(l) & l > 365
  l[roll] <- l[roll] - 365                        # rolls into the next year
  win[[paste0(cr, "_first")]] <- f
  win[[paste0(cr, "_last")]]  <- l
  win[[paste0(cr, "_rolls")]] <- ifelse(is.na(s), NA, roll)
}

# ---- sheet 4: per-crop summary ---------------------------------------------
summ <- do.call(rbind, lapply(CROPS, function(cr) {
  cc <- cal[cal$crop == cr, ]
  p <- cc$planting_day[is.finite(cc$planting_day)]
  data.frame(crop = cr, n_grids = length(p),
             sow_min = min(p), sow_median = stats::median(p), sow_max = max(p),
             sow_min_date = doy_lab(min(p)), sow_median_date = doy_lab(stats::median(p)),
             sow_max_date = doy_lab(max(p)),
             mean_season_days = round(mean(cc$growing_season_length, na.rm = TRUE)),
             window_rolls_past_365 = sum((p + HW) > 365),
             stringsAsFactors = FALSE)
}))

desc <- data.frame(column = c("GridID", "Country", "Lon", "Lat", CROPS,
                              "<crop>_first", "<crop>_last", "<crop>_rolls"),
  description = c("Grid cell ID", "Country (from the ISIMIP sowing table)",
    "Longitude (deg)", "Latitude (deg)",
    rep("Sowing day-of-year (ISIMIP 2015soc, rainfed)", length(CROPS)),
    sprintf("Planting window opens: sowing - %d days (DOY)", HW),
    sprintf("Planting window closes: sowing + %d days (DOY)", HW),
    "TRUE if the window crosses 31 Dec into the next year"),
  stringsAsFactors = FALSE)

out_x <- file.path(repo, "sowing_dates_master.xlsx")
out_c <- file.path(repo, "sowing_dates_master.csv")
utils::write.csv(sow, out_c, row.names = FALSE)
if (requireNamespace("writexl", quietly = TRUE)) {
  writexl::write_xlsx(list(sowing_doy = sow, sowing_calendar = cald,
                           planting_window = win, summary = summ,
                           descriptions = desc), out_x)
  message("Wrote ", out_x)
} else message("writexl not installed - CSV only")
message("Wrote ", out_c)

cat("\n=== sowing day-of-year per crop (rainfed, 2015soc) ===\n")
print(summ[, c("crop", "n_grids", "sow_min", "sow_median", "sow_max",
               "sow_median_date", "mean_season_days", "window_rolls_past_365")],
      row.names = FALSE)
cat("\n=== first rows of the master table ===\n")
print(utils::head(sow, 5), row.names = FALSE)
