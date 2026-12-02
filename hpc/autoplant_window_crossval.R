# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-01
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_window_crossval.R
# =============================================================================
# SPLIT-SAMPLE CHECK of the window tuning (no new simulation; reads the archived Summary.OUT of every candidate run).
# The best combination of every province (check depth x soil water x window shift) is chosen on HALF of the years and
# the assembled result is validated on the OTHER half, against the fixed calibrated sowing date on the same years:
#   fold A: choose on odd years, validate on even years;  fold B: choose on even years, validate on odd years.
# Choice as in autoplant_window_best.R: composite score (d 0.3, r 0.3, MAE 0.2, nRMSE 0.2) within the province, at least
# 4 matched years in the choosing half; other provinces take the most frequent winner of that fold. Failed seasons
# (yield 0) are left out of every score. The fixed date's sowing offset was chosen on ALL years in the first
# calibration, so this comparison, if anything, favours the fixed date.
#   Rscript scripts/autoplant_window_crossval.R <package root> [--crop=Maize] [--cores=8] [--criterion=R2|composite] [--max-bias-increase=10]
#   --criterion=R2 (2026-11-01): highest R2 among candidates whose |PBIAS| is at most 10 points above the fixed date's on the
#   choosing years; results go to crossval_R2/ (composite: crossval/, as in the first run).
# Writes results_autoplant/window/<Crop>/crossval/: CROSSVAL_SUMMARY.txt, crossval_overall.csv, crossval_by_zone.csv,
#   crossval_by_province.csv (winner of each fold and whether they agree)
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CRIT <- opt("criterion", "composite"); MAXB <- as.numeric(opt("max-bias-increase", "10"))
CROP <- opt("crop", "Maize"); CORES <- as.integer(opt("cores", Sys.getenv("SLURM_CPUS_PER_TASK", "4")))
source(file.path(PKG, "scripts", "hpc_common.R")); source(file.path(PKG, "scripts", "hpc_ranking.R"))
RD <- file.path(PKG, "results_autoplant", "window", CROP); VD <- file.path(PKG, "results_autoplant", "validation", "fixed_date", CROP)
OUT <- file.path(RD, if (CRIT == "composite") "crossval" else paste0("crossval_", CRIT)); dir.create(OUT, showWarnings = FALSE)
od <- file.path(PKG, "calibration_db", "autoplant")
v <- utils::read.csv(file.path(od, sprintf("%s_validation_db.csv", CROP)), stringsAsFactors = FALSE)
w <- utils::read.csv(file.path(od, sprintf("%s_window_db.csv", CROP)), stringsAsFactors = FALSE)
w$combo <- sprintf("%g cm >= %g %%, %+d d", w$auto_ph2od, w$auto_ph2ol, as.integer(w$win_shift))
obs <- load_obs()

# ---- seasons of every candidate and of the fixed date: cell, year, simulated yield, observed yield ------------------
read_run <- function(dir, rid) {
  s <- tryCatch(collect_rows(file.path(dir, "summary_out", rid), "HWAM"), error = function(e) NULL)
  if (is.null(s) || !nrow(s)) return(NULL)
  s <- s[is.finite(s$sim) & s$sim > 0, c("GridID", "Year", "sim")]                 # failed seasons out
  s <- merge(s, obs[, c("GridID", "Year", "yield")], by = c("GridID", "Year"))       # matched seasons only
  if (nrow(s)) s$run_id <- rid
  s
}
message(sprintf("reading %d candidate runs and %d fixed-date runs on %d cores ...", nrow(w), nrow(v), CORES))
C <- do.call(rbind, parallel::mclapply(w$run_id, function(r) read_run(RD, r), mc.cores = CORES))
Fx <- do.call(rbind, parallel::mclapply(v$run_id, function(r) read_run(VD, r), mc.cores = CORES))
reg_of <- function(g) adm$region[match(g, adm$GridID)]
C$region <- reg_of(C$GridID); Fx$region <- reg_of(Fx$GridID)
C <- merge(C, w[, c("run_id", "base_run", "combo")], by = "run_id")
C <- C[C$region == v$region[match(C$base_run, v$run_id)], ]                          # a province is judged on its own cells
Fx <- Fx[Fx$region == v$region[match(Fx$run_id, v$run_id)], ]
lat <- adm$lat[match(Fx$GridID, adm$GridID)]
Fx$zone <- as.character(cut(lat, c(-Inf, 8, 11, 14, Inf), labels = c("Humid coast (<8N)", "Guinea savanna (8-11N)", "Sudan savanna (11-14N)", "Sahel (>14N)")))
C$zone <- Fx$zone[match(C$GridID, Fx$GridID)]
message(sprintf("%d candidate seasons, %d fixed-date seasons with an observation", nrow(C), nrow(Fx)))

