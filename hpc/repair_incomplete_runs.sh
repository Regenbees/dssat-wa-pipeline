#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-14 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/repair_incomplete_runs.sh
# =============================================================================
# REPAIR INCOMPLETE SCENARIO TABLES (2026-10-14), direct R, no sbatch. Six Cassava tables of the MIROC ensemble lost cells because
# DSSAT crashed on one hyperarid cell of run Ca_F_004 and a crash ends the whole 99-cell chunk batch and every chunk after it.
# For each given (scenario, realization) this re-simulates ONLY that run with ONE DSSAT PROCESS PER CELL (CHUNK_GRIDS=1,
# --chunk-cores), so a crash costs only the remaining seasons of the crashing cell, and replaces the run's rows in the table.
# The original tables are copied to the backup folder first (outside the results root, so no later script reads them).
#
#   bash slurm/repair_incomplete_runs.sh --tasks=hist-nat:r12i1p1f1,hist-nat:r34i1p1f1,... [--crop=Cassava] [--run=Ca_F_004]
#        [--results=results_scen_clean] [--links=/p/tmp/ponraj/miroc_weather_clean/links] [--cores=6]
#        [--backup=incomplete_tables_backup] [--dry-run]
set -eEuo pipefail
trap 'rc=$?; echo "ERROR: repair_incomplete_runs.sh stopped at line $LINENO (exit $rc): $BASH_COMMAND" >&2' ERR
cd "$(dirname "$0")/.."
source slurm/config.env
module load "$R_MODULE" "$DSSAT_MODULE"
CROP=Cassava; RUN=Ca_F_004; RES=results_scen_clean; LINKS=/p/tmp/ponraj/miroc_weather_clean/links; CORES=6; BK=incomplete_tables_backup; TASKS=""; DRY=0
SUFFIX=6061; Y0=1960; Y1=2018
for a in "$@"; do
  case "$a" in --crop=*) CROP="${a#*=}" ;; --run=*) RUN="${a#*=}" ;; --results=*) RES="${a#*=}" ;; --links=*) LINKS="${a#*=}" ;; --cores=*) CORES="${a#*=}" ;;
    --backup=*) BK="${a#*=}" ;; --tasks=*) TASKS="${a#*=}" ;; --dry-run) DRY=1 ;; *) echo "unknown option $a"; exit 2 ;; esac
done
[[ -n "$TASKS" ]] || { echo "usage: bash $0 --tasks=hist-nat:r12i1p1f1,historicalssp245:r1i1p1f1,... [--crop=Cassava] [--run=Ca_F_004]"; exit 2; }
DB="calibration_db/${CROP}_final_run_db.csv"; [[ -f "$DB" ]] || { echo "ERROR: missing $DB"; exit 2; }
ln=$(grep -nE "(^|,)\"?${RUN}\"?(,|$)" "$DB" | sed -n 1p | cut -d: -f1); [[ -n "$ln" ]] || { echo "ERROR: run $RUN not in $DB"; exit 2; }
ROW=$(( ln - 1 )); IFS=',' read -ra TL <<< "$TASKS"
SC="${SCRATCH_BASE:-/p/tmp/ponraj/dssat_scratch}/repair_$(date +%Y%m%d_%H%M%S)"; mkdir -p "$SC" logs "$BK"
echo "=== repair $CROP $RUN (database row $ROW) in ${#TL[@]} table(s) | one DSSAT process per cell on $CORES core(s) | $(date '+%F %T') ==="
for t in "${TL[@]}"; do
  s="${t%%:*}"; r="${t##*:}"
  tab="$RES/$s/$r/$CROP/${CROP}_simulated_grid_year.csv.gz"; wd="$LINKS/$s/$r"
  [[ -f "$tab" ]] || { echo "ERROR: no table $tab"; exit 2; }; [[ -d "$wd" ]] || { echo "ERROR: no weather folder $wd"; exit 2; }
  echo "--- $s / $r ($(date '+%T'))"
  [[ "$DRY" == 1 ]] && { echo "    (dry run) would re-simulate $RUN and merge into $tab"; continue; }
  out="results_repair/$s/$r"; rm -f "$out/$CROP/${CROP}_simulated_grid_year.csv.gz"
  ( export WEATHER_DIR="$wd" WEATHER_SUFFIX="$SUFFIX" SIM_Y0="$Y0" SIM_Y1="$Y1" SIM_ONLY=1 RESULTS_DIR="$out" SCRATCH_DIR="$SC/${s}_${r}" CHUNK_GRIDS=1
    mkdir -p "$SCRATCH_DIR"
    ${R_BIN:-Rscript} scripts/hpc_run_iterations.R "$CROP" --rows="$ROW:$ROW" --cores=1 --chunk-cores="$CORES" --db="$DB" ) > "logs/repair_${s}_${r}.log" 2>&1 || { echo "    FAILED, see logs/repair_${s}_${r}.log"; continue; }
  new="$out/$CROP/${CROP}_simulated_grid_year.csv.gz"
  [[ -f "$new" ]] || { echo "    no repaired table written, see logs/repair_${s}_${r}.log"; continue; }
  ${R_BIN:-Rscript} scripts/90_merge_repaired_run.R "$tab" "$new" "$RUN" "$BK" || echo "    NOT merged for $s/$r"
  rm -rf "${SC:?}/${s}_${r}"
done
echo "=== done $(date '+%F %T'). Originals are in $BK. Check: Rscript scripts/81_check_scenario_output.R . $RES"
