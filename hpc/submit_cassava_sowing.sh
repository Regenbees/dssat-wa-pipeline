#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-01
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_cassava_sowing.sh
# =============================================================================
# Cassava planting-date test: fixed planting -60..+60 days around the calibrated date and automatic planting, calibrated
# best combinations on all cells; then the summary.
#   bash slurm/submit_cassava_sowing.sh [--dry-run]
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
load_modules "$R_MODULE"
DRY=0; for a in "$@"; do case "$a" in --dry-run) DRY=1 ;; *) echo "unknown option $a"; exit 2 ;; esac; done
grep -q "auto_window_half" scripts/hpc_common.R || { echo "ERROR: scripts/hpc_common.R is the old version - push the scripts first"; exit 1; }
[[ -d results_autoplant/cassava_sowing/Cassava ]] && { echo "ERROR: results_autoplant/cassava_sowing/Cassava exists - move it away to run again"; exit 1; }
[[ -f calibration_db/autoplant/Cassava_validation_db.csv ]] || Rscript scripts/autoplant_validation_build.R . --crop=Cassava
Rscript scripts/autoplant_cassava_sowing_build.R .
N=$(( $(wc -l < calibration_db/autoplant/Cassava_cassow_db.csv) - 1 ))
[[ "$DRY" == 1 ]] && { echo "(dry run) would submit $N cassava runs on one node, then the summary"; exit 0; }
mkdir -p logs
J1=$(sbatch --parsable ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} --nodes=1 --ntasks=1 --cpus-per-task=100 \
      --time=12:00:00 --job-name=cassow --output="$PKG_ROOT/logs/cassow_%j.out" \
      --wrap="source $PKG_ROOT/slurm/config.env && load_modules \$R_MODULE \$DSSAT_MODULE && cd $PKG_ROOT && \
              unset AUTO_PLANT AUTO_WINDOW_FILE CELL_MGMT_FILE SENS_GRID_IDS && export AUTO_WINDOW_CENTER=calibrated RESULTS_DIR=results_autoplant/cassava_sowing SCRATCH_DIR=$PKG_ROOT/scratch/autoplant/cassava_sowing && \
              \$R_BIN scripts/hpc_run_iterations.R Cassava --rows=1:$N --cores=100 --db=calibration_db/autoplant/Cassava_cassow_db.csv && rm -rf $PKG_ROOT/scratch/autoplant/cassava_sowing")
J2=$(sbatch --parsable --dependency=afterany:"$J1" ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} --ntasks=1 \
      --cpus-per-task=8 --mem=32G --time=02:00:00 --job-name=cassow_sum --output="$PKG_ROOT/logs/cassow_summary_%j.out" \
      --wrap="source $PKG_ROOT/slurm/config.env && load_modules \$R_MODULE && cd $PKG_ROOT && \$R_BIN scripts/autoplant_cassava_sowing_summary.R .")
echo "cassava runs: job $J1 (logs/cassow_${J1}.out); summary: job $J2 (logs/cassow_summary_${J2}.out)"
echo "result: $PKG_ROOT/results_autoplant/cassava_sowing/Cassava/CASSAVA_SOWING_SUMMARY.txt"
