# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-01
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_window_cell.R
# =============================================================================
# AUTOMATIC-SOWING SETTING FOR EVERY GRID CELL (no new simulation; reads the window-tuning runs, where every cell was
# simulated with all candidates: check depth x soil water x window shift). Sowing is always PLANT=F: on the first day in
# the window that meets the soil condition, else on the LAST day of the window (forced).
#   calibration choice  highest R2 of the cell against its reported yield (at least 8 matched years), among candidates
#                       whose |PBIAS| is at most --max-bias-increase (default 10) points above the fixed date's; cells with
#                       too few observations take their province's choice (highest pooled R2), else the most frequent
#   adaptation choice   highest mean simulated yield of the cell, W5E5 1979-2017, failed seasons counted as zero (every cell)
#   split-sample check  the calibration choice made on odd years and validated on even years (and the reverse), next to
#                       the same check for one choice per province, both against the fixed date on the same years
#   Rscript scripts/autoplant_window_cell.R <package root> [--crop=Maize] [--set=window] [--cores=16] [--max-bias-increase=10]
#   --set: run set of the window tuning (window = half-width 15 with shifts; window_sym = half-width 10/20, no shift)
# Writes results_autoplant/<set>/<Crop>/cell/: CELL_AUTOSOW_<Crop>.csv (setting of every cell), CELL_WINDOW_SUMMARY.txt,
#   cell_assembled_by_zone.csv, cell_crossval.csv
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CROP <- opt("crop", "Maize"); CORES <- as.integer(opt("cores", Sys.getenv("SLURM_CPUS_PER_TASK", "4"))); MAXB <- as.numeric(opt("max-bias-increase", "10"))
SET <- opt("set", "window")
source(file.path(PKG, "scripts", "hpc_common.R"))
RD <- file.path(PKG, "results_autoplant", SET, CROP); VD <- file.path(PKG, "results_autoplant", "validation", "fixed_date", CROP)
OUT <- file.path(RD, "cell"); dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
od <- file.path(PKG, "calibration_db", "autoplant")
v <- utils::read.csv(file.path(od, sprintf("%s_validation_db.csv", CROP)), stringsAsFactors = FALSE)
w <- utils::read.csv(file.path(od, sprintf("%s_%s_db.csv", CROP, SET)), stringsAsFactors = FALSE)
if (!"auto_window_half" %in% names(w)) w$auto_window_half <- 15
w$combo <- sprintf("%g cm >= %g %%, window +/-%g d, shift %+d d", w$auto_ph2od, w$auto_ph2ol, w$auto_window_half, as.integer(w$win_shift))
cmb <- unique(w[, c("combo", "auto_ph2od", "auto_ph2ol", "auto_window_half", "win_shift")])
obs <- load_obs(); YC <- if ("yield_col" %in% names(w)) w$yield_col[1] else "HWAM"

# ---- every season of every candidate and of the fixed date -----------------------------------------------------------
rd <- function(dir, rid) {
  s <- tryCatch(collect_rows(file.path(dir, "summary_out", rid), YC), error = function(e) NULL)
  if (is.null(s) || !nrow(s)) return(NULL)
  data.frame(run_id = rid, GridID = s$GridID, Year = s$Year, sim = s$sim, PDOY = s$PDOY, stringsAsFactors = FALSE)
}
message(sprintf("reading %d candidate runs and %d fixed-date runs on %d cores ...", nrow(w), nrow(v), CORES))
C <- do.call(rbind, parallel::mclapply(w$run_id, function(r) rd(RD, r), mc.cores = CORES))
Fx <- do.call(rbind, parallel::mclapply(unique(w$base_run), function(r) rd(VD, r), mc.cores = CORES))
Fx <- Fx[Fx$GridID %in% unique(C$GridID), ]                      # same cells as the candidates (rice: non-irrigated only)
C <- merge(C, w[, c("run_id", "base_run", "combo", "win_shift", "auto_window_half")], by = "run_id")
Fx$base_run <- Fx$run_id
for (nm in c("C", "Fx")) {
  z <- get(nm)
  z$failed <- !is.finite(z$sim) | z$sim <= 0
  z$y <- ifelse(z$failed, 0, z$sim)
  z$yield <- obs$yield[match(paste(z$GridID, z$Year), paste(obs$GridID, obs$Year))]
  z$region <- adm$region[match(z$GridID, adm$GridID)]
  assign(nm, z)
}
CTRW <- if ("auto_window_center" %in% names(w)) tolower(w$auto_window_center[1]) else "calibrated"   # 2026-11-05: fao or calibrated centre
C$cal_doy <- pmax(1L, pmin(365L, as.integer(wv$sowing_doy[match(C$GridID, wv$GridID)] + if (CTRW == "fao") 0 else v$sow_offset[match(C$base_run, v$run_id)])))
C$forced <- is.finite(C$PDOY) & C$PDOY >= C$cal_doy + C$win_shift + C$auto_window_half
zone_of <- function(g) { lat <- adm$lat[match(g, adm$GridID)]
  as.character(cut(lat, c(-Inf, 8, 11, 14, Inf), labels = c("Humid coast (<8N)", "Guinea savanna (8-11N)", "Sudan savanna (11-14N)", "Sahel (>14N)"))) }