mt <- function(z) { m <- metrics_of(z$sim, z$yield); data.frame(n = nrow(z), n_years = length(unique(z$Year)), R2 = m[["R2"]], d = m[["d"]], r = m[["r"]], MAE = m[["MAE"]], nRMSE = m[["nRMSE"]], PBIAS = m[["PBIAS"]]) }
choose <- function(years) {                         # best combination per province on the given years
  z <- C[C$Year %in% years, ]
  sc <- do.call(rbind, lapply(split(z, list(z$region, z$combo), drop = TRUE), function(q) cbind(region = q$region[1], combo = q$combo[1], mt(q))))
  sc <- sc[sc$n_years >= 4 & sc$n >= 10 & is.finite(sc$d) & is.finite(sc$r), ]
  fz <- Fx[Fx$Year %in% years, ]
  fb <- vapply(split(fz, fz$region), function(q) metrics_of(q$sim, q$yield)[["PBIAS"]], 0)
  pick <- function(q) {
    if (CRIT == "composite") { q$score <- composite_score(q); return(q[which.min(q$score), c("region", "combo")]) }
    pf <- fb[q$region[1]]; ok <- if (is.finite(pf)) is.finite(q$PBIAS) & abs(q$PBIAS) <= abs(pf) + MAXB else rep(TRUE, nrow(q))
    if (!any(ok)) ok <- rep(TRUE, nrow(q))
    q <- q[ok & is.finite(q$R2), ]; q[which.max(q$R2), c("region", "combo")]
  }
  win <- do.call(rbind, lapply(split(sc, sc$region), pick))
  top <- names(sort(table(win$combo), decreasing = TRUE))[1]
  all <- data.frame(region = unique(C$region)); all$combo <- win$combo[match(all$region, win$region)]
  all$chosen_by <- ifelse(is.na(all$combo), "most frequent", "half-sample"); all$combo[is.na(all$combo)] <- top
  all
}
assemble <- function(ch, years) { z <- C[C$Year %in% years, ]; z[paste(z$region, z$combo) %in% paste(ch$region, ch$combo), ] }
ev <- function(z) {
  m <- metrics_of(z$sim, z$yield)
  dp <- vapply(split(z, z$region), function(q) if (nrow(q) >= 8) metrics_of(q$sim, q$yield)[["d"]] else NA_real_, 0)
  data.frame(pairs = nrow(z), R2 = round(m[["R2"]], 3), r = round(m[["r"]], 3), d = round(m[["d"]], 3), NSE = round(m[["NSE"]], 3),
             nRMSE = round(m[["nRMSE"]], 1), PBIAS = round(m[["PBIAS"]], 1), d_median_province = round(stats::median(dp, na.rm = TRUE), 3))
}
yrs <- sort(unique(C$Year)); odd <- yrs[yrs %% 2 == 1]; even <- yrs[yrs %% 2 == 0]
folds <- list(A = list(choose = odd, test = even, label = "chosen on odd years, validated on even years"),
              B = list(choose = even, test = odd, label = "chosen on even years, validated on odd years"))
