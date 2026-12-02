> **Historical notes of the PIK set-up (2026-09), kept as a record.** The paths below are those of the PIK cluster.
> To set up any other cluster use `docs/PORTING.md`, `hpc/sites/TEMPLATE.env` and `slurm/build_dssat.sh`. (HISTORICAL NOTES)

# DSSAT West Africa calibration - PIK cluster package (project climakid)

54420 calibration simulations across 5 crops, 2359 grid cells, 1979-2019.

## Cluster limits this plan is built around

Confirmed from the PIK HPC2024 User Guide (hpc_dkrz/PIK_HPC.docx) except
where marked TODO - those still need on-cluster verification (mainly your
real SLURM account name and the Fortran/GDAL toolchain) before this will run.

- compute node: 100 cores/node (CONFIRMED - 2x64-core AMD EPYC 9554),
  24h max wall-time per array task (targets QOS "short", the default -
  no special access needed; PIK uses QOS tiers, not one flat cap like
  Levante had - "medium" allows up to 7 days if bigger chunks are ever wanted)
- **100 nodes assumed for this plan** - a modest starting point out of
  courtesy to other cluster users, well under the ~140-node theoretical
  ceiling under "short" QOS's 18000-CPU-across-your-jobs limit (also
  confirmed) - raise with --max-total-nodes=N once real cluster load looks
  favourable ('sinfo', 'squeue')
- no node-local scratch disk on CPU nodes (CONFIRMED - only GPU nodes have
  /localscratch); /p/tmp is the shared parallel filesystem, auto-cleaned
  after a period of inactivity (CONFIRMED) - fine for per-run scratch since
  jobs touch it constantly while running

## How the work is split, in plain terms

Think of the whole job as a very large pile of independent experiments. Each
experiment is one row of a crop's calibration database: a specific set of
genetic coefficients, a fertiliser level and a sowing date. Nothing in one
experiment depends on the result of any other, which is what makes this easy
to spread out.

**Level 1 - one crop per dedicated group of nodes ("5 computers").** Five
independent SLURM job arrays are submitted, one per crop, each with its own
fixed node count - see the table below. Maize never waits for cassava, and
if one crop's array fails the other four keep going. Node counts are NOT
1-each: cassava's ~360-day cycle costs ~7x a cereal's simulation, so 1 node
each would leave cassava running for ~17 days while most of the 100 nodes
this plan assumes sit unused. Instead a greedy allocator hands out the
available slots one at a time to whichever crop currently has the longest
projected finish time, which balances all five to within a few hours of
each other - see the table.

**Level 2 - inside one node, many simulations at once.** A node has 100
cores, and each core is its own independent lane: it pulls the next queued
iteration (one row of the calibration database), builds that iteration's
inputs, runs its WHOLE 2,359-grid/41-year domain as ONE combined DSSAT batch
process (not split into separate launches - this pays DSSAT's own startup
cost once per iteration, not many times), scores it, deletes its own scratch
directory, and immediately pulls the next iteration. A slow iteration never
stalls the other 100 lanes. This chains through 24h array tasks until
that crop's whole database is done.

**Nothing is shared while running.** Every DSSAT process gets its own private
directory holding its own FileX, cultivar file, soil and just the weather
stations it needs. Two processes can never overwrite each other's files.

## Work plan

| crop        | coefs |   runs |    core-h | nodes | wall (h) | array tasks | runs per task |
|---|---|---|---|---|---|---|---|
| Maize       |     4 |   9765 |      4297 |     5 |      8.6 |          25 |           391 |
| Rice        |     5 |   9003 |      3961 |     5 |      7.9 |          23 |           392 |
| Cassava     |     8 |  16587 |     70218 |    80 |      8.8 |         166 |           100 |
| PearlMillet |     5 |  11808 |      5196 |     6 |      8.7 |          30 |           394 |
| Sorghum     |     4 |   7257 |      3193 |     4 |      8.0 |          19 |           382 |

Total **54,420 runs**, 86,865 core-hours, 100 nodes (sums to the ASSUMED
(TODO confirm) node ceiling of 100). **~9 h wall clock (~0.4 days)**
- cassava, at 81% of the total core-hours, still gets the most
nodes and is the slowest of the five to finish; that is the balance point,
not a stall. If this is still too slow once the real cluster limits are
confirmed, the two levers are: (a) ask PIK HPC support for a higher
concurrent-job/node limit for this project, citing this workload, or (b)
reduce cassava's own search space (fewer sow-offset levels in
`36_build_calibration_db.R` / `45_build_full_permutation.R`) so there is
less of the expensive work to begin with. Asking for more nodes than the
account is actually granted would do nothing on its own - SLURM enforces
whatever the real ceiling is regardless of what this plan assumes.

