# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/autoplant_build_round1.R
# =============================================================================
# ROUND 1 (screen) of the recalibration with automatic planting (PLANT=F, FAO window, soil water >= 20 % of available
# water in the top 10 cm; the switches are set by job_autoplant_round.sbatch). Builds the run database:
#   - current_best        the best parameter set of every province (calibration_db/<Crop>_final_run_db.csv)
#   - existing/literature cultivars of the first calibration (calibration_db/<Crop>_calibration_db.csv), only those inside
#                         the literature ranges (config/revised_coefficient_intervals.csv)
#   - lhs                 Latin hypercube sample of the coefficients over the same ranges (--n-lhs, default 600)
# each at the nitrogen levels --n-levels (kg N/ha, default 0,40,80) and the window shifts --win-shifts (days added to the
# FAO window, default -30,-15,0,15,30: the window position is calibrated, as the sowing date was in the first calibration).
# Density unchanged.
#   Rscript scripts/autoplant_build_round1.R <package root> [--crop=Maize] [--n-lhs=600] [--n-levels=0,40,80] [--win-shifts=-30,-15,0,15,30] [--seed=20261031]
# Writes calibration_db/autoplant/<Crop>_R1_db.csv (same layout as the earlier calibration databases, so
# hpc_run_iterations.R runs it unchanged) and <Crop>_R1_design_summary.txt.
args <- commandArgs(trailingOnly = TRUE)
PKG <- if (length(args) && !startsWith(args[1], "--")) normalizePath(args[1]) else "."
opt <- function(k, d) { m <- grep(sprintf("^--%s=", k), args, value = TRUE); if (length(m)) sub(sprintf("^--%s=", k), "", m[1]) else d }
CROP <- opt("crop", "Maize"); NLHS <- as.integer(opt("n-lhs", "600")); SEED <- as.integer(opt("seed", "20261031"))
NLEV <- as.numeric(strsplit(opt("n-levels", "0,40,80"), ",")[[1]])
WSH <- as.numeric(strsplit(opt("win-shifts", "-30,-15,0,15,30"), ",")[[1]])
set.seed(SEED)

db0 <- utils::read.csv(file.path(PKG, "calibration_db", sprintf("%s_calibration_db.csv", CROP)), stringsAsFactors = FALSE)
pars <- names(db0)[(which(names(db0) == "cultivar_name") + 1):(which(names(db0) == "fert_level") - 1)]
iv <- utils::read.csv(file.path(PKG, "config", "revised_coefficient_intervals.csv"), stringsAsFactors = FALSE)
iv <- iv[iv$crop == CROP & iv$param %in% pars, ]
if (!setequal(iv$param, pars)) stop("revised_coefficient_intervals.csv lacks a range for: ", paste(setdiff(pars, iv$param), collapse = ", "))
iv <- iv[match(pars, iv$param), ]
digits <- ifelse(iv$max - iv$min > 50, 0, 1)                     # P1, P5, G2 whole numbers; G3 one decimal
rnd <- function(m) { for (k in seq_along(pars)) m[, k] <- round(m[, k], digits[k]); m }
inside <- function(m) Reduce(`&`, lapply(seq_along(pars), function(k) m[, k] >= iv$min[k] & m[, k] <= iv$max[k]))

sets <- list()
# 1 current best per province
fr <- file.path(PKG, "calibration_db", sprintf("%s_final_run_db.csv", CROP))
if (file.exists(fr)) {
  f <- utils::read.csv(fr, stringsAsFactors = FALSE)
  sets$current_best <- data.frame(source = "current_best", cultivar_name = substr(paste0("best ", if ("region" %in% names(f)) f$region else f$run_id), 1, 40),
                                  as.matrix(f[, pars]), check.names = FALSE, stringsAsFactors = FALSE)
} else message("NOTE: ", fr, " not found - round 1 runs without the current best sets")
# 2 cultivars of the first calibration, inside the literature ranges
cv <- db0[db0$source %in% c("existing_cultivar", "literature_cultivar"), c("source", "cultivar_name", pars)]
cv <- cv[!duplicated(cv[, pars]), ]
ok <- inside(as.matrix(cv[, pars]))
message(sprintf("cultivars of the first calibration: %d unique, %d inside the literature ranges", nrow(cv), sum(ok)))
sets$cultivars <- cv[ok, ]
# 3 Latin hypercube over the ranges
u <- sapply(seq_along(pars), function(k) (sample(0:(NLHS - 1)) + stats::runif(NLHS)) / NLHS)
lhs <- rnd(sweep(sweep(u, 2, iv$max - iv$min, `*`), 2, iv$min, `+`)); colnames(lhs) <- pars
sets$lhs <- data.frame(source = "lhs", cultivar_name = sprintf("LHS %04d", seq_len(NLHS)), lhs, check.names = FALSE, stringsAsFactors = FALSE)

S <- do.call(rbind, lapply(sets, function(z) z[, c("source", "cultivar_name", pars)]))
S <- S[!duplicated(S[, pars]), ]; rownames(S) <- NULL
S$cultivar_code <- sprintf("AP%04d", seq_len(nrow(S)))

g <- expand.grid(set = seq_len(nrow(S)), fert_abs_kg = NLEV, win_shift = WSH)
db <- data.frame(S[g$set, ], fert_abs_kg = g$fert_abs_kg, win_shift = g$win_shift, check.names = FALSE, stringsAsFactors = FALSE)
n <- nrow(db)
out <- data.frame(run_id = sprintf("AP1_%05d", seq_len(n)), crop = CROP, model = db0$model[1], yield_col = db0$yield_col[1],
                  source = db$source, cultivar_code = db$cultivar_code, cultivar_name = db$cultivar_name,
                  db[, pars], fert_level = "abs", fert_factor = 1, fert_scale_pct = 0, sow_offset = 0, sow_label = sprintf("window %+d d", as.integer(db$win_shift)),
                  density_pct = 0, fert_abs_kg = db$fert_abs_kg, win_shift = db$win_shift, check.names = FALSE, stringsAsFactors = FALSE)
od <- file.path(PKG, "calibration_db", "autoplant"); dir.create(od, recursive = TRUE, showWarnings = FALSE)
of <- file.path(od, sprintf("%s_R1_db.csv", CROP))
if (file.exists(of)) stop(of, " exists already - remove it first if round 1 should be built again")
utils::write.csv(out, of, row.names = FALSE)

tx <- c(sprintf("Round 1, automatic planting, %s (Ponraj, %s). Seed %d.", CROP, format(Sys.Date()), SEED),
        sprintf("Parameter sets: %d  (%s)", nrow(S), paste(sprintf("%s %d", names(table(S$source)), table(S$source)), collapse = ", ")),
        sprintf("Nitrogen levels (kg N/ha): %s", paste(NLEV, collapse = ", ")),
        sprintf("Window shifts (days): %s", paste(WSH, collapse = ", ")),
        sprintf("Runs: %d", n), "Ranges:", sprintf("  %-4s %8.1f to %8.1f", pars, iv$min, iv$max))
writeLines(tx, file.path(od, sprintf("%s_R1_design_summary.txt", CROP))); cat(tx, sep = "\n"); cat("written:", of, "\n")
