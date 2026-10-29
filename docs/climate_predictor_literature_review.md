# Choice of climate predictors for the regional yield-vs-climate regressions

Prepared 2026-10-06 for `63_regional_climate_regression.R`. Purpose: justify which weather variables are entered in the observed-yield and simulated-yield regressions for rainfed West African maize, rice, sorghum, pearl millet and cassava.

How this review was done and its limits. It is based on a targeted web search of the literature; for most papers I read the abstract or a summary page, not the full text. Quantitative statements below are as reported there. Citation details marked "to verify" should be checked against the papers before they go into the manuscript.

## 1. What the literature says

| Driver | Evidence | Crops | Source |
|---|---|---|---|
| Mean temperature during the season | Main driver of projected yield loss in West Africa; rainfall change and CO2 only modulate it. Median projected loss about 11% (range -50% to +90%) across 16 studies, larger in the Sudano-Sahelian zone (-18%) than the Guinean zone (-13%). Warming also shortens crop cycles. | All cereals; much weaker for cassava | Sultan and Gaetani 2016; Roudier et al. 2011; van Oort and Zwart 2018 |
| Heat extremes (days above 30 to 35 C) | Each degree-day above 30 C cut African maize yield by about 1% under optimal rainfed conditions and 1.7% under drought (more than 20,000 trials). Rice heat sterility and damage above about 35 C. | Maize, rice | Lobell et al. 2011; van Oort and Zwart 2018 |
| Seasonal rainfall total | Shifts in total rainfall dominate the rainfall-driven yield change in a crop-model study of Sahel sorghum. | Sorghum, millet, maize | Guan et al. 2015 |
| Rainfall distribution: dry spells, number of rainy days, intensity | Dry regions (below about 500 mm a year) are sensitive to rainfall frequency and intensity. West Africa shows fewer rainy days and a larger share of rain in extremes. In northern Ghana the chance of a dry spell longer than 7 days in mid and late season was about 50% for early maize and millet and above 70% for sorghum. | Millet, sorghum, maize | Guan et al. 2015; Sultan and Gaetani 2016; northern Ghana dry-spell study (2023, to verify) |
| Onset and establishment rain | Delayed monsoon onset lowers yield; early-season rainfall governs sowing success and establishment, especially for millet. | Millet, sorghum | Guan et al. 2015; Sultan, Baron et al. SARRA-H millet work at Niamey (to verify year) |
| Solar radiation | Radiation, minimum temperature and rainfall determined rice yield variation in rainfed lowland systems across 22 sites in 11 West African countries; radiation and maximum temperature in irrigated lowland. | Rice | Field Crops Research 207:1-12, 2017 (authors to verify) |
| Cassava | Weakest evidence base. Cassava tolerates about 34 C if moisture is adequate and is projected to lose far less than cereals (-8% against -17% to -22% by the 2050s). Yield is hit by prolonged drought and flooding. One Thailand study (not West Africa) found cumulative rainfall 4 to 10 months after planting the most robust positive correlate of yield. | Cassava | Schlenker and Lobell 2010; Jarvis et al. 2012 (second-hand, to verify); Phanthanong et al. 2025, Front. Agron. (Thailand) |
| Observed multi-year regressions | Northern Ghana 1995 to 2016: temperature, number of dry days, onset, annual rainfall and cessation explained about 43%, 32%, 30%, 25% and 14% of variation in groundnut, sorghum, millet, maize and rice yields (as reported in a search summary; to verify). A 2025 OLS study of West Africa used seasonal rainfall, wet days, intensity, consecutive dry days and heat extremes. | Mixed | Obahoundje, Tilahun and Schmitter 2025 (journal to verify) |

## 2. Predictor set chosen

Common core for every crop: seasonal rainfall total (`rain_total`), longest dry spell (`max_dry_spell`) and mean season temperature (`tmean`). These are the three variables that every source above names, and they are what the earlier region-year check (Model A) used, so results stay comparable.

Crop-specific additions, one or two per crop to keep the region-year models well conditioned:

| Crop | Predictors | Reason for the addition |
|---|---|---|
| Maize | rain_total, max_dry_spell, tmean, hot_days | Heat above about 35 C around flowering; maize is the most vulnerable cereal |
| Sorghum | rain_total, max_dry_spell, rain_first30, tmean | Establishment and onset effects |
| Pearl millet | rain_total, max_dry_spell, rain_first30, tmean | Same; millet is the most sensitive to early-season rainfall |
| Rice | rain_total, max_dry_spell, tmean, hot_days, srad_mean | Radiation and heat sterility |
| Cassava | rain_total, max_dry_spell, tmean, srad_mean | Energy-limited root bulking; heat stress is not expected below about 34 C |

Not entered: growing degree days and mean maximum temperature, which are almost the same variable as `tmean` (within-grid correlation 1.00 and 0.94 to 0.95 on the observed grid-years), and reference evapotranspiration (correlation 0.62 to 0.75 with `tmean`, and itself a function of temperature and radiation). The script prints variance inflation factors for the chosen set; on the observed data they stay at or below 3.0.

## 3. Known limits of the indicator set

- Indicators use the whole season window (FAO sowing date plus a fixed season length), not crop stages. The literature points to the flowering and grain-filling windows as the critical period for dry spells and heat, so stage-specific windows would be sharper.
- Rainfall onset date and rain intensity are not computed. `rain_first30` is only a proxy for onset.
- Humidity and vapour pressure deficit are not in the W5E5 weather files, so they cannot be tested.
- CO2 is not varied between years in the simulation, so it is not a predictor.
- A linear model on anomalies will understate threshold responses such as heat above 35 C.

## 4. References

- Guan K, Sultan B, Biasutti M, Baron C, Lobell DB (2015) What aspects of future rainfall changes matter for crop yields in West Africa? Geophysical Research Letters 42(19): 8001-8010.
- Lobell DB, Banziger M, Magorokosho C, Vivek B (2011) Nonlinear heat effects on African maize as evidenced by historical yield trials. Nature Climate Change 1: 42-45.
- Obahoundje S, Tilahun SA, Schmitter P (2025) Hydroclimatic extremes and food security hotspots in West Africa: evidence from rainfall-yield interactions.
- Phanthanong et al. (2025) Variety-specific responses to climatic and edaphic factors in cassava productivity. Frontiers in Agronomy (Thailand; used only as supporting mechanism).
- Roudier P, Sultan B, Quirion P, Berg A (2011) The impact of future climate change on West African crop yields: what does the recent literature say? Global Environmental Change 21(3): 1073-1083.
- Schlenker W, Lobell DB (2010) Robust negative impacts of climate change on African agriculture. Environmental Research Letters 5(1): 014010.
- Sultan B, Gaetani M (2016) Agriculture in West Africa in the twenty-first century: climate change and impacts scenarios, and potential for adaptation. Frontiers in Plant Science 7: 1262.
- van Oort PAJ, Zwart SJ (2018) Impacts of climate change on rice production in Africa and causes of simulated yield changes. Global Change Biology 24(3): 1029-1045.
- Rice production systems of West Africa, variability and determinants of yield. Field Crops Research 207: 1-12 (2017).
