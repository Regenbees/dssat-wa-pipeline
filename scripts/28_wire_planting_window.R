# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-07-19 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/28_wire_planting_window.R
# =============================================================================
# Wire the ISIMIP 2015soc sowing dates into the per-grid inputs and build the
# automatic-planting WINDOW used by DSSAT.
#
#   planting.csv            plant_doy   = ISIMIP rainfed planting_day
#   automatic_management    PFRST       = sowing - 20 days   (YYDDD)
#                           PLAST       = sowing + 20 days   (YYDDD, rolls into
#                                         the next year when > 365)
#                           PH2OL 10, PH2OU 100, PH2OD 5, PSTMX 40, PSTMN 10
#                           (as in the DSSAT-GUI file GRID0000.MZX: shallow 5 cm,
#                            permissive 10% lower limit -- dry area, 50 km grid)
#   simulation_controls     PLANT = F   (automatic, force planting on last day of
#                                        window -> a crop every season)
#                           FERTI = D   (days after planting) where N is applied
#   fertilizer.csv          app1_FDAP = 0  (basal, at planting)
#
#   Rscript scripts/28_wire_planting_window.R [half_window_days]

args <- commandArgs(trailingOnly = TRUE)
HW <- if (length(args) >= 1) as.integer(args[1]) else 20L   # +/- days

this_dir <- dirname(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[1]))
root <- normalizePath(file.path(this_dir, "..")); repo <- normalizePath(file.path(root, ".."))
source(file.path(root, "R", "management_db.R"))   # read_input_csv (keeps codes as text)
proj <- file.path(repo, "project")
CROPS <- c("Maize", "Rice", "Cassava", "PearlMillet", "Sorghum")

# planting-window soil water / temperature conditions (from the GUI file)
PH2OL <- 10; PH2OU <- 100; PH2OD <- 5; PSTMX <- 40; PSTMN <- 10

# Sowing dates, best source first:
#   1. sowing_window_combined.csv  (script 31: ISIMIP grid date clamped into the
#      World Bank/JRC observed window -- the two sources combined)
#   2. sowing_window_master.csv    (script 30: latitude-rule cleaning only)
#   3. the raw ISIMIP 2015soc rainfed calendar
cln <- file.path(repo, "sowing_window_combined.csv")
if (!file.exists(cln)) cln <- file.path(repo, "sowing_window_master.csv")
if (file.exists(cln)) {
  cal <- utils::read.csv(cln, stringsAsFactors = FALSE)
  cal$planting_day <- cal$sowing_doy
  message("Using sowing dates: ", basename(cln))
} else {
  cal <- utils::read.csv(file.path(repo, "ISIMIP_CropCalendar", "sowing_dates_2015soc.csv"),
                         stringsAsFactors = FALSE)
  cal <- cal[cal$irrigation == "rainfed", ]
  message("Using RAW ISIMIP sowing dates (cleaned master not found)")
}

.yyddd <- function(year, doy) sprintf("%02d%03d", year %% 100, doy)

for (crop in CROPS) {
  cd <- file.path(proj, crop)
  pl <- read_input_csv(file.path(cd, "planting.csv"))
  am <- read_input_csv(file.path(cd, "automatic_management.csv"))
  sc <- read_input_csv(file.path(cd, "simulation_controls.csv"))
  fe <- read_input_csv(file.path(cd, "fertilizer.csv"))
  sy <- as.integer(sc$start_year[1])

  cc <- cal[cal$crop == crop, ]
  sow <- cc$planting_day[match(pl$grid_id, cc$GridID)]

  # 1. planting date
  pl$plant_doy <- ifelse(is.finite(sow), as.integer(sow), pl$plant_doy)

  # 2. planting window (YYDDD), rolling into the next year past 365.
  #    Use the window carried by the master where it has one -- for the combined
  #    master that is the World Bank/JRC OBSERVED sowing window (median 50 d,
  #    range 30-101), which is better than assuming +/-HW.
  if (all(c("first_doy", "last_doy") %in% names(cc))) {
    first <- cc$first_doy[match(pl$grid_id, cc$GridID)]
    last  <- cc$last_doy[match(pl$grid_id, cc$GridID)]
    win_src <- "master (observed) window"
  } else {
    first <- sow - HW; last <- sow + HW
    win_src <- sprintf("+/-%d d", HW)
  }
  fy <- rep(sy, length(sow)); ly <- rep(sy, length(sow))
  roll_fwd <- is.finite(last) & last > 365
  last[roll_fwd] <- last[roll_fwd] - 365; ly[roll_fwd] <- sy + 1L
  clamp_back <- is.finite(first) & first < 1          # would precede SDATE -> clamp
  first[clamp_back] <- 1L
  for (cc2 in c("PFRST", "PLAST")) am[[cc2]] <- as.character(am[[cc2]])
  ok <- is.finite(sow)
  am$PFRST[ok] <- .yyddd(fy[ok], first[ok])
  am$PLAST[ok] <- .yyddd(ly[ok], last[ok])
  am$PH2OL[ok] <- PH2OL; am$PH2OU[ok] <- PH2OU; am$PH2OD[ok] <- PH2OD
  am$PSTMX[ok] <- PSTMX; am$PSTMN[ok] <- PSTMN

  # 3. simulation controls. PLANT=R (reported date) for EVERY crop -- automatic
  #    planting is not used: the calibration varies the sowing date explicitly in
  #    10-day steps across each grid's window, which cannot be done while DSSAT
  #    picks the date itself. (Cassava could never use automatic planting anyway:
  #    the MANIHOT model records no yield under it -- verified 0/25 vs 25/25.)
  #    PFRST/PLAST are still written, but DSSAT ignores them when PLANT=R.
  sc$PLANT <- "R"
  sc$HARVS <- if (crop == "Cassava") "R" else "M"   # cassava: no maturity
  famn <- suppressWarnings(as.numeric(fe$app1_FAMN))
  has_n <- is.finite(famn) & famn > 0
  hn <- has_n[match(sc$grid_id, fe$grid_id)]
  sc$FERTI <- ifelse(hn, "D", "N")
  sc$NITRO <- ifelse(hn, "Y", "N")

  # 4. fertiliser basal at planting
  fe$app1_FDAP[has_n] <- 0

  utils::write.csv(pl, file.path(cd, "planting.csv"), row.names = FALSE)
  utils::write.csv(am, file.path(cd, "automatic_management.csv"), row.names = FALSE)
  utils::write.csv(sc, file.path(cd, "simulation_controls.csv"), row.names = FALSE)
  utils::write.csv(fe, file.path(cd, "fertilizer.csv"), row.names = FALSE)

  message(sprintf("%-12s sow %d-%d  window %s..%s [%s]  rolled=%d  FERTI=D:%d  PLANT=%s/HARVS=%s",
    crop, min(sow, na.rm = TRUE), max(sow, na.rm = TRUE),
    min(am$PFRST[ok]), max(am$PLAST[ok]), win_src, sum(roll_fwd, na.rm = TRUE),
    sum(hn, na.rm = TRUE), sc$PLANT[1], sc$HARVS[1]))
}
cat("\nDone. planting.csv / automatic_management.csv / simulation_controls.csv / fertilizer.csv updated.\n")
