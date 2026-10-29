#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-09-30 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/run_sowing_test_parallel.sh
# =============================================================================
# PARALLEL variant of run_sowing_test.sh (2026-09-28 request: "run one
# simulation per crop in 5 cores") - runs all 5 crops' single test iteration
# CONCURRENTLY, one background process per crop, instead of
# run_sowing_test.sh's sequential loop. Total cores needed: 4 (one each for
# Maize/Rice/PearlMillet/Sorghum) + CASSAVA_CHUNK_CORES below (2026-09-30:
# Cassava additionally parallelises ITS OWN chunks internally - see that
# variable's own comment) - update job_sowing_test.sbatch's
# --cpus-per-task if CASSAVA_CHUNK_CORES changes.
#
# Each crop's DSSAT_VERBOSE output is redirected to its OWN log file
# (logs/sowing_test_<Crop>.log) rather than printed live - 5 concurrent
# processes all streaming DSSAT's raw console output to the same terminal at
# once would interleave into something unreadable. Watch one live with:
#   tail -f logs/sowing_test_Maize.log
#
# HPC_KEEP_SCRATCH=1 (2026-09-28 addition to hpc_common.R, prompted by the
# previous sequential test run's scratch directory being deleted before its
# WARNING.OUT/ERROR.OUT could be inspected) keeps EVERY run's scratch
# directory regardless of success/failure - fine for 5 manual test runs,
# NEVER set this for a real production array (tens of thousands of kept
# directories would fill /p/tmp).
#
# Run scripts/test_sowing_calendar.R FIRST (no DSSAT needed, seconds not
# minutes) - if that doesn't look sane, this will only waste cluster time
# confirming the same problem the hard way.
#
#   cd /p/tmp/ponraj/dssat_wa   (or wherever slurm/config.env's PKG_ROOT points)
#   bash scripts/run_sowing_test_parallel.sh
set -euo pipefail

source slurm/config.env
module load "$R_MODULE"
module load "$DSSAT_MODULE"
cd "$PKG_ROOT"
export DSSAT_VERBOSE=1
export HPC_KEEP_SCRATCH=1
# 2026-09-30 (supersedes the 2026-09-29 SENS_GRID_IDS 9-grid workaround): the
# 9-grid restriction is GONE - Maize/Rice/PearlMillet/Sorghum already proved
# they finish the FULL 2,359-grid domain in 20-33 min each on just one core
# (no restriction needed for them at all), and Cassava alone gets
# --chunk-cores=N below (run_iteration_batch_parallel(), hpc_common.R) -
# splitting its 24 chunks across N cores as SEPARATE CONCURRENT DSSAT
# processes instead of one combined single-core batch. Cassava's bottleneck
# is per-treatment DSSAT COMPUTE time (its ~360-day cycle vs a cereal's
# ~120), not per-launch startup cost, so this should give a near-linear
# wall-clock speedup with core count - unverified until this actually runs,
# which is exactly what this test is now for.
CASSAVA_CHUNK_CORES=24   # matches Cassava's own chunk count (24) - one core per chunk, full parallelism

mkdir -p logs
rm -f logs/sowing_test_*.status
CROPS=(Maize Rice Cassava PearlMillet Sorghum)

echo "launching all 5 crops concurrently, full 2,359-grid domain each (Cassava using $CASSAVA_CHUNK_CORES cores internally, others 1 each)..."
pids=()
for crop in "${CROPS[@]}"; do
  run_id=$(awk -F',' 'NR==2{print $1}' "calibration_db/${crop}_calibration_db.csv" | tr -d '"')
  echo "  $crop: run_id=$run_id -> logs/sowing_test_${crop}.log"
  extra_args=""
  [ "$crop" = "Cassava" ] && extra_args="--chunk-cores=$CASSAVA_CHUNK_CORES"
  # 2026-09-29 fix: each crop reports its OWN completion the moment IT
  # finishes (exit status written to its own .status file), instead of the
  # outer script waiting on pids in LAUNCH order - the previous version's
  # "for i in ...; do wait ${pids[$i]}; echo finished; done" blocked on
  # Cassava (index 2, by far the slowest) before it could even report that
  # PearlMillet/Sorghum (indices 3-4) had ALREADY finished minutes earlier,
  # making a real completion look like it never happened. Wrapping the exit
  # check INSIDE the same backgrounded subshell as the Rscript call fixes
  # this: each one is now independent, so completions print in the order
  # they actually occur, not the order they were launched.
  ( if Rscript scripts/hpc_run_iterations.R "$crop" --rows=1:1 --cores=1 $extra_args > "logs/sowing_test_${crop}.log" 2>&1; then
      echo "0" > "logs/sowing_test_${crop}.status"
      echo "  $crop: finished"
    else
      echo "1" > "logs/sowing_test_${crop}.status"
      echo "  $crop: FAILED - see logs/sowing_test_${crop}.log"
    fi ) &
  pids+=("$!")
done

echo
echo "waiting for all 5 to finish (each will print above the moment it does, in whatever order they actually complete)..."
wait "${pids[@]}"

fail=0
for crop in "${CROPS[@]}"; do
  st=$(cat "logs/sowing_test_${crop}.status" 2>/dev/null || echo 1)
  [ "$st" != "0" ] && fail=1
done

echo
echo "=== per-crop sowing-calendar verification ==="
for crop in "${CROPS[@]}"; do
  run_id=$(awk -F',' 'NR==2{print $1}' "calibration_db/${crop}_calibration_db.csv" | tr -d '"')
  echo "--- $crop ($run_id) ---"
  Rscript scripts/verify_sowing_in_summary.R "$PKG_ROOT" "$crop" "$run_id" || true
done

echo
if [ "$fail" -eq 1 ]; then
  echo "one or more crops FAILED - check logs/sowing_test_<Crop>.log for DSSAT's own console output"
  echo "(WARNING.OUT/ERROR.OUT are also inside the kept scratch directory - its path is printed in the log)."
  exit 1
else
  echo "all 5 crops scored - see per-crop verification above. A 'no mismatches' line for every crop means the FAO calendar is confirmed live end to end."
fi
