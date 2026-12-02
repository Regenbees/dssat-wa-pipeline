# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : reports_work/codes/RW_60_numbers.R
# =============================================================================
# Numbers and table bodies for Reports 3 and 4, so that every number in the text comes from the analysis (as numbers_r2.tex).
# Run after RW_30 and RW_40. Writes tables/numbers_r3.tex, numbers_r4.tex, t_r3_*.tex, t_r4_*.tex.
#   LANG=en_US.UTF-8 Rscript RW_60_numbers.R

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1])) else getwd() })
source(file.path(.sd, "RW_00_config.R"))
TAG <- c(Maize = "Maize", Rice = "Rice", Sorghum = "Sorghum", PearlMillet = "PearlMillet", Cassava = "Cassava")
f1 <- function(v) ifelse(is.na(v), "--", formatC(v, format = "f", digits = 1))
s1 <- function(v) ifelse(is.na(v), "--", ifelse(v > 0, paste0("+", f1(v)), ifelse(v < 0, paste0("$-$", f1(abs(v))), f1(v))))
n0 <- function(v) formatC(round(v), format = "d", big.mark = ",")
mac <- list(); M <- function(name, val) mac[[length(mac) + 1L]] <<- sprintf("\\newcommand{\\%s}{%s}", name, val)
lk <- lookup()

# =========================== REPORT 3 ===========================
G <- fread(file.path(TABS, "R3_cell_decomposition.csv")); CY <- fread(file.path(TABS, "R3_country_decomposition.csv"), encoding = "UTF-8")
E <- fread(file.path(TABS, "R3_co2_effect_by_year.csv")); E[, crop := names(CROP_LAB)[match(crop, CROP_LAB)]]
for (cr in CROPS) { t <- TAG[[cr]]; g <- G[crop == cr]; w <- CY[crop == cr & country == "West Africa"]
  dm <- function(run, sc) { d <- read_domain(run, cr, sc); d[country == "West Africa" & year %in% P_RECENT, mean(yield)] }
  M(paste0("RtNcell", t), n0(nrow(g)))
  M(paste0("RtYN", t), n0(dm("standard", "hist-nat"))); M(paste0("RtYH", t), n0(dm("standard", "historical"))); M(paste0("RtYL", t), n0(dm("co2_284", "historicalLowCO2")))
  M(paste0("RtTot", t), s1(w$total)); M(paste0("RtClim", t), s1(w$climate)); M(paste0("RtCo", t), s1(w$co2))
  M(paste0("RtCoLo", t), s1(w$co2_lo)); M(paste0("RtCoHi", t), s1(w$co2_hi))
  M(paste0("RtClimNeg", t), round(100 * g[, mean(pct_climate < 0 & p_climate < 0.05, na.rm = TRUE)]))
  M(paste0("RtClimPos", t), round(100 * g[, mean(pct_climate > 0 & p_climate < 0.05, na.rm = TRUE)]))
  M(paste0("RtCoPos", t), round(100 * g[, mean(pct_co2 > 0 & p_co2 < 0.05, na.rm = TRUE)]))
  M(paste0("RtCoMed", t), s1(median(g$pct_co2, na.rm = TRUE))); M(paste0("RtCoPten", t), s1(quantile(g$pct_co2, 0.1, na.rm = TRUE))); M(paste0("RtCoPninety", t), s1(quantile(g$pct_co2, 0.9, na.rm = TRUE)))
  M(paste0("RtClimMed", t), s1(median(g$pct_climate, na.rm = TRUE)))
  e <- E[crop == cr]; M(paste0("RtCoFirst", t), s1(e[year %in% 1961:1970, mean(mean)])); M(paste0("RtCoLast", t), s1(e[year %in% 2009:2018, mean(mean)]))
  M(paste0("RtCoSlope", t), s1(10 * coef(lm(mean ~ year, e))[2]))
  c <- CY[crop == cr & country != "West Africa"]
  M(paste0("RtClimMinName", t), c[which.min(climate), country]); M(paste0("RtClimMin", t), s1(min(c$climate)))
  M(paste0("RtCoMaxName", t), c[which.max(co2), country]); M(paste0("RtCoMax", t), s1(max(c$co2)))
  M(paste0("RtTotNegCtry", t), sum(c$total < 0)); M(paste0("RtTotPosCtry", t), sum(c$total > 0))
}
M("RtNctry", uniqueN(CY[country != "West Africa", country]))
writeLines(c("% numbers for Report 3 (RW_60_numbers.R) - do not edit by hand", unlist(mac)), file.path(TABS, "numbers_r3.tex"))
# country table: climate effect / CO2 effect per crop
ord <- c(sort(setdiff(unique(CY$country), "West Africa")), "West Africa")
rows <- sapply(ord, function(k) { v <- sapply(CROPS, function(cr) { x <- CY[crop == cr & country == k]; if (!nrow(x)) "-- & --" else sprintf("%s & %s", s1(x$climate), s1(x$co2)) })
  lab <- if (k == "West Africa") "\\textbf{West Africa}" else k; paste0(lab, " & ", paste(v, collapse = " & "), " \\\\") })
