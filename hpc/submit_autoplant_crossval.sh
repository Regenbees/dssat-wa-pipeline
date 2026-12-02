#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-01
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_autoplant_crossval.sh
# =============================================================================
# Split-sample check of the window tuning (no new simulation): one small job that reads the archived outputs.
#   bash slurm/submit_autoplant_crossval.sh [--crop=Maize]
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
CROP=Maize; for a in "$@"; do case "$a" in --crop=*) CROP="${a#*=}" ;; *) echo "unknown option $a"; exit 2 ;; esac; done
[[ -d "results_autoplant/window/$CROP/summary_out" ]] || { echo "ERROR: window tuning outputs missing (results_autoplant/window/$CROP/summary_out)"; exit 1; }
mkdir -p logs
J=$(sbatch --parsable ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} --ntasks=1 --cpus-per-task=16 --mem=48G \
     --time=03:00:00 --job-name=apwin_cv --output="$PKG_ROOT/logs/apwin_cv_%j.out" \
     --wrap="source $PKG_ROOT/slurm/config.env && load_modules \$R_MODULE && cd $PKG_ROOT && \$R_BIN scripts/autoplant_window_crossval.R . --crop=$CROP --cores=16")
echo "split-sample check: job $J (logs/apwin_cv_${J}.out)"
echo "result: $PKG_ROOT/results_autoplant/window/$CROP/crossval/CROSSVAL_SUMMARY.txt"
