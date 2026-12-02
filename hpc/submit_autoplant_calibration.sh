#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-02
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_autoplant_calibration.sh
# =============================================================================
# CALIBRATION OF AUTOMATIC SOWING for maize, rice (non-irrigated provinces), sorghum and pearl millet (cassava keeps fixed
# planting dates: its model gives no output under automatic planting). The genetic coefficients stay as calibrated (the
# sensitivity test found them insensitive to the sowing mode). Per crop, steps already done are skipped:
#   1 fixed-date reference run of the calibrated best combinations, all cells (job_autoplant_validation.sbatch, task 1)
#   2 window tuning: every province's cells with check depth 5/10 cm x soil water 10/20/40 % x window calibrated date
#     +/- 10 or +/- 20 days, forced on the last day (job_autoplant_window.sbatch, set window_sym)
#   3 choice per grid cell - calibration: highest R2 against reported yield; adaptation: highest mean yield - with the
#     split-sample check against the fixed date and the per-province choice (autoplant_window_cell.R)
# SIMULATION START (2026-11-04): every season sown automatically starts 50 days before its sowing window opens
# (SPINUP_DAYS=50, apply_spinup in hpc_common.R), so the soil water on the sowing days comes from the weather of those
# 50 days and not from the starting values.
# WINDOW (2026-11-05): centred on the FAO sowing date (the sowing file the calibration started from, no sow_offset), half-width
# 10, 20 or 25 days: 2 depths x 3 soil water thresholds x 3 windows = 18 conditions on every cell. Run set window_fao.
# Earlier sets kept: window_sym (calibrated date +/-10/20, 1 January start), window_sym50 (the same with the 50-day start).
#   bash slurm/submit_autoplant_calibration.sh [--crops=Maize,Rice,Sorghum,PearlMillet] [--set=window_fao] [--halves=10,20,25]
#                                              [--center=fao|calibrated] [--dry-run]
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
load_modules "$R_MODULE"
CROPS="Maize,Rice,Sorghum,PearlMillet"; SET=window_fao; HV=10,20,25; CTR=fao; DRY=0
for a in "$@"; do case "$a" in --crops=*) CROPS="${a#*=}" ;; --set=*) SET="${a#*=}" ;; --halves=*) HV="${a#*=}" ;; --center=*) CTR="${a#*=}" ;; --dry-run) DRY=1 ;; *) echo "unknown option $a"; exit 2 ;; esac; done
export SPINUP_DAYS="${SPINUP_DAYS:-50}"
grep -q "apply_spinup" scripts/hpc_common.R && grep -q "auto_window_center" scripts/hpc_common.R && grep -q "sdate" R/filex.R || { echo "ERROR: scripts/hpc_common.R or R/filex.R is the old version - push the scripts first"; exit 1; }
echo "window tuning set $SET: window around the $CTR sowing date +/- $HV days; each season starts $SPINUP_DAYS days before its window" 
grep -q "auto_window_half" scripts/hpc_common.R || { echo "ERROR: scripts/hpc_common.R is the old version - push the scripts first"; exit 1; }
grep -q "non-irrigated" scripts/autoplant_window_build.R || { echo "ERROR: scripts/autoplant_window_build.R is the old version - push the scripts first"; exit 1; }
mkdir -p logs
fill() { sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' "$1"; }
IFS=',' read -ra CL <<< "$CROPS"
for c in "${CL[@]}"; do
  [[ "$c" == Cassava ]] && { echo "Cassava: fixed planting dates (automatic planting gives no output) - skipped"; continue; }
  echo "=== $c"
  DEP=""
  # 1 fixed-date reference
  if [[ -d "results_autoplant/validation/fixed_date/$c/summary_out" ]]; then echo "  1 fixed-date reference: done"
  else
    [[ -f "calibration_db/autoplant/${c}_validation_db.csv" ]] || Rscript scripts/autoplant_validation_build.R . --crop="$c"
    if [[ "$DRY" == 1 ]]; then echo "  1 fixed-date reference: would submit"
    else fill slurm/job_autoplant_validation.sbatch > slurm/.job_apval.tmp
      JV=$(sbatch --parsable --array=1 --job-name="apcal_ref_$c" --export=ALL,AP_CROP="$c" slurm/.job_apval.tmp); rm -f slurm/.job_apval.tmp
      DEP="$JV"; echo "  1 fixed-date reference: job $JV"; fi
  fi
  # 2 window tuning
  if [[ -d "results_autoplant/$SET/$c/summary_out" ]]; then
    RUN=$(squeue -u "$USER" -h -o "%i %j" 2>/dev/null | awk -v c="$c" '$2=="dssat_apwin" || $2=="apcal_win_"c {print $1}' | paste -sd: -)
    if [[ -n "$RUN" ]]; then DEP="${DEP:+$DEP:}$RUN"; echo "  2 window tuning: still running (job $RUN) - step 3 waits for it"; else echo "  2 window tuning: done"; fi
  else
    Rscript scripts/autoplant_window_build.R . --crop="$c" --set="$SET" --halves="$HV" --shifts=0 --center="$CTR"
    if [[ "$DRY" == 1 ]]; then echo "  2 window tuning: would submit"
    else fill slurm/job_autoplant_window.sbatch > slurm/.job_apwin.tmp
      JW=$(sbatch --parsable --job-name="apcal_win_$c" --export=ALL,AP_CROP="$c",AP_SET="$SET" slurm/.job_apwin.tmp); rm -f slurm/.job_apwin.tmp
      DEP="${DEP:+$DEP:}$JW"; echo "  2 window tuning: job $JW"; fi
  fi
  # 3 choice per cell + split-sample check
  QC=$(squeue -u "$USER" -h -o "%i %j" 2>/dev/null | awk -v c="$c" '$2=="apcal_cell_"c || ($2=="apwin_cell" && c=="Maize") {print $1}' | paste -sd: -)
  if [[ -f "results_autoplant/$SET/$c/cell/CELL_WINDOW_SUMMARY.txt" ]]; then echo "  3 choice per cell: done"
  elif [[ -n "$QC" ]]; then echo "  3 choice per cell: already queued (job $QC)"
  elif [[ "$DRY" == 1 ]]; then echo "  3 choice per cell: would submit${DEP:+ after the jobs above}"
  else
    JC=$(sbatch --parsable ${DEP:+--dependency=afterany:$DEP} ${HPC_ACCOUNT:+--account="$HPC_ACCOUNT"} ${HPC_PARTITION:+--partition="$HPC_PARTITION"} --ntasks=1 \
          --cpus-per-task=16 --mem=64G --time=04:00:00 --job-name="apcal_cell_$c" --output="$PKG_ROOT/logs/apcal_cell_${c}_%j.out" \
          --wrap="source $PKG_ROOT/slurm/config.env && load_modules \$R_MODULE && cd $PKG_ROOT && \$R_BIN scripts/autoplant_window_cell.R . --crop=$c --set=$SET --cores=16")
    echo "  3 choice per cell: job $JC -> results_autoplant/$SET/$c/cell/CELL_WINDOW_SUMMARY.txt"
  fi
done
[[ "$DRY" == 1 ]] && echo "(dry run) nothing submitted"
echo "watch: squeue -u \$USER"
