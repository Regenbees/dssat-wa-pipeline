#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-11 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc/job_miroc_links.sbatch
# =============================================================================
#SBATCH --job-name=miroc_links
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --qos=short
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=16
#SBATCH --time=04:00:00
#SBATCH --output=/p/tmp/ponraj/dssat_wa/logs/miroc_links_%j.out
#SBATCH --error=/p/tmp/ponraj/dssat_wa/logs/miroc_links_%j.err
#
# Step 1 of the MIROC ensemble run (2026-10-11): audit every weather file (first and last date) and build the
# renamed symlink tree  <MIROC_OUT>/links/<scenario>/<realization>/<GridID><YY><NN>.WTH
# Nothing in the source folders is changed. Exits with an error if any file has a problem, so the dependent
# simulation array does not start on bad input.
# Settings (environment, set by slurm/submit_miroc_all.sh): MIROC_SRC, MIROC_OUT, MIROC_REALS (comma list, empty = all).
set -uo pipefail
source "/p/tmp/ponraj/dssat_wa/slurm/config.env"
cd "$PKG_ROOT"
SRC="${MIROC_SRC:-/p/projects/climakid/containers/dssat/data/Weather_MIROC_WA}"
OUT="${MIROC_OUT:-/p/tmp/ponraj/miroc_weather}"
ARGS=(--src="$SRC" --out="$OUT" --jobs=${SLURM_CPUS_PER_TASK:-16} --apply)
[[ -n "${MIROC_REALS:-}" ]] && ARGS+=(--realizations="$MIROC_REALS")
echo "=== MIROC weather audit + links: src=$SRC out=$OUT realizations=${MIROC_REALS:-all} $(date '+%F %T') ==="
bash scripts/miroc_weather_audit_link.sh "${ARGS[@]}"
bad=$(awk -F, 'NR > 1 && $14 != 1' "$OUT/weather_audit.csv" | wc -l)
periods=$(awk -F, 'NR > 1 {print $4 "-" $5 "-" $12}' "$OUT/weather_audit.csv" | sort -u | wc -l)
echo "=== files with problems: $bad | distinct (first date, last date, suffix) combinations: $periods ==="
if (( bad > 0 || periods != 1 )); then echo "ERROR: the weather files are not uniform - not starting the simulations (see $OUT/weather_audit.csv)"; exit 1; fi
echo "=== OK $(date '+%F %T') ==="