message(sprintf("%d candidate seasons; %d cells", nrow(C), length(unique(C$GridID))))

sc <- function(z) { m <- z[is.finite(z$yield) & !z$failed, ]
  if (nrow(m) < 3) return(c(n_years = length(unique(m$Year)), R2 = NA, PBIAS = NA))
  k <- metrics_of(m$sim, m$yield); c(n_years = length(unique(m$Year)), R2 = k[["R2"]], PBIAS = k[["PBIAS"]]) }
score_by <- function(z, key) { s <- lapply(split(z, z[[key]]), sc); data.frame(key = names(s), do.call(rbind, s), stringsAsFactors = FALSE) }

# calibration choice on the given years: per cell (>= min_years), else province, else most frequent
choose_cal <- function(years, min_years) {
  z <- C[C$Year %in% years, ]; f <- Fx[Fx$Year %in% years, ]
  fb_cell <- score_by(f, "GridID"); fb_reg <- score_by(f, "region")
  pick <- function(q, fb) {                      # q: one unit's candidates (combo, R2, PBIAS)
    pf <- fb; ok <- if (is.finite(pf)) is.finite(q$PBIAS) & abs(q$PBIAS) <= abs(pf) + MAXB else rep(TRUE, nrow(q))
    if (!any(ok)) ok <- rep(TRUE, nrow(q)); q <- q[ok & is.finite(q$R2), ]; if (!nrow(q)) NA_character_ else q$combo[which.max(q$R2)] }
  cell <- do.call(rbind, lapply(split(z, z$GridID), function(q) { s <- score_by(q, "combo"); names(s)[1] <- "combo"
    if (max(s$n_years) < min_years) return(NULL)
    data.frame(GridID = q$GridID[1], combo = pick(s[s$n_years >= min_years, ], fb_cell$PBIAS[match(q$GridID[1], fb_cell$key)])) }))
  reg <- do.call(rbind, lapply(split(z, z$region), function(q) { s <- score_by(q, "combo"); names(s)[1] <- "combo"
    if (max(s$n_years) < min_years) return(NULL)
    data.frame(region = q$region[1], combo = pick(s[s$n_years >= min_years, ], fb_reg$PBIAS[match(q$region[1], fb_reg$key)])) }))
  cells <- unique(C[, c("GridID", "region")])
  cells$combo_cell <- cell$combo[match(cells$GridID, cell$GridID)]
  cells$combo_province <- reg$combo[match(cells$region, reg$region)]
  top <- names(sort(table(c(cell$combo, reg$combo)), decreasing = TRUE))[1]
  cells$combo_province[is.na(cells$combo_province)] <- top
  cells$chosen_by <- ifelse(!is.na(cells$combo_cell), "cell: highest R2", ifelse(cells$combo_province == top & !cells$region %in% reg$region, "most frequent", "province: highest R2"))
  cells$combo_cell[is.na(cells$combo_cell)] <- cells$combo_province[is.na(cells$combo_cell)]
  cells
}
pick_seasons <- function(ch, col, years = NULL) { z <- if (is.null(years)) C else C[C$Year %in% years, ]; z[paste(z$GridID, z$combo) %in% paste(ch$GridID, ch[[col]]), ] }
ev <- function(z) { m <- z[is.finite(z$yield) & !z$failed, ]; k <- metrics_of(m$sim, m$yield)
  dp <- vapply(split(m, m$region), function(q) if (nrow(q) >= 8) metrics_of(q$sim, q$yield)[["d"]] else NA_real_, 0)
  data.frame(seasons = nrow(z), pct_forced = if ("forced" %in% names(z)) round(100 * mean(z$forced), 1) else 0, pct_failed = round(100 * mean(z$failed), 1),
             mean_yield = round(mean(z$y)), pairs = nrow(m), R2 = round(k[["R2"]], 3), r = round(k[["r"]], 3), d = round(k[["d"]], 3),
             NSE = round(k[["NSE"]], 3), nRMSE = round(k[["nRMSE"]], 1), PBIAS = round(k[["PBIAS"]], 1), d_median_province = round(stats::median(dp, na.rm = TRUE), 3)) }

