#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-20 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_final_run.sh
# =============================================================================
# FINAL PRODUCTION RUN (2026-10-08): build the one-run-per-province database from the
# finalized coefficient sets, simulate every province (one SLURM array task per crop), then -
# automatically, once the simulations have ended - make the rasters, the validation metrics and
# the package (folder + tar.gz) with the detailed report.
#
#   bash slurm/submit_final_run.sh [--crops=Maize,Rice,Cassava,PearlMillet,Sorghum] [--table=litfinal] [--dry-run]
#
#   --table=litfinal   which finalized table to use (calibration_db/<Crop>_<table>_best_per_region.csv)
#   --table-for=Crop:table   a different table for one crop, repeatable (e.g. --table-for=Rice:litirr: rice with its rainfed/irrigated choice from
#                      92_irrigation_recalibration.R choose; all other crops keep --table)
#   JOB_CPUS=N JOB_TIME=HH:MM:SS JOB_AT_ONCE=N (environment, set by the menu): cores, wall time and tasks at once of the
#                      simulation array instead of those in slurm/job_final_run.sbatch
#   --dry-run          build the database and print what would be submitted, submit nothing
#   --keep-db          do NOT rebuild calibration_db/<Crop>_final_run_db.csv: simulate the run databases that are there
#                      (e.g. copied from another package; the finalized tables are then not needed)
#   --post-only        do NOT simulate again: only redo rasters + validation + package from the existing final run
#                      (use it after a fix to the raster / validation / report scripts)
#   --countries=LIST   study area (country numbers or names, as slurm/generate_inputs.sh --list-countries; default all). The
#                      simulations use calibration_db/<Crop>_final_run_db_area.csv: every province set on its cells in the area,
#                      and the cells of provinces without a set filled from the nearest covered cell (all 2,359 cells for all
#                      countries). Written here from <Crop>_final_run_db.csv by scripts/96_generate_inputs.R --write-db.
#   --miroc=N          also simulate MIROC6 historical and hist-nat, realizations 1..N (0 = none, the default), with the same
#                      run database, weather cleaning and rasters as slurm/submit_miroc_all.sh; results in --miroc-out
#   --miroc-out=NAME   results folder of the MIROC6 runs (default results_finalrun_miroc)
#   --sowing=auto      calibrated automatic sowing per grid cell for maize, sorghum, pearl millet and rainfed rice
#                      (calibration_db/autoplant/<Crop>_autosow_calib_cells.csv, PLANT=F, start 50 days before the window);
#                      cassava and irrigated rice keep fixed dates. Applies to W5E5, MIROC6 and the input files.
#                      --sowing=fixed (default): fixed calibrated sowing dates everywhere
#   --inputs           also write the FileX and every other input file of the W5E5 run, one folder per province, in
#                      results_finalrun/inputs/ (slurm/generate_inputs.sh, a SLURM job; nothing is simulated by it)
#
# Always run all crops together (the package is rebuilt from scratch each time).
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
load_modules "$R_MODULE"
CROPS="Maize,Rice,Cassava,PearlMillet,Sorghum"; TABLE="litfinal"; DRY=0; POSTONLY=0; KEEPDB=0; declare -A TBL=()
COUNTRIES=""; MIROC=0; MOUT=results_finalrun_miroc; INPUTS=0; SOW=fixed
for a in "$@"; do
  case "$a" in --crops=*) CROPS="${a#--crops=}" ;; --table=*) TABLE="${a#--table=}" ;; --dry-run) DRY=1 ;; --post-only) POSTONLY=1 ;; --keep-db) KEEPDB=1 ;; --table-for=*) tf="${a#--table-for=}"; TBL["${tf%%:*}"]="${tf#*:}" ;;
    --countries=*) COUNTRIES="${a#*=}" ;; --miroc=*) MIROC="${a#*=}" ;; --miroc-out=*) MOUT="${a#*=}" ;; --inputs) INPUTS=1 ;; --sowing=*) SOW="${a#*=}" ;; *) echo "unknown option $a"; exit 2 ;; esac
