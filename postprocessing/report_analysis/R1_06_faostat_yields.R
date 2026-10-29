# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : postprocessing/report_analysis/R1_06_faostat_yields.R
# =============================================================================
# R1_06_faostat_yields.R - extracts country-level FAOSTAT crop yields for the 16 West African countries and the five crops.
# Source: FAOSTAT, domain "Crops and livestock products" (QCL), bulk file
#   https://bulks-faostat.fao.org/production/Production_Crops_Livestock_E_All_Data_(Normalized).zip
#   (file dated 2025-12-31; downloaded to transfer/external_data/faostat/ on 2026-10-14; unzip the CSV next to the zip).
# Items: Maize (corn), Rice, Sorghum, Millet, Cassava (fresh). Elements: Yield, Area harvested, Production.
# Yield is converted to kg/ha. The West Africa value is the production-weighted yield, sum(production) / sum(area harvested)
# over the countries that report both in a year.
#
#   Rscript R1_06_faostat_yields.R
# Output: transfer/results_report1/R1_faostat_country_yield.csv   (crop, country, Year, yield_kgha, area_ha, production_t)

.sd <- local({ a <- commandArgs(FALSE); f <- sub("^--file=", "", a[grep("^--file=", a)]); if (length(f)) dirname(normalizePath(f[1], winslash = "/")) else getwd() })
source(file.path(.sd, "R1_00_config.R"))
suppressMessages(library(data.table))
f <- file.path(PKG_ROOT, "transfer", "external_data", "faostat", "Production_Crops_Livestock_E_All_Data_(Normalized).csv")
x <- fread(f, encoding = "UTF-8", select = c("Area", "Item", "Element", "Year", "Unit", "Value", "Flag"))
ITEM <- c("Maize (corn)" = "Maize", "Rice" = "Rice", "Sorghum" = "Sorghum", "Millet" = "PearlMillet", "Cassava, fresh" = "Cassava")
x <- x[Item %in% names(ITEM) & Element %in% c("Yield", "Area harvested", "Production") & Year >= Y0 & Year <= Y1 + 1L]
# country names as used in transfer/lookup/grid_lookup.csv
lk <- fread(LOOKUP); ctry <- sort(unique(lk$country))
x[, country := Area]
x[country == "C\xf4te d'Ivoire" | grepl("^C.te d'Ivoire$", country), country := "Côte d'Ivoire"]
log_msg("countries in the lookup: %s", paste(ctry, collapse = ", "))
miss <- setdiff(ctry, unique(x$country)); if (length(miss)) log_msg("not matched in FAOSTAT: %s | FAOSTAT names: %s", paste(miss, collapse = ", "), paste(sort(unique(x$Area[grepl("Ivoire|Gambia|Guinea", x$Area)])), collapse = ", "))
x <- x[country %in% ctry]
x[, crop := ITEM[Item]]
w <- dcast(x, crop + country + Year ~ Element, value.var = "Value", fun.aggregate = function(v) v[1])
setnames(w, c("Yield", "Area harvested", "Production"), c("yield_raw", "area_ha", "production_t"))
u <- unique(x[Element == "Yield", Unit])
log_msg("yield unit(s) in the file: %s", paste(u, collapse = ", "))
# FAOSTAT yield is in kg/ha in the current file; if a 100 g/ha (hg/ha) unit is found, divide by 10
w[, yield_kgha := if (all(u == "kg/ha")) yield_raw else if (all(u %in% c("100 g/ha", "hg/ha"))) yield_raw / 10 else NA_real_]
if (all(is.na(w$yield_kgha))) stop("unexpected FAOSTAT yield unit: ", paste(u, collapse = ", "))
w <- w[is.finite(yield_kgha)]
out <- w[, .(crop, country, Year, yield_kgha, area_ha, production_t)][order(crop, country, Year)]
fwrite(out, file.path(OUT, "R1_faostat_country_yield.csv"))
print(out[, .(countries = uniqueN(country), years = uniqueN(Year), mean_yield = round(mean(yield_kgha, na.rm = TRUE))), by = crop])
log_msg("done")
