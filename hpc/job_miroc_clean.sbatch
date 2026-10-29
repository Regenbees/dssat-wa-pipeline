#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-13 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_miroc_clean.sbatch
# =============================================================================
#SBATCH --job-name=miroc_clean
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --qos=short
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=16
#SBATCH --time=02:00:00
#SBATCH --array=1-2
#SBATCH --output=/p/tmp/ponraj/dssat_wa/logs/miroc_clean_%A_%a.out
#SBATCH --error=/p/tmp/ponraj/dssat_wa/logs/miroc_clean_%A_%a.err
#
# MIROC ensemble, cleaning step (2026-10-13): ONE ARRAY TASK = ONE (scenario, realization) folder of 2,359 weather files.
# Writes cleaned copies <CLEAN_OUT>/links/<scenario>/<realization>/<same names> (negative rain removed with the water kept
# where possible, bad radiation/temperature days interpolated; see scripts/miroc_weather_clean.sh) and a one-line report
# <CLEAN_OUT>/reports/<scenario>_<realization>.csv. A finished folder is skipped, so a failed array can be resubmitted.
# Settings (environment, from slurm/submit_miroc_all.sh): CLEAN_MANIFEST (scenario,realization per line), MIROC_OUT, CLEAN_OUT,
# CLEAN_MODE (conserve|zero), CLEAN_WINDOW (days).
set -euo pipefail
source "/p/tmp/ponraj/dssat_wa/slurm/config.env"
cd "$PKG_ROOT"
LINE=$(sed -n "${SLURM_ARRAY_TASK_ID}p" "$CLEAN_MANIFEST")
[[ -n "$LINE" ]] || { echo "no manifest line $SLURM_ARRAY_TASK_ID in $CLEAN_MANIFEST"; exit 1; }
IFS=',' read -r SCEN REAL <<< "$LINE"
echo "=== clean $SCEN / $REAL (mode ${CLEAN_MODE:-conserve}, window ${CLEAN_WINDOW:-5}) $(date '+%F %T') on $(hostname) ==="
bash scripts/miroc_weather_clean.sh --links="$MIROC_OUT/links" --out="$CLEAN_OUT" --scenarios="$SCEN" --realizations="$REAL" \
     --mode="${CLEAN_MODE:-conserve}" --window="${CLEAN_WINDOW:-5}" --jobs="${SLURM_CPUS_PER_TASK:-16}"
echo "=== done $(date '+%F %T') ==="
