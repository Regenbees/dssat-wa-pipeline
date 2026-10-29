#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-26 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_check_all.sbatch
# =============================================================================
#SBATCH --job-name=dssat_check
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --qos=short
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --mem=32G
#SBATCH --time=03:00:00
#SBATCH --output=/p/tmp/ponraj/dssat_wa/logs/check_all_%j.out
#SBATCH --error=/p/tmp/ponraj/dssat_wa/logs/check_all_%j.err
#
# CHECK OF ALL SCENARIO OUTCOMES (2026-10-26): scripts/97_check_all_runs.R (report in logs/check_all_<job>.out, tables in run_checks/)
# Only reads the result folders; writes run_checks/.
set -uo pipefail
source "/p/tmp/ponraj/dssat_wa/slurm/config.env"
module load "$R_MODULE" "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE"
export R_LIBS_USER="${R_LIBS_USER:-$HOME/R/library}"
cd "$PKG_ROOT"
echo "=== check of all runs $(date '+%F %T') on $(hostname) ==="
$R_BIN scripts/97_check_all_runs.R .
echo "=== finished $(date '+%F %T') ==="
