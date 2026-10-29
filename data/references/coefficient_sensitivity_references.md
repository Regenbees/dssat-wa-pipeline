# DSSAT genetic-coefficient sensitivity — references

Peer-reviewed / documentation sources used to (a) fill coefficient bounds where
DSSAT `.CUL` MINIMA/MAXIMA are absent, and (b) set the **sensitivity-based step**
defaults in `data/coefficients/coefficient_ranges_default.csv`.

**Bundled PDFs (open access, in `data/references/pdf/`):**
- `CERES-Maize_calibration_PLOSONE_2018.pdf` — Options for calibrating CERES-Maize
  genotype-specific parameters (PLOS ONE 2018).
- `DSSAT4_Vol1_Growth_Development.pdf` — DSSAT v4 documentation Vol. 1 (parameter
  definitions & typical ranges).

Paywalled items below are cited by URL (download manually if licensed).

## Maize (CERES-Maize: P1, P2, P5, G2, G3, PHINT)
- Grain yield is primarily influenced by **P1, P5, G3**; P5, G3 and P2 also affect
  biomass, LAI and ET. P5 = grain-filling duration & kernel weight; G2 = potential
  kernels/plant; G3 = grain-fill rate; PHINT = leaf area/phyllochron.
- Global sensitivity (EFAST) of CERES-Maize crop/soil parameters — ScienceDirect
  https://www.sciencedirect.com/science/article/pii/S0378377426001927
- Global Sensitivity Analysis & Evaluation of DSSAT for Summer Maize — Springer
  https://link.springer.com/article/10.1007/s42106-021-00157-1
- Options for calibrating CERES-maize genotype-specific parameters (data-scarce) —
  PLOS ONE (open access) https://journals.plos.org/plosone/article?id=10.1371/journal.pone.0200118

## Rice (CERES-Rice: P1, P2R, P5, P2O, G1, G2, G3, G4, PHINT, THOT, TCLDP, TCLDF)
- Yield most sensitive to spikelet-number (G1) and phenology (P1, P5).
- Yield Prediction, Sensitivity Analysis and Calibration of DSSAT for Rice —
  ResearchGate https://www.researchgate.net/publication/377634475

## Sorghum & Pearl millet (CERES: P1, P2, P2O, P2R, P5, G1, G2 / P1, P2O, P2R, P5, G1, G4)
- Grain-growth (G1, G2/G4) and phenology (P-series) drive yield; temperature
  response of grain-growth modified for both crops.
- Modeling sensitivity of grain yield to elevated temperature in DSSAT for peanut,
  soybean, dry bean, chickpea, **sorghum and millet** — Field Crops Research
  https://www.sciencedirect.com/science/article/abs/pii/S1161030117301247

## Cassava (CSM-MANIHOT / CSYCA: B01ND–B34ND, BR1FX–BR4FX, LAXS, SLAS, LLIFA, PARUE, …)
- Calibrated largely by **trial & error**; PARUE (radiation-use efficiency) is the
  yield-matching parameter; branching (BxxND) sets phenology; LAXS/SLAS set leaf area.
- Evaluation of DSSAT-MANIHOT-Cassava (irrigation benefits) — Agronomy Journal
  https://acsess.onlinelibrary.wiley.com/doi/full/10.1002/agj2.20876

## General DSSAT / calibration methods
- DSSAT v4 documentation, Vol. 1 — growth & development routines (parameter
  definitions & typical ranges) https://www.uni-goettingen.de/de/document/download/2c213d29fd50d7fc0e76d092aa2e75d9-en.pdf/CMRM_Supplemantary3_DSSAT4%20Volume%201_Description%20of%20Growth%20and%20Development%20Routines.pdf
- Estimating crop genetic parameters for DSSAT with modified PEST (GLUE vs PEST vs
  trial-and-error) https://www.sciencedirect.com/science/article/abs/pii/S1161030120300253

## How this informs the database
- **Bounds**: taken from the crop's `.CUL` MINIMA(999991)/MAXIMA(999992) rows.
  Crops without those rows (CROPGRO forages: Alfalfa, Brachiaria, Guinea grass;
  Strawberry; Sugarbeet; 2 sorghum params) need bounds from the DSSAT documentation
  above — left blank and flagged until confirmed (values are NOT guessed).
- **Step** (calibration granularity) is set by **sensitivity class**: high-sensitivity
  coefficients get a finer step (resolve their strong yield effect), low-sensitivity
  a coarser step. See `data/coefficients/sensitivity.csv`.
