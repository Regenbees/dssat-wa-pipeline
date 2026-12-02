#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_autoplant_sensitivity.sh
# =============================================================================
# Coefficient sensitivity under fixed and automatic sowing: builds the run database (coefficient sets x 2 modes), submits
# the runs (one node of 100 cores per task, one run per core) and, after them, the comparison.
#   bash slurm/submit_autoplant_sensitivity.sh [--crop=Maize] [--n-sets=200] [--runs-per-task=100] [--dry-run]
# Needs the validation database (slurm/submit_autoplant_validation.sh has been run).
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
load_modules "$R_MODULE"
CROP=Maize; NS=200; RPT=100; DRY=0
for a in "$@"; do case "$a" in --crop=*) CROP="${a#*=}" ;; --n-sets=*) NS="${a#*=}" ;; --runs-per-task=*) RPT="${a#*=}" ;; --dry-run) DRY=1 ;; *) echo "unknown option $a"; exit 2 ;; esac; done
grep -q "CELL_MGMT_FILE" scripts/hpc_common.R || { echo "ERROR: scripts/hpc_common.R is the old version - copy the new scripts first"; exit 1; }
[[ -f "calibration_db/autoplant/${CROP}_validation_cells.csv" ]] || { echo "ERROR: run slurm/submit_autoplant_validation.sh first (validation database missing)"; exit 1; }
[[ -d "results_autoplant/sensitivity/$CROP" ]] && { echo "ERROR: results_autoplant/sensitivity/$CROP exists - move it away to run again"; exit 1; }
Rscript scripts/autoplant_sensitivity_build.R . --crop="$CROP" --n-sets="$NS"
N=$(( $(wc -l < "calibration_db/autoplant/${CROP}_sens_db.csv") - 1 )); NT=$(( (N + RPT - 1) / RPT ))
echo "$N runs, $RPT per task -> $NT array task(s)"
if [[ "$DRY" == 1 ]]; then echo "(dry run) nothing submitted"; exit 0; fi
mkdir -p logs
sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' slurm/job_autoplant_sensitivity.sbatch > slurm/.job_apsens.tmp
J1=$(sbatch --parsable --array=1-"$NT" --export=ALL,AP_CROP="$CROP",RUNS_PER_TASK="$RPT" slurm/.job_apsens.tmp); rm -f slurm/.job_apsens.tmp
J2=$(sbatch --parsable --dependency=afterany:"$J1" ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} --ntasks=1 \
      --cpus-per-task=4 --mem=16G --time=01:00:00 --job-name=apsens_compare --output="$PKG_ROOT/logs/apsens_compare_%j.out" \
      --wrap="source $PKG_ROOT/slurm/config.env && load_modules \$R_MODULE && cd $PKG_ROOT && \$R_BIN scripts/autoplant_sensitivity_compare.R . --crop=$CROP")
echo "runs: job $J1 (logs/apsens_${J1}_<task>.out); comparison: job $J2 (logs/apsens_compare_${J2}.out)"
echo "result: $PKG_ROOT/results_autoplant/sensitivity/$CROP/COEF_SENSITIVITY.txt"
