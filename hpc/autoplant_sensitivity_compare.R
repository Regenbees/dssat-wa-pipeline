# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_sensitivity_compare.R
# =============================================================================
# Compares the genetic-coefficient sensitivity under fixed and automatic sowing (runs of autoplant_sensitivity_build.R).
# Per province (at least 8 matched years) and sowing mode:
#   sensitivity  share of the variation between coefficient sets explained by each coefficient (linear + square term),
#                for the mean simulated yield and for d against the reported yield
#   ranking      Spearman correlation of the sets between the two modes (yield and d); overlap of the 10 best sets
#   best value   mean of the best 5 % sets (composite score of d, r, MAE, nRMSE, as in the calibration) per mode;
#                movement between the modes as a fraction of the coefficient's range
# Decision: the coefficients are INSENSITIVE to the sowing mode when the median ranking correlation of d is >= 0.8 and
# no coefficient's best value moves by >= 0.15 of its range in the median province. Then automatic sowing can keep the
# calibrated coefficients (re-tune only the window and nitrogen); otherwise it needs its own calibration.
#   Rscript scripts/autoplant_sensitivity_compare.R <package root> [--crop=Maize] [--set=sensitivity] [--db=sens]
#   --set/--db (2026-11-01): results_autoplant/<set>/ and calibration_db/autoplant/<Crop>_<db>_db.csv; the round-1 test is
#   --set=sens_round1 --db=sensr1. Where the sowing offset, nitrogen or density differ between runs (round-1 iterations),
#   their shares are reported too (rows sow_offset and N_density).
# Writes results_autoplant/<set>/<Crop>/: COEF_SENSITIVITY.txt, by_coefficient.csv, by_province.csv, by_province_coefficient.csv
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CROP <- opt("crop", "Maize"); SET <- opt("set", "sensitivity"); TAG <- opt("db", "sens")
source(file.path(PKG, "scripts", "hpc_ranking.R"))
RD <- file.path(PKG, "results_autoplant", SET, CROP)
db <- utils::read.csv(file.path(PKG, "calibration_db", "autoplant", sprintf("%s_%s_db.csv", CROP, TAG)), stringsAsFactors = FALSE)
pars <- names(db)[(which(names(db) == "cultivar_name") + 1):(which(names(db) == "fert_level") - 1)]
rng <- sapply(pars, function(p) range(db[[p]]))

pr <- read_all(file.path(RD, "subnational"), "\\.csv$")
if (is.null(pr)) stop("no subnational tables in ", file.path(RD, "subnational"))
names(pr)[names(pr) == "unit"] <- "region"
for (k in c("sow_offset", "fert_factor", "fert_abs_kg", "density_pct")) if (!k %in% names(db)) db[[k]] <- NA
pr <- merge(pr, db[, c("run_id", "set_id", "mode", pars, "sow_offset", "fert_factor", "fert_abs_kg", "density_pct")], by = "run_id")
pr$nd <- factor(paste(pr$fert_factor, pr$fert_abs_kg, pr$density_pct)); pr$off <- factor(pr$sow_offset)
pr <- pr[is.finite(pr$d) & is.finite(pr$n_years) & pr$n_years >= 8, ]
pn <- paste0(pars, "_n"); for (k in seq_along(pars)) pr[[pn[k]]] <- (pr[[pars[k]]] - rng[1, k]) / diff(rng[, k])

EXTRA <- c(sow_offset = "off", N_density = "nd")
share <- function(z, y) {                           # share of the explained variation per coefficient (linear + square), and per
  ex <- EXTRA[vapply(EXTRA, function(e) nlevels(droplevels(z[[e]])) > 1, TRUE)]   # management factor that varies
  f <- function(keep, e = ex) stats::as.formula(paste(y, "~", paste(c(keep, sprintf("I(%s^2)", keep), e), collapse = " + ")))
  r2 <- function(fo) summary(stats::lm(fo, z))$r.squared
  full <- r2(f(pn)); out <- stats::setNames(rep(NA_real_, length(pn) + length(EXTRA)), c(pars, names(EXTRA)))
  if (!is.finite(full) || full <= 0) return(out)
  out[pars] <- vapply(pn, function(p) (full - r2(f(setdiff(pn, p)))) / full, 0)
  for (e in names(ex)) out[e] <- (full - r2(f(pn, setdiff(ex, ex[e])))) / full
  out
}
best <- function(z) { z$score <- composite_score(z); top <- z[z$score <= stats::quantile(z$score, 0.05), ]; colMeans(top[, pn, drop = FALSE]) }

