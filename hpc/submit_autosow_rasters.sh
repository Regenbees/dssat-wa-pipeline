#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-13
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_autosow_rasters.sh
# =============================================================================
# Submit the rasters + accuracy of the automatic sowing (scripts/79_autosow_rasters.R). Options are passed on, e.g. --parts=w5e5.
# Result: results_autoplant/window_fao/{rasters,accuracy}/ and results_scen_autosow_std/rasters_final/ (+ results_scen_adapt_autosow/rasters_final/)
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
mkdir -p logs
export AUTORAST_ARGS="$*"
sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' slurm/job_autosow_rasters.sbatch > slurm/.job_autosow_rasters.tmp
J=$(sbatch --parsable --export=ALL slurm/.job_autosow_rasters.tmp); rm -f slurm/.job_autosow_rasters.tmp
echo "automatic-sowing raster job $J submitted; log: logs/autosow_rasters_${J}.out"
