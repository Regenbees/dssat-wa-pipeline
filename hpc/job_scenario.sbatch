#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-26 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_scenario.sbatch
# =============================================================================
#SBATCH --job-name=dssat_scen
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=100
#SBATCH --time=06:00:00
#SBATCH --array=1-2
#SBATCH --output=logs/scen_%A_%a.out
#SBATCH --error=logs/scen_%A_%a.err
#
# SCENARIO ENSEMBLE RUN (2026-10-11): ONE ARRAY TASK = ONE (scenario, realization, crop).
# Simulates every province with its finalized coefficients (calibration_db/<Crop>_final_run_db.csv) on that
# realization's weather, for all years of the weather record minus the 2-year end buffer, and writes ONE
# compressed grid-year yield table:  <SCEN_OUT>/<scenario>/<realization>/<Crop>/<Crop>_simulated_grid_year.csv.gz
# Settings arrive as environment variables from slurm/submit_scenarios.sh:
#   SCEN_MANIFEST (scenario,realization,crop per line)  SCEN_LINKS (renamed weather tree)  SCEN_SUFFIX (e.g. 6061)
#   SCEN_Y0 / SCEN_Y1 (first and last simulated year)  SCEN_OUT (results root)
# A task whose output file already exists is skipped, so a failed array can simply be resubmitted.

set -euo pipefail
source "${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "$R_MODULE" "$DSSAT_MODULE"
cd "$PKG_ROOT"

LINE=$(sed -n "${SLURM_ARRAY_TASK_ID}p" "$SCEN_MANIFEST")
[[ -n "$LINE" ]] || { echo "no manifest line $SLURM_ARRAY_TASK_ID in $SCEN_MANIFEST"; exit 1; }
IFS=',' read -r SCEN REAL CROP <<< "$LINE"
DB="calibration_db/${CROP}_final_run_db${FINAL_DB_TAG:+_$FINAL_DB_TAG}.csv"   # FINAL_DB_TAG=area: the run database of the study area (submit_final_run.sh --countries)
[[ -f "$DB" ]] || { echo "ERROR: missing $DB (build it with scripts/77_build_final_run.R)"; exit 1; }
WDIR="$SCEN_LINKS/$SCEN/$REAL"
[[ -d "$WDIR" ]] || { echo "ERROR: missing weather folder $WDIR"; exit 1; }
OUTF="$SCEN_OUT/$SCEN/$REAL/$CROP/${CROP}_simulated_grid_year.csv.gz"
if [[ -s "$PKG_ROOT/$OUTF" ]]; then echo "already done: $OUTF"; exit 0; fi

export WEATHER_DIR="$WDIR" WEATHER_SUFFIX="$SCEN_SUFFIX" SIM_Y0="$SCEN_Y0" SIM_Y1="$SCEN_Y1" SIM_ONLY=1
export RESULTS_DIR="$SCEN_OUT/$SCEN/$REAL"
# scratch name includes the results folder (2026-10-25): runs into different folders (standard, CO2, adaptation) may run at the same time
export SCRATCH_DIR="$WORK_BASE/dssat_scratch/scen/$(basename "$SCEN_OUT")_${SCEN}_${REAL}_${CROP}"
mkdir -p "$SCRATCH_DIR"
trap 'rm -rf "$SCRATCH_DIR"' EXIT                       # 2026-10-26: the temporary folder is removed also when the run fails (set -e)
trap 'rm -rf "$SCRATCH_DIR"; exit 143' TERM INT          # ... and when SLURM stops the job (time limit, scancel)
N=$(( $(wc -l < "$DB") - 1 ))
echo "=== $SCEN / $REAL / $CROP : $N province run(s), years $SCEN_Y0-$SCEN_Y1, weather $WDIR (suffix $SCEN_SUFFIX) $(date '+%F %T') on $(hostname) ==="
$R_BIN scripts/hpc_run_iterations.R "$CROP" --rows=1:$N --cores=${SLURM_CPUS_PER_TASK:-100} --db="$DB"
rc=$?
rm -rf "$SCRATCH_DIR"
echo "=== done rc=$rc $(date '+%F %T') ==="
exit $rc