pc <- list(); pv <- list()
for (rg in sort(unique(pr$region))) {
  z <- pr[pr$region == rg, ]; f <- z[z$mode == "fixed", ]; a <- z[z$mode == "auto", ]
  if (nrow(f) < 50 || nrow(a) < 50) next
  m <- merge(f[, c("set_id", "sim_mean", "d")], a[, c("set_id", "sim_mean", "d")], by = "set_id", suffixes = c("_f", "_a"))
  top10 <- function(q) { q$score <- composite_score(q); q$set_id[order(q$score)][1:10] }
  pv[[rg]] <- data.frame(region = rg, sets = nrow(m),
    rho_yield = stats::cor(m$sim_mean_f, m$sim_mean_a, method = "spearman"), rho_d = stats::cor(m$d_f, m$d_a, method = "spearman"),
    top10_overlap = length(intersect(top10(f), top10(a))), best_d_fixed = max(f$d), best_d_auto = max(a$d),
    mean_yield_fixed = mean(f$sim_mean), mean_yield_auto = mean(a$sim_mean))
  bf <- best(f); ba <- best(a)
  pc[[rg]] <- data.frame(region = rg, param = c(pars, names(EXTRA)),
    share_yield_fixed = share(f, "sim_mean"), share_yield_auto = share(a, "sim_mean"),
    share_d_fixed = share(f, "d"), share_d_auto = share(a, "d"),
    best_fixed = c(bf, NA, NA), best_auto = c(ba, NA, NA), best_shift = c(abs(ba - bf), NA, NA), row.names = NULL)
}
PV <- do.call(rbind, pv); PC <- do.call(rbind, pc)
md <- function(x) stats::median(x, na.rm = TRUE)
BC <- do.call(rbind, lapply(c(pars, names(EXTRA)), function(p) { z <- PC[PC$param == p, ]; if (all(is.na(z$share_yield_fixed))) return(NULL); data.frame(param = p,
  share_yield_fixed = round(md(z$share_yield_fixed), 3), share_yield_auto = round(md(z$share_yield_auto), 3),
  share_d_fixed = round(md(z$share_d_fixed), 3), share_d_auto = round(md(z$share_d_auto), 3),
  best_shift_median = round(md(z$best_shift), 3), pct_provinces_shift_ge_0.15 = round(100 * mean(z$best_shift >= 0.15, na.rm = TRUE), 1)) }))
BC$sensitive_to_sowing_mode <- is.finite(BC$best_shift_median) & BC$best_shift_median >= 0.15
dir.create(RD, recursive = TRUE, showWarnings = FALSE)
utils::write.csv(BC, file.path(RD, "by_coefficient.csv"), row.names = FALSE)
utils::write.csv(PV, file.path(RD, "by_province.csv"), row.names = FALSE)
utils::write.csv(PC, file.path(RD, "by_province_coefficient.csv"), row.names = FALSE)

insens <- md(PV$rho_d) >= 0.8 && !any(BC$sensitive_to_sowing_mode)
tx <- file.path(RD, "COEF_SENSITIVITY.txt"); sink(tx)
cat(sprintf("Genetic-coefficient sensitivity under fixed and automatic sowing, %s, %d parameter sets (%s), %d provinces (Ponraj, %s)\n",
            CROP, length(unique(db$set_id)), SET, nrow(PV), format(Sys.Date())))
a1 <- db[db$mode == "auto", ][1, ]; hw <- if ("auto_window_half" %in% names(db)) a1$auto_window_half else 15
cat(sprintf("fixed = sown on the run's date; auto = PLANT=F, window = that date +/- %g days, soil water >= %g %% over %g cm, forced on the last day.\n\n",
            hw, if ("auto_ph2ol" %in% names(db)) a1$auto_ph2ol else 20, if ("auto_ph2od" %in% names(db)) a1$auto_ph2od else 5))
cat("Per coefficient (median over provinces):\n"); print(BC, row.names = FALSE)
cat("\nshare_*: share of the variation between coefficient sets explained by the coefficient (yield level, or d)\n")
cat("best_shift: movement of the best value between the two modes, fraction of the coefficient's range\n\n")
cat("Ranking of the sets, fixed against auto (median over provinces):\n")
cat(sprintf("  Spearman correlation, mean yield: %.2f;  d: %.2f;  overlap of the 10 best sets: %.0f of 10\n", md(PV$rho_yield), md(PV$rho_d), md(PV$top10_overlap)))
cat(sprintf("  best d of any set: fixed %.3f, auto %.3f (median over provinces); auto best d higher in %d of %d provinces\n",
            md(PV$best_d_fixed), md(PV$best_d_auto), sum(PV$best_d_auto > PV$best_d_fixed), nrow(PV)))
cat(sprintf("  mean simulated yield of the sets: fixed %.0f, auto %.0f kg/ha\n\n", md(PV$mean_yield_fixed), md(PV$mean_yield_auto)))
cat(if (insens) "DECISION: the coefficients are INSENSITIVE to the sowing mode - automatic sowing can keep the calibrated coefficients; re-tune only the window and nitrogen.\n"
    else "DECISION: the coefficients are SENSITIVE to the sowing mode - automatic sowing would need its own calibration of the coefficients marked TRUE.\n")
sink(); cat(readLines(tx), sep = "\n")
