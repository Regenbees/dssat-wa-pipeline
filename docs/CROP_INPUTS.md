# DSSAT inputs required per crop (exploration notes)

This documents what the FileX generator needs to build a valid DSSAT experiment,
and how those inputs differ by crop. It is based on the DSSAT 4.8 example
experiments shipped in `C:\DSSAT48\<Crop>\`.

## What every DSSAT run needs

Regardless of crop, a run resolves three external files by code, so these must
exist in the DSSAT directories (or be staged into the run folder):

| Input | Referenced by | Lives in | Notes |
|-------|---------------|----------|-------|
| **Weather** | `WSTA` (4–8 char code) in FIELDS | `C:\DSSAT48\Weather\<WSTA>.WTH` (or `<WSTA><yr>.WTH`) | daily SRAD, TMAX, TMIN, RAIN |
| **Soil**    | `ID_SOIL` (10 char) in FIELDS | `C:\DSSAT48\Soil\*.SOL` | layered profile; must contain the id |
| **Cultivar**| `INGENO` (6 char) in CULTIVARS | `C:\DSSAT48\Genotype\<MODEL>.CUL` | coefficients calibrated by this tool |

## FileX sections the generator populates

- **TREATMENTS** — one row per grid cell, cross-referencing the level numbers below.
- **CULTIVARS** — `CR` (crop code) + `INGENO` (variety) + name.
- **FIELDS** — `WSTA` (weather) + `ID_SOIL` (soil) + coordinates.
- **INITIAL CONDITIONS** — one level per grid; `ICDAT` tied to planting.
- **PLANTING DETAILS** — `PDATE`, population, spacing, depth.
- **SIMULATION CONTROLS** — one level per management combo; sets the water and
  nitrogen switches, planting = reported, `START = P` (begin at planting).

Irrigation and fertiliser are driven through SIMULATION CONTROLS automatic
management (no explicit schedules needed):

- `irrigation = automatic` → `IRRIG = A` (irrigate to demand); `rainfed` → `IRRIG = N`.
- `nitrogen = automatic`   → `FERTI = A`, `NITRO = Y`; `none` → `FERTI = N`, `NITRO = N`.

## Crop registry (`config/crops.csv`)

| Crop | CR | FileX ext | Run module | Cultivar file | Example template |
|------|----|-----------|------------|---------------|------------------|
| Maize        | MZ | .MZX | MZCER048 | MZCER048.CUL | Maize/UFGA8201.MZX |
| Rice         | RI | .RIX | RICER048 | RICER048.CUL | Rice/DTSP8502.RIX |
| Cassava      | CS | .CSX | CSYCA048 | CSYCA048.CUL | Cassava/CCPA7801.CSX |
| Pearl millet | ML | .MLX | MLCER048 | MLCER048.CUL | PearlMillet/ITHY8201.MLX |
| Sorghum      | SG | .SGX | SGCER048 | SGCER048.CUL | Sorghum/CSKU8201.SGX |
| Wheat        | WH | .WHX | WHCER048 | WHCER048.CUL | SensWork/UKAL2501.WHX |
| Soybean      | SB | .SBX | CRGRO048 | SBGRO048.CUL | Soybean/CLMO8501.SBX |

Note the run **module** (passed to `DSCSM048.EXE`) is not always the cultivar
file stem: CERES crops match (e.g. `MZCER048`), but CROPGRO crops (soybean,
drybean, …) run as `CRGRO048` while their coefficients live in `SBGRO048.CUL`.

Cassava has two models in 4.8 — `CSYCA048` (MANIHOT, the default used here) and
`CSCAS048` (classic GUMCAS). Both contain the example cultivars, but in this
DSSAT 4.8 install only `CSYCA048` runs the example cleanly, so it is the
registry default; switch the `run_module` column to change which one is used.

### Filename must match the experiment code

DSSAT (notably the cassava/CSYCA model) reconstructs the FileX filename from the
8-character experiment code in the `*EXP.DETAILS` line and reopens it. The
generator therefore names each FileX with an exact 8-character base that equals
that code (`GRID<CR>01.<ext>`, e.g. `GRIDMZ01.MZX`). If you rename a generated
FileX, keep the base 8 characters and update the `*EXP.DETAILS` code to match,
or the run fails with a "file not found, unit 23" error.

Crop-specific coefficients most worth calibrating (for the calibration loop):

| Crop | Sensitive cultivar coefficients |
|------|---------------------------------|
| Maize        | P1, P2, P5 (phenology); G2, G3 (grain number/size); PHINT |
| Rice         | P1, P2R, P5, P2O; G1, G2, G3, G4 |
| Sorghum / Millet | P1, P2O, P2R, P5; G1, G2 |
| Cassava      | B01ND, B12ND … (branching), and duration/partitioning params |
| Wheat        | P1V (vernalisation), P1D (photoperiod), P5; G1, G2, G3 |
| Soybean (CROPGRO) | CSDL, PPSEN, EM-FL, FL-SH, FL-SD, SD-PM; WTPSD, SFDUR |

## Weather files (per-grid)

The generator sets `WSTA` (the FIELDS weather station) to the 4-character
**GridID**. DSSAT then resolves the weather file `<GridID><YYNN>.WTH`, where
`YY` is the 2-digit start year and `NN` the number of years the file spans.
Example: GridID `AAAA` with a 1979-start, 41-year file → `AAAA7941.WTH`
(covers 1979-2019). These files must sit in the DSSAT `Weather` directory
(or be staged into the run dir). The framework does not yet generate them —
supply them, or a weather-file builder can be added from gridded climate data.

## Observed yields → observations file

`scripts/12_prepare_observations.R` turns the combined West-Africa yield table
(`Obs_data/Combined_Country_harvst_spam_WA.csv`: GridID, Year, Crop, Lon, Lat,
yield, Source) into a GridID-keyed observations file for one crop, source and
period. `scripts/13_build_grid_db_from_obs.R` goes further and emits a matched
pair — a grid database (for FileX) and a row-aligned observations file — so the
validation join is simply by treatment number (TRNO).

Caveats: the observed table mixes three sources (`harvst_stat`, `MAPSPAM`,
`Country_level`); pick one for a clean comparison. Cassava values include
fresh-weight/outlier records (up to ~184,000 kg/ha) — cap with `max_yield`
and confirm units match DSSAT's `HWAM` (dry storage root) before comparing.
Cultivar and soil in the generated grid database are single template defaults
(placeholders) until per-grid values are supplied.

## Management databases (fillable, auto-generated)

`scripts/22_build_management_db.R` generates per-grid management templates from
the shapefile grid names and the ISIMIP sowing calendar
(`ISIMIP_Sowing/ISIMIP_Sowing_Dates.csv`). One default row per grid × crop;
`-99` means "not applied / use the crop default", `rainfed` means no irrigation.
Users edit these (or add rows) to specify real management.

| File | Purpose | Key columns (DSSAT section) |
|------|---------|------------------------------|
| `sowing_dates.csv` | crop calendar | `planting_doy` (from ISIMIP), `planting_year`, `ppop`, `plrs_cm`, `pldp_cm`, `plme` (PLANTING) |
| `fertilizer.csv` | fertiliser applications | `appl_no`, `fdate_dap`, `fmcd` (material, e.g. FE005 urea), `facd` (method), `fdep_cm`, `famn_kgN_ha`, `famp_kgP_ha`, `famk_kgK_ha` (FERTILIZERS) |
| `irrigation.csv` | water management | `management` (rainfed/automatic/reported), `imethod`, `iamount_mm`, `idate_dap`, `ithreshold_pct` (IRRIGATION) |
| `tillage.csv` | tillage | `tdate_dap`, `timpl`, `tdep_cm` (TILLAGE) |

First step needs only the shapefile: every grid gets a row with the ISIMIP
sowing date filled in and all management set to none, so a baseline (no
fertiliser, rainfed, no tillage) runs immediately. The generated files are
git-ignored (regenerable); the schema lives in `R/management_db.R`.

## Grid database schema (`data/grid/grid_database_template.csv`)

One row per grid cell × crop. Populate from your shapefile's grid IDs.

**Required:** `grid_id`, `crop`, `cultivar` (INGENO), `soil_id`, `weather`,
`plant_date` (`YYYY-MM-DD`, `YYYYDDD`, or `YYDDD`).

**Optional** (blank or `-99` = keep the template default): `cultivar_name`,
`irrigation` (`rainfed`|`automatic`), `nitrogen` (`none`|`automatic`),
`plant_pop`, `row_spacing`, `plant_depth`, `lat`, `lon`, `elev`.

## Current limitations / future inputs

- Fertiliser is automatic or off; explicit N schedules (amount/date/depth) are
  a planned column set writing a FERTILIZERS section.
- Irrigation is automatic or rainfed; explicit irrigation schedules are planned.
- INITIAL CONDITIONS soil-water is inherited from the template profile; matching
  it to each grid's own soil layers is a future enhancement.
- Shapefile attributes are read via CSV export today; a direct `sf`-based reader
  can be added to populate the database from the shapefile in one step.
