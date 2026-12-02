# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/sowing_interaction_analysis.R
# =============================================================================
# WHICH COEFFICIENTS DEPEND ON THE SOWING DATE? Uses the runs that already exist: round 1 of the first calibration
# (results/<Crop>, calibration_db/<Crop>_calibration_db.csv), where the same parameter sets were run at sowing offsets
# from -30 to +30 days. Per province (at least 8 matched years) and coefficient:
#   interaction  share of the variation of d explained by coefficient x sowing offset (drop in R2 of
#                d ~ offset * (P1 + P5 + G2 + G3) + squares + nitrogen + density when that term is left out)
#   main effect  share explained by the coefficient (its main, square and interaction terms together)
#   optimum shift  how far the best value moves between offsets: mean of the top 5 % runs (composite score) at each
#                offset, max - min, as a fraction of the tested range, minus the same for randomly shuffled offsets
# and, for the sowing date itself: best offset per province and the gain in d over offset 0.
# A coefficient is INDEPENDENT of the sowing date when its median interaction < 0.02 and its median optimum shift
# (above random) < 0.15 of its range: it need not be crossed with the window shifts in the recalibration.
#   Rscript scripts/sowing_interaction_analysis.R <package root> [--crop=Maize] [--results=results]
# Writes results_autoplant/sowing_interaction/<Crop>/: SOWING_INTERACTION.txt, by_parameter.csv, by_province.csv,
#   best_offset_by_province.csv
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CROP <- opt("crop", "Maize"); RES <- opt("results", "results")
source(file.path(PKG, "scripts", "hpc_ranking.R"))
set.seed(1)
OUT <- file.path(PKG, "results_autoplant", "sowing_interaction", CROP); dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
db <- utils::read.csv(file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", CROP)), stringsAsFactors = FALSE)
pars <- names(db)[(which(names(db) == "cultivar_name") + 1):(which(names(db) == "fert_level") - 1)]

pr <- read_all(file.path(PKG, RES, CROP, "subnational"), "\\.csv$")
if (is.null(pr)) stop("no subnational tables in ", file.path(PKG, RES, CROP, "subnational"))
names(pr)[names(pr) == "unit"] <- "region"
keep <- intersect(c("run_id", pars, "fert_factor", "fert_abs_kg", "density_pct", "sow_offset"), names(db))
pr <- merge(pr, db[, keep], by = "run_id")
pr <- pr[is.finite(pr$d) & is.finite(pr$r) & is.finite(pr$n_years) & pr$n_years >= 8 & is.finite(pr$sow_offset), ]
rng <- sapply(pars, function(p) range(db[[p]], na.rm = TRUE))
for (p in pars) pr[[paste0(p, "_n")]] <- (pr[[p]] - rng[1, p]) / diff(rng[, p])
pr$nk <- factor(paste(pr$fert_factor, if ("fert_abs_kg" %in% names(pr)) pr$fert_abs_kg else ""))
pr$dk <- factor(if ("density_pct" %in% names(pr)) ifelse(is.na(pr$density_pct), 0, pr$density_pct) else 0)
pr$off <- factor(pr$sow_offset)
message(sprintf("%d run x province rows, %d runs, %d provinces", nrow(pr), length(unique(pr$run_id)), length(unique(pr$region))))

pn <- paste0(pars, "_n")
r2 <- function(f, z) summary(stats::lm(f, data = z))$r.squared
one <- function(z) {
  if (nrow(z) < 200 || length(unique(z$off)) < 3) return(NULL)
  ex <- c(if (nlevels(droplevels(z$nk)) > 1) "nk", if (nlevels(droplevels(z$dk)) > 1) "dk")
  rhs <- function(drop_int = NULL, drop_all = NULL) {
    tt <- c("off", setdiff(pn, drop_all), sprintf("I(%s^2)", setdiff(pn, drop_all)), sprintf("off:%s", setdiff(pn, c(drop_int, drop_all))), ex)
    stats::as.formula(paste("d ~", paste(tt, collapse = " + ")))
  }
  full <- r2(rhs(), z)
  z$score <- composite_score(z)
  opt_shift <- function(off) {
    m <- sapply(split(seq_len(nrow(z)), off), function(ix) {
      if (length(ix) < 40) return(rep(NA, length(pn)))
      top <- ix[z$score[ix] <= stats::quantile(z$score[ix], 0.05)]
      colMeans(z[top, pn, drop = FALSE]) })
    m <- matrix(m, nrow = length(pn)); apply(m, 1, function(v) diff(range(v, na.rm = TRUE)))
  }
  obs <- opt_shift(z$off); null <- rowMeans(sapply(1:20, function(k) opt_shift(sample(z$off))))
  b <- tapply(z$d, z$off, max)
  data.frame(region = z$region[1], rows = nrow(z), r2_full = full, param = pars,
             interaction = vapply(pn, function(p) full - r2(rhs(drop_int = p), z), 0),
             main = vapply(pn, function(p) full - r2(rhs(drop_all = p), z), 0),
             offset_alone = full - r2(stats::update(rhs(), . ~ . - off - off:P1_n - off:P5_n - off:G2_n - off:G3_n), z),
             opt_shift = obs, opt_shift_null = null, opt_shift_excess = obs - null,
             best_offset = as.numeric(names(b)[which.max(b)]), d_best = max(b), d_offset0 = if ("0" %in% names(b)) b[["0"]] else NA,
             stringsAsFactors = FALSE)
}
if (!all(c("P1", "P5", "G2", "G3") %in% pars)) {   # offset_alone formula above names the maize coefficients
  stop("this analysis is written for the four maize coefficients P1, P5, G2, G3; got ", paste(pars, collapse = ", "))
}
res <- do.call(rbind, lapply(split(pr, pr$region), function(z) tryCatch(one(z), error = function(e) { message(z$region[1], ": ", conditionMessage(e)); NULL })))
utils::write.csv(res, file.path(OUT, "by_province.csv"), row.names = FALSE)
bo <- res[!duplicated(res$region), c("region", "rows", "best_offset", "d_best", "d_offset0", "offset_alone")]
bo$gain_d <- bo$d_best - bo$d_offset0
utils::write.csv(bo, file.path(OUT, "best_offset_by_province.csv"), row.names = FALSE)

md <- function(x) stats::median(x, na.rm = TRUE)
bp <- do.call(rbind, lapply(split(res, res$param), function(z) data.frame(param = z$param[1], provinces = nrow(z),
  main_effect = round(md(z$main), 3), interaction_with_sowing = round(md(z$interaction), 3),
  optimum_shift = round(md(z$opt_shift), 3), optimum_shift_random = round(md(z$opt_shift_null), 3),
  optimum_shift_excess = round(md(z$opt_shift_excess), 3),
  pct_provinces_strong_interaction = round(100 * mean(z$interaction >= 0.02 | z$opt_shift_excess >= 0.15), 1))))
bp$depends_on_sowing <- bp$interaction_with_sowing >= 0.02 | bp$optimum_shift_excess >= 0.15
bp$recommendation <- ifelse(bp$depends_on_sowing, "cross with the window shifts", "independent: calibrate once, do not cross with the window")
bp <- bp[match(pars, bp$param), ]
utils::write.csv(bp, file.path(OUT, "by_parameter.csv"), row.names = FALSE)

tx <- file.path(OUT, "SOWING_INTERACTION.txt"); sink(tx)
cat(sprintf("Which coefficients depend on the sowing date? %s, round 1 of the first calibration (%s), %d provinces (Ponraj, %s)\n\n",
            CROP, RES, nrow(bo), format(Sys.Date())))
print(bp, row.names = FALSE)
cat("\nmain_effect / interaction_with_sowing: share of the variation of d within a province (median over provinces)\n")
cat("optimum_shift: movement of the best value between sowing offsets, fraction of the tested range (random = what shuffled offsets give)\n\n")
cat("Sowing date itself:\n")
cat(sprintf("  share of d explained by the sowing offset (main + interactions), median: %.3f\n", md(bo$offset_alone)))
cat(sprintf("  gain in d from the best offset over offset 0: median %.3f, 75th percentile %.3f\n", md(bo$gain_d), stats::quantile(bo$gain_d, .75, na.rm = TRUE)))
cat("  best offset (days): provinces\n"); print(table(bo$best_offset))
sink(); cat(readLines(tx), sep = "\n")