## Step by step

**On the workstation**

```bash
# 1. (re)build this package after any input or database change - writes to
#    hpc_pik/ (a NEW folder, separate from the old hpc_dkrz/ Levante package)
Rscript dssat-autocal/scripts/42_build_hpc_package.R

# 2. copy it over. Only needed if pushing via rsync/ssh from here - skip if
#    you're copying dssat_wa/ across some other way (as planned). CONFIRMED:
#    this lands FLAT - hpc_pik/'s CONTENTS go straight into dssat_wa/, no
#    nested subfolder (PKG_ROOT above already accounts for this).
bash transfer/02_rsync_to_cluster.sh <user>@hpc.pik-potsdam.de:/p/tmp/ponraj/dssat_wa
```

**On the cluster, once**

```bash
# 0. TODO CONFIRM the values marked TODO in slurm/config.env before anything
#    else - none of the steps below will work with the Levante-carried-over
#    placeholders still in place.
sacctmgr show assoc where user=$USER      # your real SLURM account(s)
                                           # (config.env's HPC_ACCOUNT=agrica
                                           # is CONFIRMED for user ponraj -
                                           # re-check if you ever switch users
                                           # or projects again)
sinfo -s                                  # confirm partition names or changes
# Fortran compiler: CONFIRMED gcc/15.2.0 (found while building DSSAT below,
# already set as DSSAT_MODULE in config.env) - no need to search again.
# GDAL/PROJ/SQLite3/GEOS: CONFIRMED real modules exist (gdal/3.13.0,
# proj/9.5.1, sqlite3/3.44.2, geos/3.12.1 - already set as GDAL_MODULE/
# PROJ_MODULE/SQLITE_MODULE/GEOS_MODULE in config.env) - no manual path-
# hunting needed here, unlike the earlier Levante deployment.

# 3. build DSSAT COMPLETELY SEPARATELY from this package (it is not built
#    into hpc_pik/ at all - DSSAT_EXE in config.env points outside it, at
#    /p/projects/climakid/dssat485/dscsm048). Everything lives directly
#    under that dir; only the disposable build/ scratch dir is a subfolder.
#    Built under /p/projects (persistent, backed up), NOT /p/tmp (scratch,
#    auto-purged) - see the DSSAT_EXE comment in config.env.
mkdir -p /p/projects/climakid/dssat485 && cd /p/projects/climakid/dssat485
git clone https://github.com/DSSAT/dssat-csm-os.git .
git clone https://github.com/DSSAT/dssat-csm-data.git /p/tmp/ponraj/dssat-csm-data
cp -r /p/tmp/ponraj/dssat-csm-data/* Data/ && rm -rf /p/tmp/ponraj/dssat-csm-data

# CONFIRMED: this cluster's toolchain needs the same fix Levante did - the
# CMake compiler test fails to link with '-static' ('cannot find -lm'/
# '-lc' - no static libc/libm on this system either). Disable it:
grep -n '\-static' cmake/Modules/SetFortranFlags.cmake   # find the real line number here, it shifts between versions
sed -i '<LINE>s/^/#/' cmake/Modules/SetFortranFlags.cmake   # replace <LINE> with the number from grep above
rm -rf build   # if you already tried building once - CMake caches the failed compiler-test result

module load cmake gcc/15.2.0   # CONFIRMED module name
mkdir build && cd build
cmake .. -DCMAKE_INSTALL_PREFIX=/p/projects/climakid/dssat485 -DCMAKE_Fortran_COMPILER=$(which gfortran) -DCMAKE_BUILD_TYPE=RELEASE
make -j4
cp bin/dscsm048 /p/projects/climakid/dssat485/
cp -r /p/projects/climakid/dssat485/Data/* /p/projects/climakid/dssat485/   # flatten
                                               # - DSSATPRO.L48 was generated assuming this layout

# DSSATPRO.L48 needs its paths pointed at this install, and DSSAT looks for
# it (and MODEL.ERR) in the SAME directory as the executable, not the cwd:
sed -i "s#/usr/local#/p/projects/climakid/dssat485#g" /p/projects/climakid/dssat485/DSSATPRO.L48

# test: run a sample experiment, confirm a real Summary.OUT comes out
cd /p/projects/climakid/dssat485/Maize && ../dscsm048 A UFGA8201.MZX && tail -5 Summary.OUT

# 4. R module is already confirmed (R/4.3.2, PIK_HPC.docx) and set in
#    config.env - just verify it loads and matches what's baked in:
module load R/4.3.2
R --version

# 5. R packages - install to a personal library, the system one is read-only.
#    terra needs GDAL/PROJ/SQLite3/GEOS - CONFIRMED real modules exist here
#    (unlike Levante, which needed hand-wired GDAL_HOME/PROJ_LIB paths and
#    LD_LIBRARY_PATH surgery). Just load them; terra's own configure script
#    auto-detects gdal-config/geos-config/proj via PATH/PKG_CONFIG_PATH once
#    the modules are loaded - no manual --with-gdal-config= etc needed.
module load "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE"
mkdir -p ~/R/library
echo 'R_LIBS_USER=~/R/library' >> ~/.Renviron
Rscript -e 'install.packages("remotes", repos="https://cloud.r-project.org", lib="~/R/library")'
Rscript -e 'remotes::install_version("terra", repos="https://cloud.r-project.org", lib="~/R/library")'
#   if auto-detection somehow fails, fall back to explicit configure.args
#   pointing at 'which gdal-config'/'which geos-config' (find them after
#   the module load above), same idea as Levante's install needed throughout.
#   only needed for the raster step; 'parallel' (used by the calibration
#   itself) is base R and needs none of this

# 6. tell the scripts your real account (the only remaining TODO)
vi slurm/config.env      # HPC_ACCOUNT - everything else is confirmed and filled in

# 7. SMOKE TEST FIRST - a few iterations, one crop, before burning real
#    allocation. Each core runs ONE iteration alone (~20-30 min for maize -
#    do not expect this to finish in a minute); --cores=N tests N iterations
#    running truly in parallel, more than N is pointless here since there is
#    nothing extra for the spare cores to do. PIK's docs demonstrate
#    'srun --pty bash' for interactive sessions (not 'salloc') - following
#    that convention here:
srun --account=$HPC_ACCOUNT --partition=$HPC_PARTITION --qos=short --time=01:00:00 --cpus-per-task=3 --pty bash
module load "$R_MODULE" "$DSSAT_MODULE"   # do not rely on them carrying over from your login shell
Rscript scripts/hpc_run_iterations.R Maize --rows=1:3 --cores=3
#   expect one line per iteration with d=, RMSE=, PBIAS= and result files in
#   results/Maize/: summary_task0001_coreNN.csv (appended, one row/iteration)
#   plus grid/, subnational/, national/, summary_out/ (one file PER
#   ITERATION in each, named by run_id - see 'Where the output goes' below).
#   If this works, everything works.
```

