# DSSAT inputs for West Africa: all 2,359 grid cells, best calibrated parameters

Prepared by Ponraj.

This folder has one DSSAT 4.8 input set per crop: Maize, Rice, Sorghum, PearlMillet and Cassava.
Each set covers all 2,359 grid cells (0.5°) of the study area.
It uses the best calibrated parameters of every province.
One run of DSSAT simulates every cell for every season from 1979 to 2017, with W5E5 weather.

## What is in a crop folder

| File | Content |
|---|---|
| `WA<cr><nnnn>.SNX` | FileX files with at most 99 treatments each. One treatment is one grid cell; its name (TNAME) is the GridID. |
| `<XX>048.CUL` | One cultivar per calibrated province (`WA0001`, `WA0002`, …). The cultivar name is the province; `CULTIVARS.csv` maps every code to its province and calibration run. |
| `<XX>048.SPE`, `<XX>048.ECO` | Species and ecotype files. In Sorghum, a few provinces have their own ecotype (`WAE001` …) that carries their calibrated radiation-use efficiency. |
| `WA.SOL` | Soils of all cells. |
| `<station>.WTH` | W5E5 daily weather, 1979–2019, one station per cell (see "Weather" below). |
| `DSSBatch.v48` | Batch file listing every treatment of every FileX. |
| `DSSATPRO.*`, `MODEL.ERR` | DSSAT settings of the build environment (DSSAT installed in `/opt/dssat`). |
| `CELLS.csv` | One row per cell: GridID, lon/lat, country, province, FileX and treatment number, cultivar code, the province whose set it uses, whether it was filled from the nearest cell, weather station, soil, sowing date, N rate, plant population, irrigation. |
| `CULTIVARS.csv` | One row per cultivar code: province, calibration run, number of cells, ecotype, coefficients and calibrated management (sowing offset, fertiliser, density, irrigation, cassava harvest day). |

In each FileX, a treatment's `CU` level points to the cultivar of its province.
Cells of provinces without a calibrated set use the set of the nearest calibrated cell (`filled_from_nearest = TRUE` in `CELLS.csv`).

## Management

Management is the same as in the final calibration run:

- **Sowing:** each cell's sowing-calendar date plus its province's calibrated offset, on a fixed date. There is no automatic sowing.
- **Nitrogen:** the province's calibrated nitrogen, either a factor on the cell's own rate or a fixed amount.
- **Plant density:** each cell's density, adjusted by the province's calibrated change.
- **Irrigation:** rice uses the practice calibrated for its province (rainfed, bunded, flooded, or supplemental irrigation). The other crops are rainfed.
- **Cassava harvest:** on a reported date, 330 or 360 days after planting depending on the province (`CELLS.csv`).

## Running

DSSAT 4.8 must be called by its full path:

```bash
bash run_dssat.sh Maize /full/path/to/dscsm048
```

This is the same as running `cd Maize; /full/path/to/dscsm048 N DSSBatch.v48`.

`Summary.OUT` has one line per cell and season. The `TNAM` column holds the GridID, and `HWAM` holds the yield (kg/ha dry matter).

Run times on one core, for the whole crop (2,359 cells × 39 seasons), on the PIK cluster:

- Maize, Sorghum and PearlMillet: about 25 minutes each
- Rice: about 35 minutes
- Cassava: about 4 hours

To run in parallel, split `DSSBatch.v48` into several batch files of whole FileX files, and run each one in its own copy of the folder.

If you use your own DSSAT installation, its `DSSATPRO` file applies; the `DSSATPRO.*` files here are for the build environment.
The `.CUL`, `.SPE` and `.ECO` files in the folder are the ones used, so keep them.

## Weather

The `.WTH` weather files are not in the repository (about 1.3 GB per crop).
Each cell's station is in the `weather_station` column of `CELLS.csv`; the files are the pipeline's W5E5 weather (`inputs/weather/W5E5/<station>.WTH`, 1979–2019).
Before running, put every station of the crop into its folder, for example by linking them:

```bash
cd Maize
for s in $(tail -n +2 CELLS.csv | cut -d, -f12 | tr -d '"' | sort -u); do ln -sf /path/to/W5E5/$s.WTH .; done
```

To send a folder elsewhere with the weather, copy it with the links resolved (`rsync -aL Maize/ dest/Maize/` or `tar -chzf Maize.tar.gz Maize`).

## Check

Each crop folder was run as delivered, and its `Summary.OUT` was checked: 92,001 rows, every cell with all 39 seasons, and every row on its cell's FileX and treatment in `CELLS.csv`.
A few provinces were also compared, cell by cell, with the earlier per-province input folders. These include provinces with filled cells, every rice practice, every sorghum RUE province and both cassava harvest days.
Sowing, maturity and harvest dates are identical, and so is the yield, with two exceptions:

- **Sorghum:** in about 0.1 % of seasons the yield differs by 1 kg/ha. This is rounding from carrying the RUE in the ecotype rather than in the species file.
- **Rice:** in about 1 % of seasons the yield differs by a few kg/ha (at most about 50). DSSAT keeps some rice state from one treatment to the next, so the result depends on the run order. A cell run on its own gives exactly the earlier result.

The results are in `CHECK_<Crop>.txt`.
