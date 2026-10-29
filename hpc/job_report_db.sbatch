#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-28 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_report_db.sbatch
# =============================================================================
#SBATCH --job-name=dssat_repdb
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --qos=short
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --mem=32G
#SBATCH --time=10:00:00
#SBATCH --output=/p/tmp/ponraj/dssat_wa/logs/report_db_%j.out
#SBATCH --error=/p/tmp/ponraj/dssat_wa/logs/report_db_%j.err
#
# REPORT DATABASES + MASTER CATALOGUE (2026-10-28): scripts/98_build_report_database.R (log logs/report_db_<job>.out)
# Only reads the result folders; writes database_reports/.
set -uo pipefail
source "/p/tmp/ponraj/dssat_wa/slurm/config.env"
module load "$R_MODULE" "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE"
export R_LIBS_USER="${R_LIBS_USER:-$HOME/R/library}"
cd "$PKG_ROOT"
echo "=== report database $(date '+%F %T') on $(hostname) ==="
$R_BIN scripts/98_build_report_database.R . ${REPDB_ARGS:-}
echo "=== finished $(date '+%F %T') ==="
