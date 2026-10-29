# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-24 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/94_allocate_practice.R
# =============================================================================
# ALLOCATE THE WATER PRACTICE OF EACH PROVINCE (2026-10-23, request: "list all the practices and which has the lowest MAE in each province, allocate that
# practice, then calibrate with only that practice assigned to each grid"). The practice is NOT a calibration parameter: every province gets exactly one practice
# and keeps it through all later calibration rounds and runs (column irr_mode of the run tables).
#
#   Rscript scripts/94_allocate_practice.R <PKG_ROOT> [--evidence=calibration_db/Rice_practice_evidence.csv] [--crop=Rice]
#                                          [--untested=rainfed|bund] [--tie-pct=0] [--exclude=] [--out=calibration_db/Rice_practice_allocation.csv]
# Input   the long evidence table of 94b_collect_practice_evidence.R (per province and practice: lowest MAE of the tested sets, observed and simulated yield, metrics).
# Rule    the practice with the lowest MAE; practices with the same MAE (within 0.5 kg/ha) are ties and the SIMPLEST wins. --tie-pct=P: among practices within P % of the lowest MAE take the SIMPLEST one (order rainfed < bund < supp250 < supp350
#         < bundsupp250 < bundsupp350 < flood30 < flood50), so a flood is not chosen over bunds for a gain of a few kg/ha. Default 0 = strictly the lowest MAE.
#         --exclude=a,b  practices that must not be allocated (e.g. flood50). WATER=N is a diagnostic and never an option.
# Untested provinces (in the grid lookup / validation but not in the evidence) get --untested (default rainfed = keep the existing calibration).
# Output  one row per province: the MAE, observed and simulated yield of EVERY tested practice side by side, the chosen practice, the irr_mode to use and the
#         number of grid cells. calibration_db/Rice_practice_allocation.csv is the input of 92_irrigation_recalibration.R seed --alloc=...

args <- commandArgs(trailingOnly = TRUE); pos <- args[!startsWith(args, "--")]
if (!length(pos)) stop("usage: Rscript scripts/94_allocate_practice.R <PKG_ROOT> [options]")
PKG <- normalizePath(pos[1]); getarg <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CROP <- getarg("crop", "Rice"); EVF <- getarg("evidence", file.path("calibration_db", sprintf("%s_practice_evidence.csv", CROP))); if (!grepl("^([A-Za-z]:|/)", EVF)) EVF <- file.path(PKG, EVF)
UNT <- getarg("untested", "rainfed"); ALL <- getarg("all", ""); TIE <- as.numeric(getarg("tie-pct", "0")); EXC <- strsplit(getarg("exclude", ""), ",")[[1]]
OUT <- getarg("out", file.path("calibration_db", sprintf("%s_practice_allocation.csv", CROP))); if (!grepl("^([A-Za-z]:|/)", OUT)) OUT <- file.path(PKG, OUT)
ORDER <- c("rainfed", "bund", "supp250", "supp350", "bundsupp250", "bundsupp350", "flood30", "flood50"); MODE <- setNames(ORDER, ORDER)
if (!UNT %in% c("rainfed", "bund")) stop("--untested must be rainfed or bund")
ev <- utils::read.csv(EVF, stringsAsFactors = FALSE); ev <- ev[ev$practice %in% ORDER & !ev$practice %in% EXC, ]
adm <- utils::read.csv(file.path(PKG, "inputs", "lookup", "grid_admin_lookup.csv"), stringsAsFactors = FALSE); cells <- table(adm$region)
vf <- file.path(PKG, "final_package", "validation", "validation_province_detrended.csv")
all_regions <- if (file.exists(vf)) { v <- utils::read.csv(vf, stringsAsFactors = FALSE); sort(unique(v$unit[v$crop == CROP])) } else sort(unique(adm$region))
pr_present <- ORDER[ORDER %in% ev$practice]
res <- do.call(rbind, lapply(all_regions, function(rg) {
  z <- ev[ev$region == rg, ]
  row <- data.frame(region = rg, cells = as.integer(cells[rg]), obs_mean = if (nrow(z)) round(mean(z$obs_mean)) else NA_integer_, stringsAsFactors = FALSE)
  for (p in pr_present) { zz <- z[z$practice == p, ]; row[[paste0("sim_", p)]] <- if (nrow(zz)) zz$sim_mean[1] else NA; row[[paste0("MAE_", p)]] <- if (nrow(zz)) zz$MAE[1] else NA }
  if (!nrow(z)) { row$tested <- FALSE; row$practice <- UNT; row$note <- sprintf("not tested (validation nRMSE below the screening threshold): %s", UNT); return(row) }
  row$tested <- TRUE; lo <- min(z$MAE); cand <- z$practice[z$MAE <= lo * (1 + TIE / 100) + 0.5]      # +0.5 kg/ha: practices with the same MAE (e.g. bund and flood when the flood changes nothing) are ties
  row$practice <- ORDER[ORDER %in% cand][1]; row$note <- if (length(cand) > 1) sprintf("%s: simplest of %s", if (TIE > 0) sprintf("tie within %.0f %%", TIE) else "same MAE", paste(ORDER[ORDER %in% cand], collapse = "/")) else ""
  row }))