writeLines(c(rows[-length(rows)], "\\hline", rows[length(rows)]), file.path(TABS, "t_r3_country.tex"))
mac <- list()

# =========================== REPORT 4 ===========================
CG <- fread(file.path(TABS, "R4_country_measures.csv"), encoding = "UTF-8"); SG <- fread(file.path(TABS, "R4_country_sowing.csv"), encoding = "UTF-8")
C4 <- fread(file.path(TABS, "R4_cell_adaptation.csv")); B <- fread(file.path(TABS, "R4_cell_best_sowing.csv"))
MT <- c(adapt_irr = "Irr", adapt_fert_L2 = "Fert", adapt_both_L2 = "Both"); ST <- c(historical = "H", `hist-nat` = "N", w5e5 = "W")
for (cr in CROPS) { t <- TAG[[cr]]
  for (r in names(MT)) for (sc in names(ST)) { w <- CG[crop == cr & run == r & scen == sc & country == "West Africa"]
    M(paste0("Rf", MT[[r]], ST[[sc]], t), s1(w$pct))
    if (sc == "historical") { M(paste0("Rf", MT[[r]], "Yield", t), n0(w$new)); if (r == "adapt_irr") M(paste0("RfBase", t), n0(w$base))
      g <- C4[crop == cr & run == r & scen == sc]
      M(paste0("Rf", MT[[r]], "SigPos", t), round(100 * g[, mean(pct > 0 & p < 0.05, na.rm = TRUE)])); M(paste0("Rf", MT[[r]], "SigNeg", t), round(100 * g[, mean(pct < 0 & p < 0.05, na.rm = TRUE)]))
      M(paste0("Rf", MT[[r]], "Same", t), round(100 * g[, mean(abs(d) < 1e-6, na.rm = TRUE)]))
      c <- CG[crop == cr & run == r & scen == sc & country != "West Africa"]
      M(paste0("Rf", MT[[r]], "MaxName", t), c[which.max(pct), country]); M(paste0("Rf", MT[[r]], "Max", t), s1(max(c$pct)))
      M(paste0("Rf", MT[[r]], "MinName", t), c[which.min(pct), country]); M(paste0("Rf", MT[[r]], "Min", t), s1(min(c$pct))) } }
  for (sh in c(-20, -10, 10, 20)) for (sc in names(ST)) { w <- SG[crop == cr & shift == sh & scen == sc & country == "West Africa"]
    M(paste0("Rs", c(`-20` = "Mtwenty", `-10` = "Mten", `10` = "Pten", `20` = "Ptwenty")[[as.character(sh)]], ST[[sc]], t), s1(w$pct)) }
  b <- B[crop == cr]
  M(paste0("RsLater", t), round(100 * mean(b$best > 0))); M(paste0("RsEarlier", t), round(100 * mean(b$best < 0))); M(paste0("RsSame", t), round(100 * mean(b$best == 0)))
  M(paste0("RsBestGain", t), s1(median(b$gain, na.rm = TRUE)))
}
writeLines(c("% numbers for Report 4 (RW_60_numbers.R) - do not edit by hand", unlist(mac)), file.path(TABS, "numbers_r4.tex"))
# table: gains per measure and climate (West Africa)
rows <- sapply(CROPS, function(cr) paste0(CROP_LAB[[cr]], " & ", n0(CG[crop == cr & scen == "historical" & country == "West Africa"][1, base]), " & ",
  paste(sapply(names(MT), function(r) paste(sapply(c("historical", "hist-nat", "w5e5"), function(sc) s1(CG[crop == cr & run == r & scen == sc & country == "West Africa", pct])), collapse = " & ")), collapse = " & "), " \\\\"))
writeLines(rows, file.path(TABS, "t_r4_measures.tex"))
rows <- sapply(CROPS, function(cr) paste0(CROP_LAB[[cr]], " & ", paste(sapply(c(-20, -10, 10, 20), function(sh) paste(sapply(c("historical", "hist-nat", "w5e5"), function(sc) s1(SG[crop == cr & shift == sh & scen == sc & country == "West Africa", pct])), collapse = " & ")), collapse = " & "), " \\\\"))
writeLines(rows, file.path(TABS, "t_r4_sowing.tex"))
# country table of the combined measure (historical)
ord <- c(sort(setdiff(unique(CG$country), "West Africa")), "West Africa")
rows <- sapply(ord, function(k) { v <- sapply(CROPS, function(cr) { x <- CG[crop == cr & run == "adapt_both_L2" & scen == "historical" & country == k]; if (!nrow(x)) "--" else s1(x$pct) })
  lab <- if (k == "West Africa") "\\textbf{West Africa}" else k; paste0(lab, " & ", paste(v, collapse = " & "), " \\\\") })
writeLines(c(rows[-length(rows)], "\\hline", rows[length(rows)]), file.path(TABS, "t_r4_country_both.tex"))
log_msg("numbers written: %s", paste(list.files(TABS, pattern = "\\.tex$"), collapse = ", "))
