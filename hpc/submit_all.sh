#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_all.sh
# =============================================================================
# Submit all five crop arrays (the '5 computers') - each already has its own
# dedicated node count baked in. Then the raster job, which only starts once
# every crop array has finished successfully. Edit slurm/config.env first.
set -euo pipefail
cd "$(dirname "$0")"
source ./config.env

fill() {  # substitute the account/partition/time placeholders
  sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' \
      -e "s/__TIME__/$HPC_TIME/" "$1"
}

DEP=""
for f in job_[A-Z]*.sbatch; do          # the five crop arrays
  fill "$f" > ".$f.tmp"
  ID=$(sbatch --parsable ".$f.tmp"); rm -f ".$f.tmp"
  echo "submitted $f as job $ID"
  DEP="$DEP:$ID"
done

# rasters run only after every crop array has finished successfully
fill job_rasters.sbatch > .job_rasters.tmp
RID=$(sbatch --parsable --dependency=afterok$DEP .job_rasters.tmp)
rm -f .job_rasters.tmp
echo "submitted job_rasters.sbatch as job $RID (waits for$DEP)"
echo
echo 'watch with:  squeue -u $USER'