done
IFS=',' read -ra CL <<< "$CROPS"; N=${#CL[@]}
mkdir -p logs
if [[ "$POSTONLY" == 1 ]]; then
  fill() { sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' "$1"; }
  fill slurm/job_final_post.sbatch > slurm/.job_final_post.tmp; export FINAL_CROPS="$CROPS"
  if [[ "$DRY" == 1 ]]; then echo "(dry run) would submit only the post-processing job (FINAL_CROPS=$CROPS)"; rm -f slurm/.job_final_post.tmp; exit 0; fi
  J2=$(sbatch --parsable --export=ALL slurm/.job_final_post.tmp); rm -f slurm/.job_final_post.tmp
  echo "post-processing only: job $J2   (logs/finalpost_${J2}.out)"; exit 0
fi

if [[ "$KEEPDB" == 1 ]]; then echo "=== 1/3 using the run databases already in calibration_db/ (--keep-db) ==="
else
echo "=== 1/3 building the final run database (table: $TABLE) ==="
for c in "${CL[@]}"; do
  Rscript scripts/77_build_final_run.R . "$c" --table="${TBL[$c]:-$TABLE}" || { echo "build failed for $c"; exit 1; }
done
fi
for c in "${CL[@]}"; do [[ -f "calibration_db/${c}_final_run_db.csv" ]] || { echo "ERROR: no run database for $c (is calibration_db/${c}_${TABLE}_best_per_region.csv there?)"; exit 1; }; done
[[ "$MIROC" =~ ^[0-9]+$ ]] && (( MIROC <= 50 )) || { echo "ERROR: --miroc is a number of realizations, 0 to 50"; exit 2; }
echo "=== study area: ${COUNTRIES:-all countries} ==="
for c in "${CL[@]}"; do        # the run database of the study area (every cell of it covered: nearest-cell fill)
  Rscript scripts/96_generate_inputs.R . "$c" . --db="calibration_db/${c}_final_run_db.csv" ${COUNTRIES:+--countries="$COUNTRIES"} \
    --write-db="calibration_db/${c}_final_run_db_area.csv" || { echo "ERROR: the study-area run database of $c failed"; exit 1; }
done
export FINAL_DB_TAG=area
case "$SOW" in
  auto)  export AUTO_CELL_FILE="calibration_db/autoplant/{crop}_autosow_calib_cells.csv" SPINUP_DAYS=50
         for c in "${CL[@]}"; do f="calibration_db/autoplant/${c}_autosow_calib_cells.csv"
           if [[ -f "$f" ]]; then echo "    $c: automatic sowing on $(( $(wc -l < "$f") - 1 )) cells ($f); the others fixed dates"
           else echo "    $c: fixed sowing dates (no $f)"; fi; done ;;
  fixed) unset AUTO_CELL_FILE SPINUP_DAYS ;;
  *) echo "ERROR: --sowing is auto or fixed"; exit 2 ;;
esac
echo "=== sowing: $SOW ==="

fill() { sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' "$1"; }
fill slurm/job_final_run.sbatch > slurm/.job_final_run.tmp; fill slurm/job_final_post.sbatch > slurm/.job_final_post.tmp
export FINAL_CROPS="$CROPS"
if [[ "$DRY" == 1 ]]; then
  echo "(dry run) would submit: sbatch --array=1-$N${JOB_AT_ONCE:+%$JOB_AT_ONCE} ${JOB_CPUS:+--cpus-per-task=$JOB_CPUS }${JOB_TIME:+--time=$JOB_TIME }job_final_run, then job_final_post after it (FINAL_CROPS=$CROPS)"; rm -f slurm/.job_final_run.tmp slurm/.job_final_post.tmp
  (( INPUTS )) && { echo "(dry run) input files:"; bash slurm/generate_inputs.sh --crops="$CROPS" --db=final --sowing="$SOW" ${COUNTRIES:+--countries="$COUNTRIES"} --out="$PKG_ROOT/results_finalrun/inputs" --dry-run | sed 's/^/    /'; }
  (( MIROC > 0 )) && { echo "(dry run) MIROC6 historical and hist-nat, r1..r$MIROC:"; bash slurm/submit_miroc_all.sh --first="$MIROC" --crops="$CROPS" --out="$MOUT" --dry-run | sed 's/^/    /'; }
  exit 0
fi
echo "=== 2/3 submitting the simulations ($N crop task(s)) ==="
J1=$(sbatch --parsable --array=1-"$N"${JOB_AT_ONCE:+%$JOB_AT_ONCE} ${JOB_CPUS:+--cpus-per-task=$JOB_CPUS} ${JOB_TIME:+--time=$JOB_TIME} --export=ALL slurm/.job_final_run.tmp)
echo "simulation array: job $J1"
echo "=== 3/3 submitting rasters + validation + package (starts when the simulations have ended) ==="
J2=$(sbatch --parsable --dependency=afterany:"$J1" --export=ALL slurm/.job_final_post.tmp)
echo "post-processing:  job $J2"
rm -f slurm/.job_final_run.tmp slurm/.job_final_post.tmp
if (( INPUTS )); then
  echo "=== input files of the W5E5 run (FileX ...): results_finalrun/inputs/ ==="
  bash slurm/generate_inputs.sh --crops="$CROPS" --db=final --sowing="$SOW" ${COUNTRIES:+--countries="$COUNTRIES"} --out="$PKG_ROOT/results_finalrun/inputs" --submit \
    || echo "WARNING: the input files were not submitted (message above); the simulations go on"
fi
if (( MIROC > 0 )); then
  echo "=== MIROC6 historical and hist-nat, realizations r1..r$MIROC: $MOUT/ ==="
  bash slurm/submit_miroc_all.sh --first="$MIROC" --crops="$CROPS" --out="$MOUT" || { echo "ERROR: the MIROC6 runs were not submitted (message above)"; exit 1; }
fi
echo
echo "watch:    squeue -u \$USER"
echo "logs:     $PKG_ROOT/logs/finalrun_${J1}_<task>.out   and   logs/finalpost_${J2}.out"
echo "result:   $PKG_ROOT/final_package.tar.gz   (and the folder final_package/)"
