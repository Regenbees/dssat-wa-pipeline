# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-01
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_cassava_sowing_summary.R
# =============================================================================
# Summary of the cassava planting-date test (autoplant_cassava_sowing_build.R): for every planting variant (fixed planting
# -60..+60 days around the calibrated date, and automatic planting) - mean fresh-root yield of all cells (failed seasons =
# 0), share of failed seasons, change against the calibrated date, accuracy against the reported yield (pooled R2, r, d,
# PBIAS; failed seasons left out), by zone, and the best planting shift per province by R2 and by yield.
#   Rscript scripts/autoplant_cassava_sowing_summary.R <package root>
# Writes results_autoplant/cassava_sowing/Cassava/: CASSAVA_SOWING_SUMMARY.txt, cassava_variants.csv, cassava_by_zone.csv,
#   cassava_best_shift_by_province.csv
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
CROP <- "Cassava"
source(file.path(PKG, "scripts", "hpc_common.R"))
RD <- file.path(PKG, "results_autoplant", "cassava_sowing", CROP)
db <- utils::read.csv(file.path(PKG, "calibration_db", "autoplant", "Cassava_cassow_db.csv"), stringsAsFactors = FALSE)
yc <- db$yield_col[1]; obs <- load_obs()
rd <- function(rid) { s <- tryCatch(collect_rows(file.path(RD, "summary_out", rid), yc), error = function(e) NULL)
  if (is.null(s) || !nrow(s)) return(NULL); data.frame(run_id = rid, GridID = s$GridID, Year = s$Year, sim = s$sim, stringsAsFactors = FALSE) }
S <- do.call(rbind, parallel::mclapply(db$run_id, rd, mc.cores = as.integer(Sys.getenv("SLURM_CPUS_PER_TASK", "4"))))
S <- merge(S, db[, c("run_id", "base_run", "variant", "plant_shift", "region")], by = "run_id")
S$failed <- !is.finite(S$sim) | S$sim <= 0; S$y <- ifelse(S$failed, 0, S$sim)
S$yield <- obs$yield[match(paste(S$GridID, S$Year), paste(obs$GridID, obs$Year))]
lat <- adm$lat[match(S$GridID, adm$GridID)]
S$zone <- as.character(cut(lat, c(-Inf, 8, 11, 14, Inf), labels = c("Humid coast (<8N)", "Guinea savanna (8-11N)", "Sudan savanna (11-14N)", "Sahel (>14N)")))
S$cell_region <- adm$region[match(S$GridID, adm$GridID)]
ev <- function(z) { m <- z[is.finite(z$yield) & !z$failed, ]
  k <- if (nrow(m) >= 10) metrics_of(m$sim, m$yield) else stats::setNames(rep(NA_real_, 8), c("R2", "r", "d", "MAE", "RMSE", "nRMSE", "NSE", "PBIAS"))
  data.frame(seasons = nrow(z), mean_yield = round(mean(z$y)), pct_failed = round(100 * mean(z$failed), 1), pairs = nrow(m),
             R2 = round(k[["R2"]], 3), r = round(k[["r"]], 3), d = round(k[["d"]], 3), PBIAS = round(k[["PBIAS"]], 1)) }
is_auto <- !is.na(db$auto_plant) & as.character(db$auto_plant) %in% c("F", "FALSE")          # read.csv: "" -> NA, "F" -> FALSE
vars <- unique(db$variant[order(is_auto, db$plant_shift)])
V <- do.call(rbind, lapply(vars, function(x) cbind(variant = x, ev(S[S$variant == x, ]))))
y0 <- V$mean_yield[V$variant == "fixed +0 d"]; V$yield_change_pct <- round(100 * (V$mean_yield / y0 - 1), 1)
Z <- do.call(rbind, lapply(sort(unique(S$zone)), function(zz) do.call(rbind, lapply(vars, function(x) cbind(zone = zz, variant = x, ev(S[S$zone == zz & S$variant == x, ]))))))
utils::write.csv(V, file.path(RD, "cassava_variants.csv"), row.names = FALSE); utils::write.csv(Z, file.path(RD, "cassava_by_zone.csv"), row.names = FALSE)

# best fixed planting shift per province (own cells): by R2 against reported yield, and by mean yield
F <- S[grepl("^fixed", S$variant) & S$cell_region == S$region, ]
P <- do.call(rbind, lapply(split(F, F$region), function(z) {
  s <- do.call(rbind, lapply(split(z, z$plant_shift), function(q) { m <- q[is.finite(q$yield) & !q$failed, ]
    data.frame(shift = q$plant_shift[1], mean_yield = mean(q$y), n_years = length(unique(m$Year)), R2 = if (nrow(m) >= 8) metrics_of(m$sim, m$yield)[["R2"]] else NA) }))
  data.frame(region = z$region[1], best_shift_R2 = if (any(is.finite(s$R2))) s$shift[which.max(s$R2)] else NA, R2_at_0 = s$R2[s$shift == 0],
             R2_best = suppressWarnings(max(s$R2, na.rm = TRUE)), best_shift_yield = s$shift[which.max(s$mean_yield)],
             yield_at_0 = round(s$mean_yield[s$shift == 0]), yield_best = round(max(s$mean_yield)),
             yield_range_pct = round(100 * (max(s$mean_yield) - min(s$mean_yield)) / s$mean_yield[s$shift == 0], 1)) }))
utils::write.csv(P, file.path(RD, "cassava_best_shift_by_province.csv"), row.names = FALSE)

tx <- file.path(RD, "CASSAVA_SOWING_SUMMARY.txt"); sink(tx)
cat(sprintf("Cassava: how much the planting date matters, W5E5 1979-2017, calibrated best combinations on all cells (Ponraj, %s)\n", format(Sys.Date())))
cat(sprintf("Yield = fresh roots (%s); harvest at the calibrated age after planting. Observed yield: %s\n\n", yc, Sys.getenv("OBS_FILE", "observations_dedup.csv")))
cat("All cells:\n"); print(V, row.names = FALSE)
cat("\nBy zone:\n"); print(Z[, c("zone", "variant", "mean_yield", "pct_failed", "pairs", "R2", "d", "PBIAS")], row.names = FALSE)
cat(sprintf("\nPer province (%d with >= 8 observed years): best fixed shift by R2:\n", sum(is.finite(P$best_shift_R2)))); print(table(P$best_shift_R2))
cat("best fixed shift by mean yield:\n"); print(table(P$best_shift_yield))
cat(sprintf("Yield range across the planting dates, as %% of the calibrated date's yield: median %.0f %% (10th-90th percentile %.0f-%.0f %%)\n",
            stats::median(P$yield_range_pct, na.rm = TRUE), stats::quantile(P$yield_range_pct, .1, na.rm = TRUE), stats::quantile(P$yield_range_pct, .9, na.rm = TRUE)))
au <- V[grepl("^automatic", V$variant), ]
cat(sprintf("\nAutomatic planting: failed seasons %.1f %% against %.1f %% at the calibrated fixed date -> %s\n", au$pct_failed, V$pct_failed[V$variant == "fixed +0 d"],
            if (au$pct_failed > V$pct_failed[V$variant == "fixed +0 d"] + 10) "the cassava model does NOT work under automatic planting; use fixed dates (or dates taken from a cereal run)"
            else "automatic planting gives yields - it can be calibrated like the cereals"))
sink(); cat(readLines(tx), sep = "\n")
