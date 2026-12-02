#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-08 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_rasters.sh
# =============================================================================
# Submit the raster / simulated-yield jobs as a SLURM array (one task per mode x
# crop), after making sure the R packages the raster step needs are installed.
# Run on the cluster login node (it has internet; compute nodes may not):
#
#   bash slurm/submit_rasters.sh [--modes=round1,final,simyield] [--crops=Maize,Rice,...]
#                                [--skip-install] [--dry-run]
#
# Packages: terra (rasters) and writexl (.xlsx export) are installed into
# ~/R/library if missing. terra compiles from source and can take 10-20 minutes
# the first time - that is the only slow part and it happens once.
set -euo pipefail
cd "$(dirname "$0")"
source ./config.env

MODES="round1,final,simyield"; CROPS="Maize,Rice,Cassava,PearlMillet,Sorghum"; INSTALL=1; DRY=0
for a in "$@"; do
  case "$a" in
    --modes=*) MODES="${a#--modes=}" ;;
    --crops=*) CROPS="${a#--crops=}" ;;
    --skip-install) INSTALL=0 ;;
    --dry-run) DRY=1 ;;
    *) echo "unknown option: $a"; exit 2 ;;
  esac
done
IFS=',' read -ra M <<< "$MODES"; IFS=',' read -ra C <<< "$CROPS"
N=$(( ${#M[@]} * ${#C[@]} ))

load_modules "$R_MODULE" "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE"
mkdir -p "$HOME/R/library" "$PKG_ROOT/logs"
export R_LIBS_USER="$HOME/R/library"

if [[ "$INSTALL" == 1 ]]; then
  for p in terra writexl; do
    if Rscript -e "quit(status = !requireNamespace('$p', quietly = TRUE))"; then
      echo "R package $p: present"
    else
      echo "R package $p: installing into $R_LIBS_USER (terra may take 10-20 min) ..."
      Rscript -e "install.packages('$p', repos = 'https://cloud.r-project.org', lib = '$R_LIBS_USER', Ncpus = 4)"
      Rscript -e "quit(status = !requireNamespace('$p', quietly = TRUE))" || { echo "ERROR: $p did not install - see messages above"; exit 1; }
    fi
  done
fi

# early warning for missing prerequisites (the tasks check again themselves)
for cr in "${C[@]}"; do
  for m in "${M[@]}"; do
    case "$m" in
      round1) f="$PKG_ROOT/results/${cr}_region_validation_top10.csv" ;;
      final|simyield) f="$PKG_ROOT/calibration_db/${cr}_final_best_per_region.csv" ;;
      litfinal|litsim) f="$PKG_ROOT/calibration_db/${cr}_litfinal_best_per_region.csv"; [[ -f "$f" ]] || f="$PKG_ROOT/calibration_db/lit/${cr}_litfinal_best_per_region.csv" ;;
      *) echo "unknown mode $m"; exit 2 ;;
    esac
    [[ -f "$f" ]] || echo "WARNING: $m/$cr will fail - missing $f"
  done
done

sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' job_rasters_array.sbatch > .job_rasters_array.tmp
echo "submitting $N array task(s): modes=$MODES crops=$CROPS"
if [[ "$DRY" == 1 ]]; then echo "(dry run) RASTER_MODES=$MODES RASTER_CROPS=$CROPS sbatch --array=1-$N --export=ALL .job_rasters_array.tmp"; rm -f .job_rasters_array.tmp; exit 0; fi
# the lists contain commas, which sbatch --export would split on - pass them through the environment instead
export RASTER_MODES="$MODES" RASTER_CROPS="$CROPS"
JID=$(sbatch --parsable --array=1-"$N" --export=ALL .job_rasters_array.tmp)
rm -f .job_rasters_array.tmp
echo "submitted job $JID"
echo
echo "watch:   squeue -u \$USER        logs: $PKG_ROOT/logs/rasters_${JID}_<task>.out"
echo "results: results/rasters_region/<Crop>/  results_final/rasters_final/<Crop>/  results_final/sim_yields/"