if (nzchar(ALL)) {                                                                      # --all=<practice>: ONE practice for every province, whatever the evidence says
  if (!ALL %in% ORDER) stop("--all must be one of: ", paste(ORDER, collapse = ", "))
  res$note <- ifelse(res$tested, sprintf("forced: %s everywhere (lowest-MAE practice was %s)", ALL, res$practice), sprintf("forced: %s everywhere (province not screened)", ALL)); res$practice <- ALL
}
res$irr_mode <- unname(MODE[res$practice]); res$MAE_chosen <- ifelse(res$tested, mapply(function(i) { cn <- paste0("MAE_", res$practice[i]); if (cn %in% names(res)) res[[cn]][i] else NA_real_ }, seq_len(nrow(res))), NA)
res$sim_chosen <- ifelse(res$tested, mapply(function(i) { cn <- paste0("sim_", res$practice[i]); if (cn %in% names(res)) res[[cn]][i] else NA_real_ }, seq_len(nrow(res))), NA)
res$relMAE_chosen_pct <- round(100 * res$MAE_chosen / res$obs_mean)
dir.create(dirname(OUT), recursive = TRUE, showWarnings = FALSE); utils::write.csv(res, OUT, row.names = FALSE)
cat(sprintf("%s: %d provinces (%d cells) | tested %d, untested %d (-> %s)\n", CROP, nrow(res), sum(res$cells, na.rm = TRUE), sum(res$tested), sum(!res$tested), UNT))
tb <- do.call(rbind, lapply(split(res, res$practice), function(z) data.frame(practice = z$practice[1], provinces = nrow(z), cells = sum(z$cells, na.rm = TRUE), irrigated = z$practice[1] %in% c("supp250", "supp350", "bundsupp250", "bundsupp350", "flood30", "flood50"))))
print(tb[order(match(tb$practice, ORDER)), ], row.names = FALSE)
t <- res[res$tested, ]; w <- t$cells
cat(sprintf("tested provinces, cell-weighted: observed %.0f kg/ha | simulated with the allocated practice %.0f | MAE %.0f | provinces with MAE under 20%% / 30%% of observed: %d / %d of %d\n",
            weighted.mean(t$obs_mean, w), weighted.mean(t$sim_chosen, w), weighted.mean(t$MAE_chosen, w), sum(t$relMAE_chosen_pct < 20), sum(t$relMAE_chosen_pct < 30), nrow(t)))
cat("-> ", OUT, "\nnext: Rscript scripts/92_irrigation_recalibration.R seed . --variant=alloc --alloc=", sub(paste0(PKG, "/"), "", OUT, fixed = TRUE), " --top=20 --pick=spread   (or hpc/run_allocated_calibration.sh)\n", sep = "")
