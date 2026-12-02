#!/bin/bash
# REPAIR ALL SHORT TABLES FOUND BY THE CHECK (2026-10-28). Reads run_checks/tables.csv (scripts/97_check_all_runs.R), takes every
# FEW_GRIDS table of the given crop (default Cassava: run Ca_F_004 stops part-way when DSSAT crashes on one very dry cell), and
# repairs it with slurm/repair_incomplete_runs.sh, using the SAME settings as the run that wrote it, derived from its folder name:
#   results_scen_adapt_irr -> ADAPT_IRR=1        results_scen_adapt_fert_L2 -> ADAPT_N=L2     results_scen_adapt_both_L2 -> both
#   results_scen_sow_m20   -> SOW_SHIFT=-20      results_scen_sow_p10       -> SOW_SHIFT=10
#   results_scen_co2_284   -> CO2_PPM=284        results_scen_co2380        -> CO2_OPT=D     results_scen_clean(_rice2) -> none
#   results_scen_autosow_* -> the same plus AUTO_CELL_FILE (calibrated per-cell sowing) and SPINUP_DAYS=50; results_scen_adapt_autosow -> adapt cells
# W5E5 tables are skipped (other weather record). Each results folder gets its own backup folder incomplete_tables_backup_<label>.
#
#   bash slurm/repair_few_grids.sh --dry-run          # lists what it would repair
#   bash slurm/repair_few_grids.sh                    # repairs directly (long: about 7 minutes per table; use tmux)
#   bash slurm/repair_few_grids.sh --submit           # same, as a SLURM job (log logs/repair_few_grids_<job>.out)
#   options: --crop=Cassava  --run=Ca_F_004  --tables=run_checks/tables.csv  --only=results_scen_sow_m10,...  --cores=6
set -euo pipefail
cd "$(dirname "$0")/.."
CROP=Cassava; RUN=Ca_F_004; TAB=run_checks/tables.csv; ONLY=""; CORES=6; DRY=0; SUBMIT=0
for a in "$@"; do
  case "$a" in --crop=*) CROP="${a#*=}" ;; --run=*) RUN="${a#*=}" ;; --tables=*) TAB="${a#*=}" ;; --only=*) ONLY="${a#*=}" ;; --cores=*) CORES="${a#*=}" ;;
    --dry-run) DRY=1 ;; --submit) SUBMIT=1 ;; *) echo "unknown option $a"; exit 2 ;; esac
done
if [[ "$SUBMIT" == 1 ]]; then
  source slurm/config.env; mkdir -p logs
  ARGS=$(printf '%s ' "$@" | sed 's/--submit//')
  J=$(sbatch --parsable ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} --nodes=1 --ntasks=1 --cpus-per-task=$((CORES + 2)) --mem=32G \
        --time=23:00:00 --job-name=dssat_repair --output="$PKG_ROOT/logs/repair_few_grids_%j.out" --error="$PKG_ROOT/logs/repair_few_grids_%j.err" \
        --wrap="cd $PKG_ROOT && bash slurm/repair_few_grids.sh $ARGS")
  echo "repair job $J submitted; log: logs/repair_few_grids_${J}.out"; exit 0
fi
[[ -f "$TAB" ]] || { echo "ERROR: $TAB not found - run the check first (bash slurm/submit_check_all.sh)"; exit 2; }
# run,scenario,realization,crop,...,flag  ->  "run scenario:realization" for the FEW_GRIDS rows of the crop (W5E5 skipped)
ROWS=(); while IFS= read -r l; do ROWS+=("$l"); done < <(awk -F, -v c="\"$CROP\"" 'NR>1 && $4==c && $NF=="\"FEW_GRIDS\"" && $2!="\"w5e5\"" {gsub(/"/,""); print $1" "$2":"$3}' "$TAB")
(( ${#ROWS[@]} )) || { echo "no FEW_GRIDS $CROP tables in $TAB - nothing to repair"; exit 0; }
RUNS=$(printf '%s\n' "${ROWS[@]}" | awk '{print $1}' | sort -u)
echo "=== $(( ${#ROWS[@]} )) short $CROP table(s) in $(echo "$RUNS" | wc -l) run folder(s) | run $RUN | $(date '+%F %T') ==="
for R in $RUNS; do
  [[ -n "$ONLY" && ",$ONLY," != *",$R,"* ]] && continue
  TASKS=$(printf '%s\n' "${ROWS[@]}" | awk -v r="$R" '$1==r {print $2}' | paste -sd, -)
  ENVS=""
  AUTO="AUTO_CELL_FILE=calibration_db/autoplant/{crop}_autosow_calib_cells.csv SPINUP_DAYS=50"   # automatic-sowing runs (2026-11-08)
  case "$R" in
    results_scen_autosow_std) ENVS="$AUTO" ;;
    results_scen_autosow_co2_*) ENVS="$AUTO CO2_OPT=W CO2_PPM=${R##*_co2_}" ;;
    results_scen_autosow_adapt_irr) ENVS="$AUTO ADAPT_IRR=1" ;;
    results_scen_autosow_adapt_fert_*) ENVS="$AUTO ADAPT_N=${R##*_fert_}" ;;
    results_scen_autosow_adapt_both_*) ENVS="$AUTO ADAPT_IRR=1 ADAPT_N=${R##*_both_}" ;;
    results_scen_adapt_autosow) ENVS="AUTO_CELL_FILE=calibration_db/autoplant/{crop}_autosow_adapt_cells.csv SPINUP_DAYS=50" ;;
    results_scen_adapt_irr) ENVS="ADAPT_IRR=1" ;;
    results_scen_adapt_fert_*) ENVS="ADAPT_N=${R##*_fert_}" ;;
    results_scen_adapt_both_*) ENVS="ADAPT_IRR=1 ADAPT_N=${R##*_both_}" ;;
    results_scen_sow_m*) ENVS="SOW_SHIFT=-${R##*_sow_m}" ;;
    results_scen_sow_p*) ENVS="SOW_SHIFT=${R##*_sow_p}" ;;
    results_scen_co2380) ENVS="CO2_OPT=D" ;;
    results_scen_co2_*) ENVS="CO2_OPT=W CO2_PPM=${R##*_co2_}" ;;
    results_scen_clean|results_scen_clean_rice2) ENVS="" ;;
    *) echo "--- $R: unknown run type - SKIPPED (repair it by hand with the right settings)"; continue ;;
  esac
  N=$(echo "$TASKS" | tr ',' '\n' | wc -l)
  echo; echo "--- $R: $N table(s) | settings: ${ENVS:-standard} | tasks: $TASKS"
  [[ "$DRY" == 1 ]] && continue
  env -u ADAPT_IRR -u ADAPT_N -u ADAPT_N_SPLIT -u SOW_SHIFT -u CO2_PPM -u CO2_OPT -u AUTO_CELL_FILE -u SPINUP_DAYS -u AUTO_PLANT -u AUTO_WINDOW_FILE $ENVS \
    bash slurm/repair_incomplete_runs.sh --results="$R" --crop="$CROP" --run="$RUN" --cores="$CORES" --tasks="$TASKS" --backup="incomplete_tables_backup_${R#results_scen_}" \
    || echo "    WARNING: repair of $R reported an error (see above)"
done
[[ "$DRY" == 1 ]] && { echo; echo "(dry run) nothing repaired"; exit 0; }
echo; echo "=== done $(date '+%F %T'). Then rebuild the rasters of the repaired runs and run the check again (bash slurm/submit_check_all.sh)."
