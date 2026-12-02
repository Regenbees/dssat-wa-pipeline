#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-13
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_combined_db.sbatch
# =============================================================================
#SBATCH --job-name=dssat_alldb
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --mem=64G
#SBATCH --time=10:00:00
#SBATCH --output=logs/combined_db_%j.out
#SBATCH --error=logs/combined_db_%j.err
#
# ONE DATABASE OF ALL SIMULATIONS (2026-11-13): scripts/98b_build_combined_database.R (log logs/combined_db_<job>.out)
# Reads database_reports/<run>/; writes database_reports/combined/ only.
set -uo pipefail
source "${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "$R_MODULE" "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE"
export R_LIBS_USER="${R_LIBS_USER:-$HOME/R/library}"
cd "$PKG_ROOT"
echo "=== combined database $(date '+%F %T') on $(hostname) ==="
$R_BIN scripts/98b_build_combined_database.R . ${ALLDB_ARGS:-}
echo "=== finished $(date '+%F %T') ==="
