# DSSAT gridded simulation & calibration tool — implementation plan

**Scope now:** West Africa (2,359-grid shapefile, W5E5 weather, ISIMIP sowing,
combined yield table, 5 crops).
**Built for:** any region in the world. Nothing is hard-coded to Africa — the
shapefile defines the grids, and every other input is a **fillable database**
that is pre-filled where regional data exists and left as an empty, correctly
formatted template otherwise.

---

## 1. Design principles
1. **Two mandatory user inputs:** a grid **shapefile** and the **crop(s)**.
2. **Browse for your machine's locations** (see §3): the tool does not assume
   where DSSAT or your data live — the user points to them once.
3. **Region-agnostic:** Africa data pre-fills; other regions get blank templates
   in the same format. A `README_INPUTS.md` documents every column.
4. **`-99` / `rainfed` / blank = "not applied / use default"** — a baseline runs
   with no management.
5. **CSV is the source of truth.** Editing a value in a CSV (in the app or in the
   folder) changes the run — no code edits.
6. **Calibration is mandatory** (genetic coefficients first).

## 2. The interface (local R Shiny app, `run_app.R`)
Opens in the browser, runs on the user's PC. Stages, with gates: upload shapefile
→ pick crops → pick simulation type → generate input databases → **review/fill**
→ build experiments → run (local or HPC) → calibrate → outputs.

## 3. Machine discovery — the user browses to their locations (NEW)
On first launch the app asks the user to **browse** to:
- **DSSAT install folder** (e.g. `C:\DSSAT48`, or `/home/user/dssat48` on Linux)
  — so the tool can find the **executable** (`DSCSM048.EXE` / `dscsm048`), the
  **Genotype** folder (for the `.CUL` coefficient bounds), and the standard
  **Soil/Weather** folders.
- **Data/project folder** — where the user's shapefile, weather, soil and outputs
  live (installs differ per machine).
These are saved in `config/settings.yaml` (`dssat_dir`, `data_dir`, `executable`)
so the user sets them once. The app auto-detects OS (`Sys.info()`) and builds all
paths with `file.path()`; if the executable isn't where expected it prompts again.

## 4. Data layers — all as fillable databases (per crop folder)
| Layer | File | Pre-filled (Africa) / empty (elsewhere) |
|---|---|---|
| Grid master | `grid_main.csv` | grid_id, field_id, weather_id, lat, lon, **soil_id**, elevation |
| Weather | staged from a **weather folder** the user browses to | file per grid `<WSTA>.WTH` |
| Soil | `SOIL.SOL` staged like weather; `soil_id` per grid | user's per-grid soils |
| Planting | `planting.csv` | sowing DOY (ISIMIP), method, population, spacing, depth |
| Initial conditions | `initial_conditions.csv` | residue, initial water/N |
| Fertilizer | `fertilizer.csv` | **multi-application** (`appl_no`): date, material, method, depth, N,P,K |
| Organic/residue | `organic.csv` | multi-application |
| Irrigation | `irrigation.csv` | **multi-application**: management, method, amount, date, threshold |
| Tillage | `tillage.csv` | multi-application |
| Chemicals | `chemical.csv` | multi-application |
| Simulation controls | `simulation_controls.csv` | start year, NYERS, water/N/CO2 switches, methods |
| Automatic management | `automatic_management.csv` | planting/irrigation/N/harvest windows |
| Cultivars | `cultivars_initial.csv` (**wide**: crop, variety_name, coefficients) | from Variety_data.xlsx |
| Coefficient ranges | `coefficient_ranges.csv` | from the DSSAT default DB (§6) |
| Observations | `observations.csv` | grid_id, year, obs_yield |

