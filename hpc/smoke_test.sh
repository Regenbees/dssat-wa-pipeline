#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-02
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/smoke_test.sh
# =============================================================================
# DOES THIS CLUSTER REPRODUCE THE PROJECT? Simulates one province per crop (8 grid cells, W5E5 weather 1979-2017, final calibrated
# parameters of calibration_db/<Crop>_final_run_db.csv) with this cluster's DSSAT and R, and compares every grid-year with the
# yields of the project's final run on the PIK cluster (tests/reference/smoke_reference_w5e5.csv). PASS = 99 % or more of the
# grid-years within 1 kg/ha. About 10 to 40 minutes per crop on one core; the crops run side by side.
#
#   bash slurm/smoke_test.sh                 on the login node or in an interactive session (srun --pty bash)
#   bash slurm/smoke_test.sh --submit        as a batch job (5 cores); log logs/smoke_test_<job>.out
#   bash slurm/smoke_test.sh --crops=Maize   one crop only
# Result: results_smoke/SMOKE_RESULT.csv (one line per crop) and results_smoke/<Crop>/; logs/smoke_<Crop>.log
set -uo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
CROPS="Maize,Rice,Sorghum,PearlMillet,Cassava"; SUBMIT=0; ARGS=()
for a in "$@"; do case "$a" in --crops=*) CROPS="${a#*=}" ;; --submit) SUBMIT=1; continue ;; *) echo "unknown option $a"; exit 2 ;; esac; ARGS+=("$a"); done
if [[ "$SUBMIT" == 1 ]]; then
  mkdir -p logs
  J=$(sbatch --parsable ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} --nodes=1 --ntasks=1 --cpus-per-task=5 \
        --mem=16G --time=03:00:00 --job-name=dssat_smoke --output=logs/smoke_test_%j.out --error=logs/smoke_test_%j.err \
        --wrap="bash slurm/smoke_test.sh ${ARGS[*]:-}")
  echo "smoke test job $J submitted; follow it with: tail -f logs/smoke_test_${J}.out"; exit 0
fi
load_modules "$R_MODULE" "$DSSAT_MODULE"
REF=tests/reference/smoke_reference_w5e5.csv
[[ -f "$REF" ]] || { echo "ERROR: $REF missing (copy tests/ of the repository into the package)"; exit 2; }
if [[ -z "${CONTAINER:-}" ]]; then [[ -x "${DSSAT_EXE:-}" ]] || { echo "ERROR: DSSAT_EXE ($DSSAT_EXE) is not an executable: build it with bash slurm/build_dssat.sh"; exit 2; }; fi
rm -rf results_smoke; mkdir -p results_smoke logs
# every switch of the other runs off: the reference is the plain final run (fixed sowing date, calibrated management)
UNSET="-u ADAPT_IRR -u ADAPT_N -u ADAPT_N_SPLIT -u SOW_SHIFT -u CO2_PPM -u CO2_OPT -u AUTO_CELL_FILE -u SPINUP_DAYS -u AUTO_PLANT -u AUTO_WINDOW_FILE -u CELL_MGMT_FILE -u AUTO_WINDOW_CENTER -u AUTO_WINDOW_HALF -u WEATHER_SUFFIX -u WEATHER_DIR"
IFS=',' read -ra CL <<< "$CROPS"; pids=()
echo "=== smoke test $(date '+%F %T') | DSSAT $DSSAT_EXE${CONTAINER:+ in $CONTAINER} | scheduler $SCHEDULER | $($R_BIN --version 2>&1 | head -1)"
for cr in "${CL[@]}"; do
  db="calibration_db/${cr}_final_run_db.csv"; [[ -f "$db" ]] || { echo "  $cr: $db missing - skipped"; continue; }
  rid=$(awk -F, -v c="$cr" 'NR > 1 && $1 == c {print $2; exit}' "$REF")
  ln=$(grep -nE "^\"?${rid}\"?," "$db" | head -1 | cut -d: -f1); [[ -n "$ln" ]] || { echo "  $cr: run $rid not in $db - skipped"; continue; }
  echo "  $cr: province run $rid (row $((ln - 1)) of $db)"
  env $UNSET SIM_ONLY=1 SIM_Y0=1979 SIM_Y1=2017 RESULTS_DIR=results_smoke SCRATCH_DIR="$SCRATCH_DIR/smoke_$cr" \
    $R_BIN scripts/hpc_run_iterations.R "$cr" --rows="$((ln - 1)):$((ln - 1))" --cores=1 --db="$db" > "logs/smoke_$cr.log" 2>&1 &
  pids+=($!)
done
for p in "${pids[@]}"; do wait "$p"; done
$R_BIN scripts/smoke_compare.R . --results=results_smoke --crops="$CROPS"; rc=$?
echo "=== done $(date '+%F %T')"; exit $rc
