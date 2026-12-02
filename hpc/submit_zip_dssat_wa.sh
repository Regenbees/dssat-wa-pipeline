#!/bin/bash
# ZIP OF THE WHOLE PACKAGE $PKG_ROOT into $PROJECT_DIR/dssat_wa_<date>.zip (job_zip_dssat_wa.sbatch).
#   bash slurm/submit_zip_dssat_wa.sh
# Options (environment): DEST=<folder> ZIP_NAME=<name>.zip SKIP_TEST=1 SKIP_SPACE_CHECK=1
# Log: logs/zip_dssat_wa_<job>.out (left out of the zip)
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
export DEST="${DEST:-$PROJECT_DIR}" SRC="${SRC:-$PWD}" ZIP_NAME="${ZIP_NAME:-}" SKIP_TEST="${SKIP_TEST:-0}" SKIP_SPACE_CHECK="${SKIP_SPACE_CHECK:-0}"
[[ -z "$ZIP_NAME" ]] && unset ZIP_NAME
sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' slurm/job_zip_dssat_wa.sbatch > slurm/.job_zip_dssat_wa.tmp
J=$(sbatch --parsable --export=ALL slurm/.job_zip_dssat_wa.tmp); rm -f slurm/.job_zip_dssat_wa.tmp
echo "zip job $J submitted: $SRC -> $DEST"
echo "follow it with: tail -f logs/zip_dssat_wa_${J}.out"