# ---- 1 calibration choice on all years + assembled validation -------------------------------------------------------
cal <- choose_cal(sort(unique(C$Year)), 8)
Acell <- pick_seasons(cal, "combo_cell"); Aprov <- pick_seasons(cal, "combo_province")
ov <- rbind(cbind(version = "fixed date", ev(Fx)), cbind(version = "auto, one setting per province", ev(Aprov)), cbind(version = "auto, one setting per cell", ev(Acell)))
for (nm in c("Fx", "Acell")) { z <- get(nm); z$zone <- zone_of(z$GridID); assign(nm, z) }
zn <- do.call(rbind, lapply(sort(unique(Fx$zone)), function(zz) rbind(cbind(zone = zz, version = "fixed date", ev(Fx[Fx$zone == zz, ])),
                                                                     cbind(zone = zz, version = "auto per cell", ev(Acell[Acell$zone == zz, ])))))
utils::write.csv(zn, file.path(OUT, "cell_assembled_by_zone.csv"), row.names = FALSE)

# ---- 2 adaptation choice: highest mean yield per cell ---------------------------------------------------------------
my <- stats::aggregate(y ~ GridID + combo, C, mean)
ad <- do.call(rbind, lapply(split(my, my$GridID), function(q) q[which.max(q$y), ]))
fy <- tapply(Fx$y, Fx$GridID, mean)
cal$combo_adapt <- ad$combo[match(cal$GridID, ad$GridID)]
cal$yield_adapt <- round(ad$y[match(cal$GridID, ad$GridID)])
cal$yield_fixed <- round(fy[cal$GridID])
cy <- my$y[match(paste(cal$GridID, cal$combo_cell), paste(my$GridID, my$combo))]; cal$yield_calib <- round(cy)
Aad <- pick_seasons(cal, "combo_adapt"); Aad$zone <- zone_of(Aad$GridID)

# ---- 3 split-sample check: per cell and per province, against the fixed date ------------------------------------------
yrs <- sort(unique(C$Year)); odd <- yrs[yrs %% 2 == 1]; even <- yrs[yrs %% 2 == 0]
cv <- do.call(rbind, lapply(list(A = list(odd, even), B = list(even, odd)), function(f) {
  ch <- choose_cal(f[[1]], 4)
  rbind(cbind(version = "fixed date", ev(Fx[Fx$Year %in% f[[2]], ])),
        cbind(version = "auto per province (held-out)", ev(pick_seasons(ch, "combo_province", f[[2]]))),
        cbind(version = "auto per cell (held-out)", ev(pick_seasons(ch, "combo_cell", f[[2]])))) }))
cv$fold <- rep(c("A: chosen on odd, validated on even years", "B: chosen on even, validated on odd years"), each = 3)
utils::write.csv(cv, file.path(OUT, "cell_crossval.csv"), row.names = FALSE)

# ---- setting of every cell ---------------------------------------------------------------------------------------------
pc <- cmb[match(cal$combo_cell, cmb$combo), ]; pa <- cmb[match(cal$combo_adapt, cmb$combo), ]
out <- data.frame(GridID = cal$GridID, region = cal$region, validation_run = C$base_run[match(cal$GridID, C$GridID)],
                  calib_depth_cm = pc$auto_ph2od, calib_soil_water_pct = pc$auto_ph2ol, calib_window_half_days = pc$auto_window_half,
                  calib_window_shift_days = pc$win_shift, calib_chosen_by = cal$chosen_by,
                  adapt_depth_cm = pa$auto_ph2od, adapt_soil_water_pct = pa$auto_ph2ol, adapt_window_half_days = pa$auto_window_half,
                  adapt_window_shift_days = pa$win_shift,
                  mean_yield_fixed = cal$yield_fixed, mean_yield_calib = cal$yield_calib, mean_yield_adapt = cal$yield_adapt,
                  sow_offset = v$sow_offset[match(C$base_run[match(cal$GridID, C$GridID)], v$run_id)])