## 5. Simulation types & the CORRECT DSSAT invocation (per DSSAT's own tools)
The app asks which analysis to run and calls the model accordingly (verified
against `C:\DSSAT48\Seasonal\` etc.):
| Type | Files | Command | Notes |
|---|---|---|---|
| Experimental | `.??X` | `DSCSM048 A <batch>` / per-treatment | one season as reported |
| **Seasonal** | **`.SNX`** | **`DSCSM048 N DSSBatch.v48`** (mode **N**, **no module code**) | many weather years; **NOT** the `<MODULE> B` batch I first used |
| Sequential | `.SQX` | `DSCSM048 Q DSSBatch.v48` | crop rotations, carryover |
| Spatial | `.??X` (many grids) | `DSCSM048 S ...` / batch | same experiment across grids |
**Correction to implement:** seasonal runs use run mode **N** and call
`DSCSM048` **without** the crop module (DSSAT reads the crop from each
experiment), so one call handles all crops. Gridded multi-year = **Spatial ×
Seasonal**. I will confirm each mode letter against the user's install before use.

## 6. Coefficient ranges & sensitivity — ALL crops
- **Bounds:** `scripts/build_default_ranges.R` reads every `.CUL` in the DSSAT
  Genotype folder → `data/coefficients/coefficient_ranges_default.csv`
  (52 crops, 878 rows) using each crop's MINIMA/MAXIMA. **Done.**
- **Missing bounds** (6 crops without MINIMA/MAXIMA rows): fill from DSSAT
  documentation / `.ECO`/`.SPE` — flagged, never guessed. **To do.**
- **Sensitivity → step:** `data/coefficients/sensitivity.csv` rates each
  coefficient high/medium/low; step = `(max-min)/{40,20,10}`. Currently the
  **5 focus crops**; **extend to ALL crops** from literature. **To do.**
- **References:** `data/references/coefficient_sensitivity_references.md`.
  **Download the open-access PDFs into `data/references/*.pdf`** so the tool is
  self-contained when distributed. **To do.**

## 7. Calibration (mandatory)
1. **Screen** each initial variety (wide `cultivars_initial.csv`) across grids vs
   observed → best variety per region/country.
2. **Combinations** of coefficients within `[min,max]` (full factorial for few
   parameters, Latin-Hypercube/random beyond) around the best variety.
3. **Write** each combination into a working `.CUL` (fixed-width edit; masters
   untouched); run; score at grid/region/country; keep a validation history.
4. **Refine** ranges around the best (coarse → fine).

## 8. Outputs
Persistent `Outputs/`: `runs/<Crop>/` (Summary.OUT, WARNING.OUT, FileX, batch),
`summary/<Crop>_summary.csv` (grid × year × yield), `rasters/` (per-year + mean
GeoTIFF, 0.5°, EPSG:4326).

## 9. Portability & HPC
- Windows and Linux via `settings.yaml` + OS detection.
- Grids already chunk into ≤99-treatment experiments → map to a **SLURM job
  array** (`submit.sh`, one task per chunk) for cluster runs; the app prepares
  inputs, the cluster does the heavy run.

## 10. Global expansion — how another region uses it
1. Provide a **grid shapefile** with a grid-ID column (any region).
2. Point the app to your **weather folder** (`.WTH` per grid) and a **`SOIL.SOL`**;
   set `weather_id`/`soil_id` in `grid_main.csv`.
3. Coefficient **ranges ship for all crops** (from DSSAT) — no regional data
   needed for calibration bounds.
4. Fill the management CSVs (or leave blank for a rainfed, no-input baseline).
Everything else is identical to the Africa workflow.

## 11. Status / roadmap
**Done:** grid DB, management DBs (multi-application), FileX builder (single &
multi-year), weather staging, runner (persistent outputs), rasteriser, variety
screening, multi-scale validation, coefficient extractor, **default range DB
(all crops) + sensitivity steps + references**.
**Next (in order):**
1. Download & bundle reference PDFs.
2. Extend sensitivity ratings to all crops; fill the 6 missing-bound crops.
3. Fix seasonal to run mode **N** / `.SNX` / no-module call.
4. `settings.yaml` + machine discovery (browse for DSSAT & data folders).
5. Wire management CSVs into FileX sections (fertiliser first).
6. The Shiny app (Steps 1–3 first: shapefile → crops → generate).
7. SLURM `submit.sh` for HPC.
