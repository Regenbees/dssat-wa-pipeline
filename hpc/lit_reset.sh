#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-07 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/lit_reset.sh
# =============================================================================
# CLEAN START of the literature-constrained rounds (2026-10-07). Moves the old
# attempt out of the way - NOTHING is deleted, everything is renamed with a date
# stamp so it can be inspected or restored later:
#   calibration_db/lit   -> calibration_db/lit_old_<stamp>
#   results_lit          -> results_lit_old_<stamp>
# and removes only the GENERATED job files of earlier literature rounds
# (slurm/job_*_litR*.sbatch, slurm/litR*_manifest, slurm/submit_litR*.sh), which are rebuilt every round.
# Never touches results/, results2/, calibration_db/*_calibration_db.csv, calibration_db/round2,
# or calibration_db/literature_screen (the literature range files).
#
#   bash slurm/lit_reset.sh
set -uo pipefail
cd "$(dirname "$0")/.."
ME="${USER:-$(whoami)}"
if squeue -u "$ME" -h -o "%j" 2>/dev/null | grep -q '_lit'; then
  echo "WARNING: literature jobs of the old attempt are still in the queue (check: squeue -u $ME)."
  echo "Wait for them, or cancel them first (scancel -u $ME --name=<jobname>), then run this again."
  exit 1
fi
STAMP=$(date +%Y%m%d_%H%M%S)
for d in calibration_db/lit results_lit; do
  if [[ -d "$d" ]]; then mv "$d" "${d}_old_${STAMP}" && echo "moved $d -> ${d}_old_${STAMP}"; else echo "(no $d - nothing to move)"; fi
done
rm -f slurm/job_*_litR*.sbatch slurm/submit_litR*.sh
rm -rf slurm/litR*_manifest
echo "reset done. Next: bash slurm/run_lit_rounds.sh --crops=Sorghum,Maize,PearlMillet,Rice --max-rounds=3"
