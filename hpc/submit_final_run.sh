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
#
# Always run all crops together (the package is rebuilt from scratch each time).
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
load_modules "$R_MODULE"
CROPS="Maize,Rice,Cassava,PearlMillet,Sorghum"; TABLE="litfinal"; DRY=0; POSTONLY=0; KEEPDB=0; declare -A TBL=()
for a in "$@"; do
  case "$a" in --crops=*) CROPS="${a#--crops=}" ;; --table=*) TABLE="${a#--table=}" ;; --dry-run) DRY=1 ;; --post-only) POSTONLY=1 ;; --keep-db) KEEPDB=1 ;; --table-for=*) tf="${a#--table-for=}"; TBL["${tf%%:*}"]="${tf#*:}" ;; *) echo "unknown option $a"; exit 2 ;; esac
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

fill() { sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' "$1"; }
fill slurm/job_final_run.sbatch > slurm/.job_final_run.tmp; fill slurm/job_final_post.sbatch > slurm/.job_final_post.tmp
export FINAL_CROPS="$CROPS"
if [[ "$DRY" == 1 ]]; then
  echo "(dry run) would submit: sbatch --array=1-$N${JOB_AT_ONCE:+%$JOB_AT_ONCE} ${JOB_CPUS:+--cpus-per-task=$JOB_CPUS }${JOB_TIME:+--time=$JOB_TIME }job_final_run, then job_final_post after it (FINAL_CROPS=$CROPS)"; rm -f slurm/.job_final_run.tmp slurm/.job_final_post.tmp; exit 0
fi
echo "=== 2/3 submitting the simulations ($N crop task(s)) ==="
J1=$(sbatch --parsable --array=1-"$N"${JOB_AT_ONCE:+%$JOB_AT_ONCE} ${JOB_CPUS:+--cpus-per-task=$JOB_CPUS} ${JOB_TIME:+--time=$JOB_TIME} --export=ALL slurm/.job_final_run.tmp)
echo "simulation array: job $J1"
echo "=== 3/3 submitting rasters + validation + package (starts when the simulations have ended) ==="
J2=$(sbatch --parsable --dependency=afterany:"$J1" --export=ALL slurm/.job_final_post.tmp)
echo "post-processing:  job $J2"
rm -f slurm/.job_final_run.tmp slurm/.job_final_post.tmp
echo
echo "watch:    squeue -u \$USER"
echo "logs:     $PKG_ROOT/logs/finalrun_${J1}_<task>.out   and   logs/finalpost_${J2}.out"
echo "result:   $PKG_ROOT/final_package.tar.gz   (and the folder final_package/)"
