# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-01
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_cassava_sowing_build.R
# =============================================================================
# CASSAVA: HOW MUCH DOES THE PLANTING DATE MATTER? Cassava is in the field for about a year and harvested a fixed number of
# days after planting, so the planting date decides which rains the crop meets in its first months and in which season it
# is harvested. Every province keeps its calibrated best combination (coefficients, nitrogen, density, harvest age) on all
# its cells, W5E5 1979-2017:
#   fixed planting on the calibrated date + --shifts days (default -60,-40,-20,0,20,40,60; PLANT=R)
#   automatic planting (PLANT=F, window = calibrated date +/- --half days, default 20; soil water >= 20 % in the top 5 cm;
#   forced on the last day) - to check whether the cassava model gives yield under automatic planting at all
#   Rscript scripts/autoplant_cassava_sowing_build.R <package root> [--shifts=-60,-40,-20,0,20,40,60] [--half=20]
# Needs calibration_db/autoplant/Cassava_validation_db.csv (autoplant_validation_build.R --crop=Cassava).
# Writes calibration_db/autoplant/Cassava_cassow_db.csv.
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
SH <- as.numeric(strsplit(opt("shifts", "-60,-40,-20,0,20,40,60"), ",")[[1]]); HALF <- as.numeric(opt("half", "20"))
od <- file.path(PKG, "calibration_db", "autoplant")
v <- utils::read.csv(file.path(od, "Cassava_validation_db.csv"), stringsAsFactors = FALSE)
fx <- do.call(rbind, lapply(SH, function(s) { z <- v; z$base_run <- v$run_id; z$variant <- sprintf("fixed %+d d", as.integer(s)); z$plant_shift <- s
  z$sow_offset <- z$sow_offset + s; z$run_id <- sprintf("CSW_%03d_%s%02d", seq_len(nrow(v)), ifelse(s < 0, "m", "p"), as.integer(abs(s))); z$auto_plant <- ""; z }))
au <- v; au$base_run <- v$run_id; au$variant <- sprintf("automatic +/-%g d", HALF); au$plant_shift <- 0
au$run_id <- sprintf("CSW_%03d_auto", seq_len(nrow(v))); au$auto_plant <- "F"
db <- rbind(fx, au)
db$auto_ph2ol <- 20; db$auto_ph2ou <- 100; db$auto_ph2od <- 5; db$auto_pstmn <- 10; db$auto_pstmx <- 40; db$auto_window_half <- HALF; db$win_shift <- 0
utils::write.csv(db, file.path(od, "Cassava_cassow_db.csv"), row.names = FALSE)
cat(sprintf("Cassava: %d provinces x (%d fixed planting dates + automatic) = %d runs (province cells only)\n", nrow(v), length(SH), nrow(db)))
