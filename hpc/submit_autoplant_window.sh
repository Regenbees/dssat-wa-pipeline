#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-01 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_autoplant_window.sh
# =============================================================================
# Window tuning for automatic sowing (calibrated coefficients kept). Default (set window_sym, 2026-11-01): every province's
# cells with check depth 5/10 cm x soil water 10/20/40 % x window calibrated date +/- 10 or +/- 20 days (no shift),
# forced on the last day; then the choice per grid cell (calibration: highest R2; adaptation: highest yield) with its
# split-sample check (autoplant_window_cell.R).
#   bash slurm/submit_autoplant_window.sh [--crop=Maize] [--set=window_sym] [--halves=10,20] [--shifts=0] [--dry-run]
# The first tuning (half-width 15, shifts -20..+20) is the set "window" and stays as it is.
# Needs the validation run (slurm/submit_autoplant_validation.sh) - its fixed-date results are the reference.
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
load_modules "$R_MODULE"
CROP=Maize; SET=window_sym; HV=10,20; SH=0; DRY=0
for a in "$@"; do case "$a" in --crop=*) CROP="${a#*=}" ;; --set=*) SET="${a#*=}" ;; --halves=*) HV="${a#*=}" ;; --shifts=*) SH="${a#*=}" ;; --dry-run) DRY=1 ;; *) echo "unknown option $a"; exit 2 ;; esac; done
grep -q "auto_window_half" scripts/hpc_common.R || { echo "ERROR: scripts/hpc_common.R is the old version - push the scripts first"; exit 1; }
[[ -d "results_autoplant/validation/fixed_date/$CROP/subnational" ]] || { echo "ERROR: the validation run (fixed date) is missing - run slurm/submit_autoplant_validation.sh first"; exit 1; }
[[ -d "results_autoplant/$SET/$CROP" ]] && { echo "ERROR: results_autoplant/$SET/$CROP exists - choose another --set or move it away"; exit 1; }
Rscript scripts/autoplant_window_build.R . --crop="$CROP" --set="$SET" --halves="$HV" --shifts="$SH"
if [[ "$DRY" == 1 ]]; then echo "(dry run) nothing submitted"; exit 0; fi
mkdir -p logs
sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' slurm/job_autoplant_window.sbatch > slurm/.job_apwin.tmp
J1=$(sbatch --parsable --export=ALL,AP_CROP="$CROP",AP_SET="$SET" slurm/.job_apwin.tmp); rm -f slurm/.job_apwin.tmp
J2=$(sbatch --parsable --dependency=afterany:"$J1" ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} --ntasks=1 \
      --cpus-per-task=16 --mem=64G --time=04:00:00 --job-name=apwin_cell --output="$PKG_ROOT/logs/apwin_cell_%j.out" \
      --wrap="source $PKG_ROOT/slurm/config.env && load_modules \$R_MODULE && cd $PKG_ROOT && \$R_BIN scripts/autoplant_window_cell.R . --crop=$CROP --set=$SET --cores=16")
echo "runs: job $J1 (logs/apwin_${J1}.out); per-cell choice + split-sample check: job $J2 (logs/apwin_cell_${J2}.out)"
echo "result: $PKG_ROOT/results_autoplant/$SET/$CROP/cell/CELL_WINDOW_SUMMARY.txt and CELL_AUTOSOW_${CROP}.csv"
