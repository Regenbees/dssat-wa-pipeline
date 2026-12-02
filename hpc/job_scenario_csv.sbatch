#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-16
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_scenario_csv.sbatch
# =============================================================================
#SBATCH --job-name=dssat_scencsv
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --mem=32G
#SBATCH --time=10:00:00
#SBATCH --output=logs/scenario_csv_%j.out
#SBATCH --error=logs/scenario_csv_%j.err
#
# ONE CSV PER CLIMATE SCENARIO (2026-11-16): scripts/98c_export_scenario_csv.R (log logs/scenario_csv_<job>.out)
# Reads database_reports/<run>/; writes database_reports/scenario_csv/ only.
set -uo pipefail
source "${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "$R_MODULE" "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE"
export R_LIBS_USER="${R_LIBS_USER:-$HOME/R/library}"
cd "$PKG_ROOT"
echo "=== scenario CSVs $(date '+%F %T') on $(hostname) ==="
$R_BIN scripts/98c_export_scenario_csv.R . ${SCENCSV_ARGS:-}
echo "=== finished $(date '+%F %T') ==="
