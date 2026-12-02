#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-26 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/submit_data_index.sh
# =============================================================================
# Submit the data index job (scripts/96_build_data_index.R). Options are passed on, for example:
#   bash slurm/submit_data_index.sh                                  # validation (all crops) + accuracy database + index
#   bash slurm/submit_data_index.sh --parts=index                    # only refresh the index (e.g. after new runs finished)
set -euo pipefail
cd "$(dirname "$0")/.."
source slurm/config.env
mkdir -p logs
export INDEX_ARGS="$*"
sed -e "s/__ACCOUNT__/$HPC_ACCOUNT/" -e "s/__PARTITION__/$HPC_PARTITION/" -e '/^#SBATCH --[a-z-]*=$/d' slurm/job_data_index.sbatch > slurm/.job_data_index.tmp
J=$(sbatch --parsable --export=ALL slurm/.job_data_index.tmp); rm -f slurm/.job_data_index.tmp
echo "data index job $J submitted (arguments: ${INDEX_ARGS:-none}); log: logs/data_index_${J}.out"
echo "results: $PKG_ROOT/DATA_INDEX/DATA_INDEX.xlsx, $PKG_ROOT/accuracy_database/, $PKG_ROOT/results_finalrun/validation/"