**The production run**

```bash
# 8. submit everything. The five crop arrays go first; the raster job is
#    submitted with a dependency so it starts only after all five succeed.
bash slurm/submit_all.sh

# 9. watch
squeue -u $USER
tail -f logs/Cassava_*.out     # the slowest crop - the one worth watching
seff <jobid>                   # after a task finishes, check CPU/memory efficiency (PIK_HPC.docx best practice)

# 10. if a single array task fails or hits the wall/QOS limit, resubmit just it:
sbatch --array=7 slurm/job_Maize.sbatch
```

**Results**

```bash
# 11. rank the calibration (also run automatically by job_rasters). Only
#     runs with >15 matched observation years AND a biophysically plausible
#     anthesis-to-maturity duration for that crop (see PHENOLOGY_RANGES in
#     hpc_collect.R) are eligible to win - see the eligibility line it prints
#     per crop before the ranked table.
Rscript scripts/hpc_collect.R                # all crops, objective = d
Rscript scripts/hpc_collect.R Maize RMSE     # one crop, different objective

# 12. yield rasters for every year, from the winning parameter set
Rscript scripts/hpc_rasterize_best.R
```

## Where the output goes

```
results/<Crop>/summary_taskNNNN_coreNN.csv   one row per calibration run,
                                       whole domain, APPENDED per worker (not
                                       one file per iteration - this is the
                                       small table hpc_collect.R scans to
                                       rank every iteration): coefficients
                                       tried + n_grids, n_obs, n_years
                                       (distinct calendar years matched, out
                                       of 41), year_min/max, sim_mean/min/
                                       max, obs_mean/min/max (all kg/ha), R2,
                                       r, d, MAE, RMSE, nRMSE, NSE, PBIAS +
                                       mean phenology (EDAP/ADAP/MDAP/EM2MAT)

results/<Crop>/grid/<run_id>.csv       the same metrics PER GRID CELL for
                                       that one iteration, plus lon/lat/
                                       region/country. sim/obs mean/min/max
                                       are TEMPORAL - across that one cell's
                                       matched years, with sentinel (0/-99/
                                       -999) and per-grid statistical (IQR)
                                       outliers already removed from BOTH
                                       the observed and simulated yield
                                       before aggregating (flag_outliers(),
                                       hpc_common.R). One file per
                                       ITERATION, not appended - kept until
                                       the best run is picked, then cleaned
                                       up by hand.
results/<Crop>/subnational/<run_id>.csv   the same metrics per admin-1
                                       region, for that one iteration.
                                       sim/obs mean/min/max are SPATIO-
                                       TEMPORAL - pooled across every
                                       (already outlier-cleaned) grid AND
                                       every matched year in that region;
                                       min/max are the single lowest- and
                                       highest-yielding grid-year in the
                                       pool, not an average of per-grid
                                       extremes. One file per iteration.
results/<Crop>/national/<run_id>.csv   the same metrics per country
                                       (spatio-temporal, as above). One
                                       file per iteration.
results/<Crop>/summary_out/<run_id>/Summary.OUT   the raw DSSAT output for
                                       that iteration (all 2,359 grids x 41
                                       years, untouched - sowing/harvest
                                       dates and everything else DSSAT
                                       reported), archived before the
                                       iteration's scratch directory is
                                       deleted. This is what
                                       hpc_rasterize_best.R reads later for
                                       the winning run - no DSSAT re-run.
results/<Crop>/obs_outliers.csv        observation rows dropped as outliers
                                       (sentinel or statistical) before any
                                       iteration is scored, written once
                                       when this crop's observations load

results/<Crop>_ranked.csv              ELIGIBLE tasks merged, best row first -
                                       the single DOMAIN-WIDE winner (simple
                                       report only - rasters use the per-grid
                                       winners below, not this row)
results/<Crop>_metrics_grid.csv        every iteration's grid/ files merged
                                       (ALL iterations, not just eligible ones)
results/<Crop>_metrics_subnational.csv every iteration's subnational/ files merged
results/<Crop>_metrics_national.csv    every iteration's national/ files merged
results/<Crop>_best_per_grid.csv       written by hpc_rasterize_best.R: one row
                                       per grid, which ELIGIBLE run won it and
                                       its metrics (composite_score ranked only
                                       against the other eligible runs covering
                                       that same grid, not the whole domain)
results/_best_per_crop.csv             the domain-wide winning row for each of
                                       the 5 crops (from <Crop>_ranked.csv)

results/rasters/<Crop>/
   <Crop>_yield_1979.tif ... _2019.tif   one GeoTIFF per year (real per-year
                                         data, mosaicked from each grid's own
                                         best-scoring eligible run's archived
                                         Summary.OUT - see <Crop>_best_per_grid.csv)
   <Crop>_yield_1979-2019.tif            all years as one multi-layer stack
   <Crop>_yield_mean.tif                 long-term mean
   <Crop>_MDAP_<year>.tif                phenology per year, only if you pass
                                         --vars= explicitly (default is yield only)
   <Crop>_grid_year.csv                  the tidy grid x year table behind them,
                                         with best_run_id showing which run each
                                         grid's rows came from
   <Crop>_region_year.csv / _region_summary.csv     subnational validation
   <Crop>_country_year.csv / _country_summary.csv   national validation
```

