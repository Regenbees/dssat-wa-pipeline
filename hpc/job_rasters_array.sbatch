#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-08 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_rasters_array.sbatch
# =============================================================================
#SBATCH --job-name=dssat_rasters
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --qos=short
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=2
#SBATCH --mem=32G
#SBATCH --time=06:00:00
#SBATCH --array=1-15
#SBATCH --output=/p/tmp/ponraj/dssat_wa/logs/rasters_%A_%a.out
#SBATCH --error=/p/tmp/ponraj/dssat_wa/logs/rasters_%A_%a.err
#
# ONE ARRAY TASK PER (MODE, CROP) so the raster work runs in parallel instead
# of one slow interactive loop (2026-10-06). Task index -> (mode, crop):
#   index 1..5   = first mode, crops in order, 6..10 = second mode, ...
# MODES (set by slurm/submit_rasters.sh through RASTER_MODES, default all three):
#   round1    round-1 winner per province -> results/rasters_region/<Crop>/
#             (hpc_rasterize_best.R --by=region; needs results/<Crop>_region_validation_top10.csv)
#   final     final winner per province (round 1 or round 2, from 56) ->
#             results_final/rasters_final/<Crop>/   (--by=final; needs
#             calibration_db/<Crop>_final_best_per_region.csv)
#   litfinal  rasters of the LITERATURE-CONSTRAINED final sets -> results_litfinal/rasters_final/<Crop>/
#             (FINAL_TABLE=litfinal hpc_rasterize_best.R --by=final; needs calibration_db/<Crop>_litfinal_best_per_region.csv)
#   litsim    simulated grid x year yields of those sets -> results_litfinal/sim_yields/<Crop>_final_sim_grid_year.csv
#   simyield  grid x year simulated yields of the final winners ->
#             results_final/sim_yields/<Crop>_final_sim_grid_year.csv
#             (62_extract_final_sim_yields.R; input of the regional regression)
# Reads the archived Summary.OUT only - NO DSSAT re-run.
# --array is overridden by submit_rasters.sh to match the modes/crops chosen.

set -euo pipefail
source "/p/tmp/ponraj/dssat_wa/slurm/config.env"
module load "$R_MODULE" "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE"
export R_LIBS_USER="${R_LIBS_USER:-$HOME/R/library}"
cd "$PKG_ROOT"

IFS=',' read -ra MODES <<< "${RASTER_MODES:-round1,final,simyield}"
IFS=',' read -ra CROPS <<< "${RASTER_CROPS:-Maize,Rice,Cassava,PearlMillet,Sorghum}"
NC=${#CROPS[@]}
i=$(( SLURM_ARRAY_TASK_ID - 1 ))
if (( i / NC >= ${#MODES[@]} )); then echo "task $SLURM_ARRAY_TASK_ID is beyond ${#MODES[@]} mode(s) x $NC crop(s) - nothing to do"; exit 0; fi
MODE=${MODES[$(( i / NC ))]}
CROP=${CROPS[$(( i % NC ))]}
echo "=== task $SLURM_ARRAY_TASK_ID: mode=$MODE crop=$CROP  $(date '+%F %T') on $(hostname) ==="

need() { [[ -f "$1" ]] || { echo "ERROR: missing $1 - $2"; exit 1; }; }
case "$MODE" in
  round1)
    need "results/${CROP}_region_validation_top10.csv" "run scripts/51_regional_validation_report.R . --level=region first"
    $R_BIN scripts/hpc_rasterize_best.R "$CROP" --by=region ;;
  final)
    need "calibration_db/${CROP}_final_best_per_region.csv" "run scripts/56_finalize_round2.R first"
    $R_BIN scripts/hpc_rasterize_best.R "$CROP" --by=final ;;
  simyield)
    need "calibration_db/${CROP}_final_best_per_region.csv" "run scripts/56_finalize_round2.R first"
    $R_BIN scripts/62_extract_final_sim_yields.R "$CROP" ;;
  litfinal)
    need "$(ls calibration_db/${CROP}_litfinal_best_per_region.csv calibration_db/lit/${CROP}_litfinal_best_per_region.csv 2>/dev/null | head -1)" "no ${CROP}_litfinal_best_per_region.csv in calibration_db/ or calibration_db/lit/ -" "run the literature rounds first (75_literature_refine.R); that table is written on the cluster"
    FINAL_TABLE=litfinal $R_BIN scripts/hpc_rasterize_best.R "$CROP" --by=final ;;
  litsim)
    need "$(ls calibration_db/${CROP}_litfinal_best_per_region.csv calibration_db/lit/${CROP}_litfinal_best_per_region.csv 2>/dev/null | head -1)" "no ${CROP}_litfinal_best_per_region.csv in calibration_db/ or calibration_db/lit/ -" "run the literature rounds first (75_literature_refine.R)"
    $R_BIN scripts/62_extract_final_sim_yields.R "$CROP" --table=litfinal ;;
  *) echo "ERROR: unknown mode '$MODE' (use round1, final, simyield, litfinal, litsim)"; exit 1 ;;
esac
echo "=== done: mode=$MODE crop=$CROP  $(date '+%F %T') ==="
