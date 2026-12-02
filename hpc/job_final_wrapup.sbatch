#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-13
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_final_wrapup.sbatch
# =============================================================================
#SBATCH --job-name=dssat_final
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --mem=64G
#SBATCH --time=20:00:00
#SBATCH --output=logs/final_wrapup_%j.out
#SBATCH --error=logs/final_wrapup_%j.err
#
# FINAL WRAP-UP (2026-11-13), four steps, each logged:
#   1  ONE database of all simulations: scripts/98b_build_combined_database.R -> database_reports/combined/ (kept if it exists)
#   2  rebuild the link tree WA_final_cluster/ (scripts/99_arrange_final.R). The tree holds only links; the data is never touched.
#   3  check: scripts/97b_check_final_package.R (all Summary.OUT, same structure in A and B, no broken links). Stops here on a failure
#      unless ZIP_ANYWAY=1.
#   4  zip of both sowing-type folders with README, DATA_PATHS and the combined database: WA_DSSAT_results_<date>.zip in the package
#      root, given to the sharing group (SHARE_GROUP). Left out (they stay on the cluster): 1_calibration_W5E5 of both folders and the
#      per-realization simulation tables of 3_scenarios_MIROC6 (the combined database holds the same yields). ZIP_FULL=1 puts everything in.
set -uo pipefail
source "${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "$R_MODULE" "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE"
export R_LIBS_USER="${R_LIBS_USER:-$HOME/R/library}"
cd "$PKG_ROOT"
step() { echo; echo "=== $* $(date '+%F %T') ==="; }

step "1 combined database"
$R_BIN scripts/98b_build_combined_database.R . ${ALLDB_ARGS:-} || { echo "STOP: the combined database failed"; exit 1; }

step "2 rebuild WA_final_cluster"
[[ -L WA_final_cluster ]] && { echo "STOP: WA_final_cluster is itself a link"; exit 1; }
if [[ -d WA_final_cluster ]]; then
  n_real=$(find WA_final_cluster -type f ! -name 'README.txt' ! -name 'DATA_PATHS.*' ! -name 'ALL_FILES.csv.gz' ! -name 'BEST_PARAMETERS_all_crops.csv' | wc -l)
  [[ "$n_real" -gt 0 ]] && { echo "STOP: WA_final_cluster holds $n_real real files besides the path tables; move it aside by hand"; exit 1; }
  rm -rf WA_final_cluster                       # links and path tables only (checked above)
fi
$R_BIN scripts/99_arrange_final.R . || { echo "STOP: 99_arrange_final.R failed"; exit 1; }

step "3 check"
$R_BIN scripts/97b_check_final_package.R . ; rc=$?
if [[ $rc -ne 0 && "${ZIP_ANYWAY:-0}" != "1" ]]; then echo "STOP: checks failed (see above); fix them or resubmit with ZIP_ANYWAY=1"; exit 1; fi

step "4 zip"
ZIP="$PKG_ROOT/WA_DSSAT_results_$(date +%Y-%m-%d).zip"
[[ -e "$ZIP" ]] && { echo "STOP: $ZIP exists; rename or delete it first"; exit 1; }
EXCL=()
if [[ "${ZIP_FULL:-0}" != "1" ]]; then
  EXCL=(-x "WA_final_cluster/*/1_calibration_W5E5/*" -x "WA_final_cluster/*/3_scenarios_MIROC6/*/*/tables/*")
fi
# zip follows the links (no -y), so the zip holds the real files; -1 = fast (rasters and csv.gz are compressed already)
zip -r -1 -q "$ZIP.part" WA_final_cluster "${EXCL[@]}" && mv "$ZIP.part" "$ZIP" || { echo "STOP: zip failed"; rm -f "$ZIP.part"; exit 1; }
set_group "$ZIP" 2>/dev/null; chmod 664 "$ZIP"
ls -lh "$ZIP"; unzip -l "$ZIP" | tail -1
echo "folders in the zip:"; unzip -Z1 "$ZIP" | awk -F/ 'NF>3{print $2"/"$3}' | sort -u
step "finished"