All rasters are 0.5 degrees, EPSG:4326, LZW-compressed, NA = -9999. Cereal
yields are HWAM (kg dry matter/ha); cassava is HWAHF (kg **fresh** weight/ha,
~4.5x the dry figure) - the two are not directly comparable.

**Why the calibration itself does not store every year, and why rasters are a
mosaic, not one run.** Keeping all grid-years for all runs would be 2,359
cells x 41 years x ~50,000 runs, roughly 4.8 billion values, so the
calibration keeps only aggregate metrics per run - but it DOES archive each
iteration's full raw Summary.OUT (2,359 x 41 values, ~68 MB) under
results/<Crop>/summary_out/<run_id>/. hpc_rasterize_best.R reads those
archives directly - no DSSAT re-run - and, because a single global
parameter set does not fit every grid equally well, picks the best-scoring
ELIGIBLE run PER GRID (see hpc_ranking.R) rather than one winner for the
whole domain, then mosaics each grid's own best run into the final rasters.
Pass --run-id=XXX instead to rasterise one specific run across the whole
domain (e.g. for spot-checking a candidate).

## Layout

```
calibration_db/  one CSV per crop + _work_plan.csv
inputs/          project/ soil/ sowing/ obs/ lookup/ genotype/ templates/ weather/
R/               the autocal library (sourced by the workers)
scripts/         hpc_common.R        shared: build + run one simulation
                 hpc_ranking.R         shared: composite score + eligibility gate
                 hpc_run_iterations.R  array worker (the calibration)
                 hpc_collect.R         merge + rank the finished tasks
                 hpc_rasterize_best.R  mosaic each grid's best archived run,
                                       write yearly rasters (no DSSAT re-run)
                 hpc_export_yields_xlsx.R  spot-check a few rows as .xlsx
slurm/           config.env, job_<Crop>.sbatch x5 (each with its own node
                 count and %throttle baked in), job_rasters.sbatch, submit_all.sh
results/         see above
scratch/         per-task working directories, deleted as soon as a run is scored
                 (points at SCRATCH_DIR - the shared /p/tmp parallel
                 filesystem, see config.env - CPU nodes have no local disk,
                 per PIK_HPC.docx; only GPU nodes have /localscratch)
logs/            SLURM stdout/stderr
```

