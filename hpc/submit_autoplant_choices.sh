#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-01
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_autoplant_choices.sh
# =============================================================================
# The two choices of the automatic-sowing window from the window-tuning runs (no new simulation), in one small job:
#   1 calibration: highest R2 against reported yield (bias limit), + its split-sample check on held-out years
#   2 adaptation:  highest mean simulated yield
#   bash slurm/submit_autoplant_choices.sh [--crop=Maize]
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
CROP=Maize; for a in "$@"; do case "$a" in --crop=*) CROP="${a#*=}" ;; *) echo "unknown option $a"; exit 2 ;; esac; done
[[ -d "results_autoplant/window/$CROP/summary_out" ]] || { echo "ERROR: window tuning outputs missing (results_autoplant/window/$CROP/summary_out)"; exit 1; }
mkdir -p logs
R="\$R_BIN scripts"
J=$(sbatch --parsable ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} --ntasks=1 --cpus-per-task=16 --mem=64G \
     --time=04:00:00 --job-name=apwin_choices --output="$PKG_ROOT/logs/apwin_choices_%j.out" \
     --wrap="source $PKG_ROOT/slurm/config.env && load_modules \$R_MODULE && cd $PKG_ROOT && \
             $R/autoplant_window_best.R . --crop=$CROP --criterion=R2 && \
             $R/autoplant_window_crossval.R . --crop=$CROP --criterion=R2 --cores=16 && \
             $R/autoplant_window_adapt.R . --crop=$CROP --cores=16 && \
             $R/autoplant_window_cell.R . --crop=$CROP --set=window --cores=16")
echo "job $J (logs/apwin_choices_${J}.out). Results in $PKG_ROOT/results_autoplant/window/$CROP/:"
echo "  calibration (highest R2): BEST_WINDOW_SUMMARY_R2.txt, BEST_AUTOSOW_${CROP}_R2.csv"
echo "  its split-sample check:   crossval_R2/CROSSVAL_SUMMARY.txt"
echo "  adaptation (highest yield): ADAPT_WINDOW_SUMMARY.txt, ADAPT_AUTOSOW_${CROP}.csv"
echo "  PER GRID CELL (both choices + split-sample check): cell/CELL_WINDOW_SUMMARY.txt, cell/CELL_AUTOSOW_${CROP}.csv"
