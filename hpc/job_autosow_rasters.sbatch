#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-11-13
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_autosow_rasters.sbatch
# =============================================================================
#SBATCH --job-name=dssat_autorast
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --mem=32G
#SBATCH --time=12:00:00
#SBATCH --output=logs/autosow_rasters_%j.out
#SBATCH --error=logs/autosow_rasters_%j.err
#
# RASTERS AND ACCURACY OF THE AUTOMATIC SOWING (2026-11-13): scripts/79_autosow_rasters.R (log logs/autosow_rasters_<job>.out)
# Reads results_autoplant/<set>/ and the W5E5 tables of the automatic-sowing runs; writes only new folders
# (results_autoplant/<set>/rasters, results_autoplant/<set>/accuracy, <run>/rasters_final). Existing files are skipped.
set -uo pipefail
source "${SLURM_SUBMIT_DIR:-.}/slurm/config.env"
load_modules "$R_MODULE" "$GDAL_MODULE" "$PROJ_MODULE" "$SQLITE_MODULE" "$GEOS_MODULE"
export R_LIBS_USER="${R_LIBS_USER:-$HOME/R/library}"
cd "$PKG_ROOT"
echo "=== automatic-sowing rasters $(date '+%F %T') on $(hostname) ==="
$R_BIN scripts/79_autosow_rasters.R . ${AUTORAST_ARGS:-}
echo "=== finished $(date '+%F %T') ==="
