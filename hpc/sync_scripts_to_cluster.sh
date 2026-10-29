#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-06 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/sync_scripts_to_cluster.sh
# =============================================================================
# Copy ALL scripts (scripts/, slurm/ job files, transfer/) from the local package
# mirror to the cluster. NEVER uses --delete and never touches results/, results2/,
# calibration_db/ or config.env, so finished results cannot be lost. Run locally
# (WSL):
#   bash /mnt/c/ClusterSync/hpc_pik/transfer/sync_scripts_to_cluster.sh [user@host:/p/tmp/ponraj/dssat_wa]
set -euo pipefail
REMOTE=${1:-ponraj@hpc.pik-potsdam.de:/p/tmp/ponraj/dssat_wa}
HERE="$(cd "$(dirname "$0")/.." && pwd)"
# Windows editors / OneDrive can turn LF into CRLF, which breaks '#!/bin/bash' on the cluster
# ("bad interpreter"). Normalise every shell/SLURM file before sending.
sed -i 's/\r$//' "$HERE"/slurm/*.sh "$HERE"/slurm/*.sbatch "$HERE"/transfer/*.sh "$HERE"/scripts/*.sh 2>/dev/null || true
rsync -avh "$HERE/scripts/"  "$REMOTE/scripts/"
rsync -avh --exclude 'config.env' "$HERE/slurm/" "$REMOTE/slurm/"
rsync -avh "$HERE/transfer/" "$REMOTE/transfer/"
echo "scripts synced. On the cluster:  cd ${REMOTE#*:} && bash slurm/submit_rasters.sh"