Each array task writes only its own files, so a task that hits the wall limit
or fails can be resubmitted alone without disturbing the rest;
`hpc_collect.R` merges whatever is present.

Weather (1.3 GB) is not copied into the package by default; the rsync script
sends it separately and resumably. Pass `--with-weather` to the builder to
embed it instead.

Note: `RICER048.ECO` does not exist - CERES-Rice ships without an ecotype
file. This is expected, not a staging error.

---
## Update 2026-10-24: allocated-practice rice calibration and one core per iteration
- `scripts/94b_collect_practice_evidence.R`, `scripts/94_allocate_practice.R`, `scripts/92_irrigation_recalibration.R` (`seed --alloc=`, `finalize`) and `slurm/run_allocated_calibration.sh`:
  allocate ONE water practice per province (`rainfed | bund | supp<mm> | bundsupp<mm> | flood<mm>`) from the practice screening, then calibrate the genetic coefficients automatically with that
  practice fixed (seed -> refinement rounds -> finalize -> `Rice_final_run_db.csv` with `irr_mode`). Run: `bash slurm/run_allocated_calibration.sh --alloc=calibration_db/Rice_practice_allocation_tie2.csv [--variant=NAME] [--budget=10000] [--resume]`,
  then `bash slurm/submit_final_run.sh --crops=Rice --table-for=Rice:litirr`. Each variant keeps `calibration_db/lit_<variant>/` and variant-specific outputs; the default tables are overwritten by the latest run.
- `scripts/49_build_round2_slurm.R` packs by `--packing=cores` (default): array tasks = ceiling(runs / (0.9 x cores per node)), the regions of a task run concurrently with `--cores` = their number of runs
  (one core per iteration), in waves that never exceed the node's cores; `--packing=time` keeps the earlier behaviour.
- New environment switches: `SUPP_RICE_TOTAL_MM`, `FLOOD_DEPTH_MM`, `WATER_OPT=N`, `ADAPT_N=N<kg>` + `ADAPT_N_SPLIT=basal`. Full description: the repository README (section "Rice water-practice allocation and automatic calibration") and `HOWTORUN.txt` step 8e.

