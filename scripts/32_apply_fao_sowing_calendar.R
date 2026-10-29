# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-09-28 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/32_apply_fao_sowing_calendar.R
# =============================================================================
# APPLY UPDATED FAO SOWING CALENDAR (2026-09-28 request): merges the user's
# updated FAO_sowing_dates.csv into the sowing pipeline's final-stage output,
# giving FAO's values PRIORITY wherever FAO has an entry for that grid+crop.
# FAO_sowing_dates.csv only covers ~1,457 of the project's 2,359 grids per
# crop (see the coverage report this script prints) - for every grid FAO
# doesn't cover, instead of falling back to the older ISIMIP+World Bank
# calendar (2026-09-28 follow-up request), this INTERPOLATES from the K=5
# nearest grids that FAO DOES cover for that same crop, using the median of
# their sowing_doy/first_doy/last_doy - the exact same KNN gap-filling
# convention already used twice elsewhere in this pipeline
# (30_sowing_window_clean.R for grids with no ISIMIP date at all,
# 31_combine_sowing_sources.R for grids missing an ISIMIP date entirely):
# squared Lon/Lat distance, K=5, median (not mean, for robustness to any
# one neighbour's outlier value). The end result is a calendar that is
# ENTIRELY FAO-derived - direct where FAO has an entry, interpolated from
# FAO's own nearby values everywhere else - with no admixture from the
# older ISIMIP+World Bank source.
#
# FAO_sowing_dates.csv gives a WINDOW (sow.st/sow.end, day-of-year, some
# fractional) rather than a single nominal date - hpc_common.R needs one
# nominal `sowing_doy` per grid+crop (the PDATE baseline BEFORE the
# calibration's own sow_offset sweep is added on top, see
# 36_build_calibration_db.R), so the window's own midpoint is used as that
# nominal date. first_doy/last_doy are kept too (window edges), even though
# hpc_common.R currently only reads sowing_doy - harmless, and useful for
# anyone inspecting the file directly.
#
# FAO_sowing_dates.csv uses a DIFFERENT crop-name convention than the rest of
# this pipeline (Millet/Peanut, not PearlMillet) - translated exactly the way
# R/management_db.R's ISIMIP_CROP map and hpc_common.R's OBS_CROP map already
# do: Millet -> PearlMillet, everything else 1:1. Peanut rows are dropped -
# this project does not model Peanut (config/crops.csv has no Peanut row).
#
#   Rscript scripts/32_apply_fao_sowing_calendar.R [PKG_ROOT] [--knn=5]
#     PKG_ROOT   defaults to hpc_pik/ next to this script's own repo root -
#                pass the deployed package root explicitly when running this
#                against a copy already staged for the cluster.

args <- commandArgs(trailingOnly = TRUE)
pos <- args[!startsWith(args, "--")]
this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
repo_root <- normalizePath(file.path(this_dir, "..", ".."))
PKG_ROOT <- if (length(pos) >= 1) normalizePath(pos[1]) else file.path(repo_root, "hpc_pik")
knn_arg <- grep("^--knn=", args, value = TRUE)
KNN <- if (length(knn_arg)) as.integer(sub("^--knn=", "", knn_arg[1])) else 5L

FAO_F  <- file.path(PKG_ROOT, "inputs", "sowing", "FAO_sowing_dates.csv")
ADM_F  <- file.path(PKG_ROOT, "inputs", "lookup", "grid_admin_lookup.csv")
OUT_F  <- file.path(PKG_ROOT, "inputs", "sowing", "sowing_window_fao_2026.csv")

if (!file.exists(FAO_F)) stop("not found: ", FAO_F)
if (!file.exists(ADM_F)) stop("not found: ", ADM_F)

fao <- utils::read.csv(FAO_F, stringsAsFactors = FALSE)
adm <- utils::read.csv(ADM_F, stringsAsFactors = FALSE)   # authoritative GridID/lon/lat/Country for EVERY project grid

# ---- crop-name translation (Millet -> PearlMillet; Peanut dropped) ---------
CROP_MAP <- c(Maize = "Maize", Rice = "Rice", Cassava = "Cassava",
             Millet = "PearlMillet", Sorghum = "Sorghum")
n_fao_raw <- nrow(fao)
n_peanut  <- sum(fao$crop == "Peanut", na.rm = TRUE)
n_unknown <- sum(!fao$crop %in% names(CROP_MAP) & fao$crop != "Peanut")
if (n_unknown > 0) message("NOTE: ", n_unknown, " FAO row(s) have an unrecognised crop name (not Peanut, not in ",
                          paste(names(CROP_MAP), collapse = "/"), ") - dropped along with Peanut.")
fao <- fao[fao$crop %in% names(CROP_MAP), ]
fao$crop <- unname(CROP_MAP[fao$crop])

# ---- window -> nominal sowing_doy (midpoint), keep the window edges too ---
fao$sowing_doy  <- round((fao$sow.st + fao$sow.end) / 2)
fao$first_doy   <- floor(fao$sow.st)
fao$last_doy    <- ceiling(fao$sow.end)
fao$window_days <- fao$last_doy - fao$first_doy
fao$source      <- "FAO (direct)"
names(fao)[names(fao) == "Long"] <- "Lon"   # match this project's lon/lat naming

CROPS <- unname(CROP_MAP)
out_rows <- list()
for (crop in CROPS) {
  direct <- fao[fao$crop == crop, ]
  direct_ids <- direct$GridID
  gap_ids <- setdiff(adm$GridID, direct_ids)

  interp <- NULL
  if (length(gap_ids) && nrow(direct)) {
    gap_ll <- adm[match(gap_ids, adm$GridID), ]
    interp_rows <- lapply(seq_along(gap_ids), function(i) {
      dd <- (direct$Lon - gap_ll$lon[i])^2 + (direct$Lat - gap_ll$lat[i])^2
      nn <- order(dd)[seq_len(min(KNN, nrow(direct)))]
      data.frame(
        GridID = gap_ids[i], Country = gap_ll$country_shp[i],
        Lon = gap_ll$lon[i], Lat = gap_ll$lat[i], crop = crop,
        sowing_doy = round(stats::median(direct$sowing_doy[nn])),
        first_doy  = round(stats::median(direct$first_doy[nn])),
        last_doy   = round(stats::median(direct$last_doy[nn])),
        window_days = round(stats::median(direct$window_days[nn])),
        source = sprintf("FAO (interpolated, median of %d nearest FAO grids)", length(nn)),
        stringsAsFactors = FALSE)
    })
    interp <- do.call(rbind, interp_rows)
  }

  out_cols <- c("GridID", "Country", "Lon", "Lat", "crop", "sowing_doy", "first_doy", "last_doy", "window_days", "source")
  out_rows[[crop]] <- rbind(direct[, out_cols], interp[, out_cols])
}

out <- do.call(rbind, out_rows)
out <- out[order(out$crop, out$GridID), ]
utils::write.csv(out, OUT_F, row.names = FALSE)

cat(sprintf("FAO calendar: %d row(s) read, %d Peanut row(s) dropped (not a modeled crop), %d row(s) applied after crop-name translation\n",
            n_fao_raw, n_peanut, nrow(fao)))
cat(sprintf("-> %s (%d rows total, every grid now FAO-derived: direct or interpolated from the %d nearest FAO grids)\n\n",
            OUT_F, nrow(out), KNN))

cat("coverage by crop (direct FAO value vs interpolated from nearby FAO grids):\n")
print(table(crop = out$crop, source = ifelse(out$source == "FAO (direct)", "direct", "interpolated")))