res <- list(); zres <- list(); picks <- list()
for (f in names(folds)) {
  ch <- choose(folds[[f]]$choose); picks[[f]] <- ch
  au_test <- assemble(ch, folds[[f]]$test); au_in <- assemble(ch, folds[[f]]$choose); fx_test <- Fx[Fx$Year %in% folds[[f]]$test, ]
  res[[f]] <- rbind(cbind(fold = f, version = "fixed date (held-out years)", ev(fx_test)),
                    cbind(fold = f, version = "auto, chosen on the other half (held-out years)", ev(au_test)),
                    cbind(fold = f, version = "auto, scored on the choosing years (in-sample)", ev(au_in)))
  for (zn in sort(unique(Fx$zone))) zres[[paste(f, zn)]] <- rbind(
    cbind(fold = f, zone = zn, version = "fixed date", ev(fx_test[fx_test$zone == zn, ])),
    cbind(fold = f, zone = zn, version = "auto (held-out)", ev(au_test[au_test$zone == zn, ])))
}
R <- do.call(rbind, res); Z <- do.call(rbind, zres)
P <- merge(picks$A, picks$B, by = "region", suffixes = c("_A", "_B"))
parse <- function(x) { m <- regmatches(x, regexec("^([0-9.]+) cm >= ([0-9.]+) %, ([-+0-9]+) d$", x)); t(vapply(m, function(k) as.numeric(k[2:4]), numeric(3))) }
a <- parse(P$combo_A); b <- parse(P$combo_B)
P$same_combo <- P$combo_A == P$combo_B; P$same_depth <- a[, 1] == b[, 1]; P$same_threshold <- a[, 2] == b[, 2]; P$shift_within_10d <- abs(a[, 3] - b[, 3]) <= 10
utils::write.csv(R, file.path(OUT, "crossval_overall.csv"), row.names = FALSE)
utils::write.csv(Z, file.path(OUT, "crossval_by_zone.csv"), row.names = FALSE)
utils::write.csv(P, file.path(OUT, "crossval_by_province.csv"), row.names = FALSE)

tx <- file.path(OUT, "CROSSVAL_SUMMARY.txt"); sink(tx)
cat(sprintf("Split-sample check of the automatic-sowing window tuning, %s, choice by %s (Ponraj, %s)\n", CROP, if (CRIT == "R2") sprintf("highest R2, |PBIAS| at most %g points above the fixed date", MAXB) else "composite score", format(Sys.Date())))
cat(sprintf("Years %d-%d; fold A: %s; fold B: %s. Observed yield: %s\n\n", min(yrs), max(yrs), folds$A$label, folds$B$label, Sys.getenv("OBS_FILE", "observations_dedup.csv")))
print(R, row.names = FALSE)
mean_of <- function(ver, col) mean(R[[col]][R$version == ver])
fxv <- "fixed date (held-out years)"; auv <- "auto, chosen on the other half (held-out years)"; inv <- "auto, scored on the choosing years (in-sample)"
cat(sprintf("\nMean of both folds, held-out years:  fixed d %.3f r %.3f R2 %.3f  |  auto d %.3f r %.3f R2 %.3f  |  auto in-sample d %.3f (optimism %.3f)\n",
            mean_of(fxv, "d"), mean_of(fxv, "r"), mean_of(fxv, "R2"), mean_of(auv, "d"), mean_of(auv, "r"), mean_of(auv, "R2"), mean_of(inv, "d"), mean_of(inv, "d") - mean_of(auv, "d")))
cat(sprintf("Stability of the choice between the two halves (%d provinces): same combination %.0f %%, same depth %.0f %%, same soil water %.0f %%, window shift within 10 days %.0f %%\n",
            nrow(P), 100 * mean(P$same_combo), 100 * mean(P$same_depth), 100 * mean(P$same_threshold), 100 * mean(P$shift_within_10d)))
cat("\nBy zone (held-out years):\n"); print(Z[, c("fold", "zone", "version", "pairs", "d", "r", "PBIAS")], row.names = FALSE)
gain <- mean_of(auv, "d") - mean_of(fxv, "d")
cat(sprintf("\nVERDICT: on years not used for the choice, automatic sowing is %s the fixed date (d %+.3f, r %+.3f).\n",
            if (gain > 0.01) "MORE accurate than" else if (gain < -0.01) "LESS accurate than" else "about as accurate as",
            gain, mean_of(auv, "r") - mean_of(fxv, "r")))
sink(); cat(readLines(tx), sep = "\n")
