#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-26 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_data_index.sbatch
# =============================================================================
#SBATCH --job-name=dssat_index
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --qos=short
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --mem=64G
#SBATCH --time=08:00:00
#SBATCH --output=/p/tmp/ponraj/dssat_wa/logs/data_index_%j.out
#SBATCH --error=/p/tmp/ponraj/dssat_wa/logs/data_index_%j.err
#
# DATA INDEX (2026-10-26): scripts/96_build_data_index.R with the arguments in INDEX_ARGS
# (set by slurm/submit_data_index.sh). Writes results_finalrun/validation, accuracy_database/ and DATA_INDEX/ only.
set -uo pipefail
source "/p/tmp/ponraj/dssat_wa/slurm/config.env"
module load "$R_MODULE" "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE"
export R_LIBS_USER="${R_LIBS_USER:-$HOME/R/library}"
cd "$PKG_ROOT"
echo "=== data index $(date '+%F %T') on $(hostname): ${INDEX_ARGS:-} ==="
$R_BIN scripts/96_build_data_index.R . ${INDEX_ARGS:-}
echo "=== finished $(date '+%F %T') ==="
