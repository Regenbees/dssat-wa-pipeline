#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-09-30 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/run_sowing_test.sh
# =============================================================================
# END-TO-END TEST for the updated FAO sowing calendar (2026-09-28 request):
# runs ONE real iteration per crop (row 1 of that crop's round-1
# calibration_db, full domain, cheap - just a smoke test, not a calibration
# run) and then checks the run's OWN archived Summary.OUT to confirm DSSAT
# actually used the new calendar's planting dates.
#
# Run scripts/test_sowing_calendar.R FIRST (no DSSAT needed, seconds not
# minutes) - if that doesn't look sane, this script will only waste cluster
# time confirming the same problem the hard way.
#
#   cd /p/tmp/ponraj/dssat_wa   (or wherever slurm/config.env's PKG_ROOT points)
#   bash scripts/run_sowing_test.sh
set -euo pipefail

source slurm/config.env
module load "$R_MODULE"
module load "$DSSAT_MODULE"
cd "$PKG_ROOT"
# 2026-09-28 request ("it is not printing anything"): this is a single-core
# smoke test (--cores=1 below), so it's safe (and useful) to let DSSAT's own
# console output stream live instead of being discarded - see DSSAT_VERBOSE
# in hpc_common.R. NEVER set this for a real multi-core/multi-node production
# array job - 100+ workers all streaming DSSAT's raw output at once would
# flood the SLURM log.
export DSSAT_VERBOSE=1
# 2026-09-30 (supersedes the 2026-09-29 SENS_GRID_IDS 9-grid workaround): a
# full 2,359-grid domain single-core Cassava run was estimated ~3h and
# actually exceeded a 4h SLURM time limit once real per-treatment overhead
# was added. Maize/Rice/PearlMillet/Sorghum already proved they finish the
# FULL domain in 20-33 min each on one core - no restriction needed there at
# all. Cassava alone gets --chunk-cores=24 (run_iteration_batch_parallel(),
# hpc_common.R): its 24 chunks run as SEPARATE CONCURRENT DSSAT processes
# instead of one combined single-core batch, which should give a
# near-linear speedup since Cassava's bottleneck is per-treatment COMPUTE
# time (its long cycle), not per-launch startup cost.
CASSAVA_CHUNK_CORES=24

for crop in Maize Rice Cassava PearlMillet Sorghum; do
  echo "=== $crop ==="
  run_id=$(awk -F',' 'NR==2{print $1}' "calibration_db/${crop}_calibration_db.csv" | tr -d '"')
  echo "  running row 1 (run_id=$run_id)..."
  extra_args=""
  [ "$crop" = "Cassava" ] && extra_args="--chunk-cores=$CASSAVA_CHUNK_CORES"
  Rscript scripts/hpc_run_iterations.R "$crop" --rows=1:1 --cores=1 $extra_args
  echo "  checking Summary.OUT against the new sowing calendar..."
  Rscript scripts/verify_sowing_in_summary.R "$PKG_ROOT" "$crop" "$run_id"
  echo
done

echo "done - a 'no mismatches' line for every crop above means the FAO calendar is confirmed live end to end."