### Results to date (2026-10-24)
Median over the 163 rice provinces (d, r, MAE kg/ha, nRMSE %): rainfed starting point 0.358 / 0.075 / 1,191 / 78.8; calibration A, practice allocated per province (7,585 runs) 0.411 / 0.093 / 673 / 53.0;
calibration B, bunds + 250 mm in every province (7,577 runs) 0.409 / 0.117 / 692 / 48.4; hybrid, the better of A and B in each province (68 take B, 80 take A, 15 ties) 0.434 / 0.117 / 545 / 40.9 (optimistic: same observations for
calibration and pick). Compare and mix with `Rscript scripts/95_compare_calibrations.R . --a=alloc --b=allbundsupp [--write-hybrid]`, then `Rscript scripts/77_build_final_run.R . Rice --table=litirr` and `bash slurm/submit_final_run.sh --crops=Rice --table-for=Rice:litirr`.
**Rice final run with the hybrid table: DONE 2026-10-24 11:24** (`Rice_final_run_db.csv` = `Rice_final_run_db_hybrid.csv`). Domain validation vs detrended observations: n 23,108, d 0.580, r 0.317, MAE 823 kg/ha, nRMSE 62.3 %, PBIAS -6.4 % (previous rainfed final run: d 0.42, PBIAS -71 %); vs actual: d 0.559, r 0.304, PBIAS -4.1 %. Red flags: 219 zero values, 3,861 outlier grid-years (not yet inspected). By province: median PBIAS -1.4 %, d 0.434, MAE 545 kg/ha.
**Runs of 2026-10-25** (commands in the repository's `docs/RUNPLAN_2026-10-25_miroc_co2_adaptation.md`): rice MIROC rerun `bash slurm/submit_miroc_all.sh --skip-prep --crops=Rice --out=results_scen_clean_rice2`; CO2 `bash slurm/submit_co2_sensitivity.sh --verify`, then without `--verify`; adaptation `bash slurm/submit_adaptation.sh --measure=both --verify`, then `--measure=irr`, `--measure=fert`, `--measure=both`. New: rice adaptation irrigation = bunds + 250 mm (`ADAPT_RICE_SUPP_MM`) for rainfed/bund/supplement provinces; scenario scratch folders now include the results folder name, so these runs may run at the same time. Do not rebuild `inputs/adaptation/phenology_by_run.csv`. Fix 2026-10-25: `R/filex.R` rounds the two split nitrogen amounts to 0.1 kg (40/3 overflowed the FAMN column and the sorghum/pearl millet adaptation runs failed).
If the calibration loop stops (closed terminal) rerun it with `--resume`: the finished round is collected, not simulated again. Practice screening table and the full description: repository README, section "Rice water-practice allocation and automatic calibration".


## Data index, accuracy database and CO2 284 ppm (added 2026-10-26)
- `bash slurm/submit_data_index.sh` (`scripts/96_build_data_index.R`): nothing is copied; all per-run files stay in place. Writes `results_finalrun/validation/` for all crops, `accuracy_database/<Crop>/<round>_run_accuracy.csv` and `<round>_run_province_accuracy.csv` (accuracy of every calibration iteration with its coefficients), and `DATA_INDEX/DATA_INDEX.xlsx` (what each folder contains, cluster path, number of files and folders, size) plus `DATA_INDEX/all_file_paths.csv.gz`. Options `--parts=validation,accuracy,index`, `--crops=`.
- CO2 sensitivity: `bash slurm/submit_co2_sensitivity.sh --verify`, then without `--verify` (default 284 ppm, historical (factual) scenario only, no W5E5 = 250 tasks; results `results_scen_co2_284`; one csv.gz per scenario, realization and crop, plus rasters per realization). A value other than 380 is set through the FileX ENVIRONMENT MODIFICATIONS (environment `CO2_PPM`, R/filex.R).
- `bash slurm/stop_scenario_run.sh [--out=results_scen_co2380] [--yes]`: cancels the jobs of one scenario run and deletes its folders (dry run without `--yes`).
- `bash slurm/submit_check_all.sh` (`scripts/97_check_all_runs.R`, added 2026-10-26): one check of all scenario outcomes: tables found/expected per run, scenario and crop, flagged tables (MISSING, EMPTY, FEW_GRIDS, LOW_VALID, YEARS), rasters per realization, and the effect of each adaptation measure and of the CO2 run against the standard run. Report in `logs/check_all_<job>.out`, tables in `run_checks/`.
- Sowing-date analysis (added 2026-10-26): `bash slurm/submit_sowing_shift.sh --verify`, then `--dry-run`, then without options. Every province keeps its calibrated coefficients and management; the sowing date is moved by -20, -10, +10, +20 days from its calibrated date (`--shifts=`; environment `SOW_SHIFT` in `scripts/hpc_common.R`). Per shift W5E5 + MIROC6 hist-nat and historical (505 tasks, one csv.gz per scenario, realization and crop, rasters per realization) in `results_scen_sow_m20`, `_m10`, `_p10`, `_p20`. `bash slurm/submit_check_all.sh` reports the yield change of each shift against the standard run.
