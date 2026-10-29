# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/diag_round2_no_winner.R
# =============================================================================
source("scripts/hpc_ranking.R")
res <- list()
for (cr in c("Maize","Rice","Cassava","PearlMillet","Sorghum")) {
  for (f in list.files(file.path("calibration_db/round2", cr), pattern = "[.]csv$", full.names = TRUE)) {
    stem <- sub("[.]csv$", "", basename(f))
    if (file.exists(file.path("calibration_db/round2_best", cr, paste0(stem, ".csv")))) next
    s <- read_all(file.path("results2", cr, stem, cr, "summary_task"), "^summary_task[0-9]+_core[0-9]+[.]csv$")
    if (is.null(s)) next
    ny <- is.finite(s$n_years) & s$n_years > MIN_OBS_YEARS
    ph <- if (cr %in% names(A2M_RANGE)) {
      a2m <- s$MDAP - s$ADAP; e2a <- s$ADAP - s$EDAP
      is.finite(a2m) & a2m >= A2M_RANGE[[cr]][1] & a2m <= A2M_RANGE[[cr]][2] &
      is.finite(e2a) & e2a >= E2A_RANGE[[cr]][1] & e2a <= E2A_RANGE[[cr]][2]
    } else is.finite(s$EDAP) & s$EDAP >= CASSAVA_EDAP_RANGE[1] & s$EDAP <= CASSAVA_EDAP_RANGE[2]
    mt <- Reduce(`&`, lapply(names(COMPOSITE_WEIGHTS), function(m) is.finite(s[[m]])))
    res[[length(res) + 1]] <- data.frame(crop = cr, province = stem, runs = nrow(s),
      pass_nyears = sum(ny), pass_phenology = sum(ph), pass_metrics = sum(mt), pass_all = sum(ny & ph & mt),
      median_nyears = median(s$n_years, na.rm = TRUE))
  }
}
t <- do.call(rbind, res)
cat("provinces with no winner:", nrow(t), "\n\nBy crop - how many of those provinces have ZERO runs passing each check:\n")
t$zero_nyears <- t$pass_nyears == 0; t$zero_phenology <- t$pass_phenology == 0; t$zero_metrics <- t$pass_metrics == 0
print(aggregate(cbind(provinces = 1, zero_nyears, zero_phenology, zero_metrics) ~ crop, data = t, FUN = sum), row.names = FALSE)
cat("\nsample:\n"); print(head(t[order(t$crop), c("crop","province","runs","pass_nyears","pass_phenology","pass_metrics","median_nyears")], 15), row.names = FALSE)