out$window_center <- CTRW
out$window <- if (CTRW == "fao") "FAO sowing date (sowing file, no sow_offset) + window shift, +/- window half-width; soil water over the depth; forced on the last day" else
  "calibrated sowing date (sowing file + sow_offset) + window shift, +/- window half-width; soil water over the depth; forced on the last day"
utils::write.csv(out, file.path(OUT, sprintf("CELL_AUTOSOW_%s.csv", CROP)), row.names = FALSE)

mcv <- function(ver, col) mean(cv[[col]][cv$version == ver])
tx <- file.path(OUT, "CELL_WINDOW_SUMMARY.txt"); sink(tx)
cat(sprintf("Automatic-sowing setting for every grid cell, %s, W5E5 1979-2017, run set %s (Ponraj, %s)\n", CROP, SET, format(Sys.Date())))
cat(sprintf("Candidates: depth %s cm x soil water %s %% x window +/- %s days x shift %s days around the %s sowing date.\n", paste(sort(unique(w$auto_ph2od)), collapse = "/"), paste(sort(unique(w$auto_ph2ol)), collapse = "/"), paste(sort(unique(w$auto_window_half)), collapse = "/"), paste(sort(unique(w$win_shift)), collapse = "/"), if (CTRW == "fao") "FAO" else "calibrated"))
cat("Sowing: first day in the window meeting the soil condition, else the last day of the window (forced).\n")
cat(sprintf("Calibration choice: highest R2 per cell (>= 8 matched years; |PBIAS| at most %g points above the fixed date). Adaptation choice: highest mean yield per cell.\n\n", MAXB))
cat("Calibration choice made by:\n"); print(table(cal$chosen_by))
cat("\n1. Assembled result on all years (in-sample for the auto versions):\n"); print(ov, row.names = FALSE)
cat("\n2. Split-sample check (held-out years):\n"); print(cv[, c("fold", "version", "pairs", "R2", "r", "d", "NSE", "PBIAS", "d_median_province")], row.names = FALSE)
cat(sprintf("\n   mean of both folds: fixed d %.3f R2 %.3f | per province d %.3f R2 %.3f | per cell d %.3f R2 %.3f\n",
            mcv("fixed date", "d"), mcv("fixed date", "R2"), mcv("auto per province (held-out)", "d"), mcv("auto per province (held-out)", "R2"),
            mcv("auto per cell (held-out)", "d"), mcv("auto per cell (held-out)", "R2")))
cat("\n3. By zone, calibration choice per cell (all years):\n"); print(zn[, c("zone", "version", "pct_forced", "pct_failed", "mean_yield", "d", "r", "R2", "PBIAS")], row.names = FALSE)
ya <- c(All = mean(Aad$y), tapply(Aad$y, Aad$zone, mean)); yf <- c(All = mean(Fx$y), tapply(Fx$y, Fx$zone, mean)); yc <- c(All = mean(Acell$y), tapply(Acell$y, Acell$zone, mean))
cat("\n4. Adaptation choice (highest yield per cell), mean yield kg/ha:\n")
print(data.frame(zone = names(ya), fixed_date = round(yf[names(ya)]), auto_calibration = round(yc[names(ya)]), auto_adaptation = round(ya),
                 adaptation_vs_fixed_pct = round(100 * (ya / yf[names(ya)] - 1), 1), forced_pct = round(100 * c(mean(Aad$forced), tapply(Aad$forced, Aad$zone, mean)), 1)), row.names = FALSE)
cat("\nCalibration settings chosen (cells): depth and soil water x window (half-width / shift, days)\n"); print(table(paste0(out$calib_depth_cm, " cm >= ", out$calib_soil_water_pct, " %"), paste0("+/-", out$calib_window_half_days, " ", sprintf("%+d", as.integer(out$calib_window_shift_days)))))
cat("\nAdaptation settings chosen (cells):\n"); print(table(paste0(out$adapt_depth_cm, " cm >= ", out$adapt_soil_water_pct, " %"), paste0("+/-", out$adapt_window_half_days, " ", sprintf("%+d", as.integer(out$adapt_window_shift_days)))))
cat(sprintf("\nSetting of every cell: CELL_AUTOSOW_%s.csv\n", CROP))
sink(); cat(readLines(tx), sep = "\n")
