#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-29 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : tools/configure.sh
# =============================================================================
# Point the pipeline at YOUR cluster account and folders. The scripts were written for the PIK HPC2024 cluster
# and carry its paths (scratch base /p/tmp/ponraj, project storage /p/projects/climakid, SLURM account agrica).
# This replaces them in every script and document of this repository. Run it once after cloning, from the
# repository root. Without --apply it only lists what it would change.
#
#   bash tools/configure.sh --base=/p/tmp/<you> --project=/p/projects/<yourproject> --account=<slurm account> \
#        [--host=<user>@<login host>] [--apply]
#
#   --base     your scratch base; the package then lives in <base>/dssat_wa, temporary DSSAT folders in
#              <base>/dssat_scratch and the MIROC weather in <base>/miroc_weather_clean
#   --project  persistent project storage that holds the DSSAT build (<project>/dssat485/dscsm048)
#   --account  SLURM account for sbatch (sacctmgr -p show assoc where user=$USER lists yours)
#   --host     ssh target used by the sync helpers (default ponraj@hpc.pik-potsdam.de)
# Partition, QOS and module versions are in hpc/config.env; edit them there by hand if your cluster differs.
set -euo pipefail
cd "$(dirname "$0")/.."
BASE=""; PROJ=""; ACC=""; HOST=""; APPLY=0
for a in "$@"; do
  case "$a" in --base=*) BASE="${a#*=}" ;; --project=*) PROJ="${a#*=}" ;; --account=*) ACC="${a#*=}" ;; --host=*) HOST="${a#*=}" ;;
    --apply) APPLY=1 ;; *) echo "unknown option $a"; exit 2 ;; esac
done
[[ -n "$BASE$PROJ$ACC$HOST" ]] || { sed -n '8,21p' "$0"; exit 2; }
FILES=$(grep -rIl --exclude-dir=.git -e "/p/tmp/ponraj" -e "/p/projects/climakid" -e "HPC_ACCOUNT=agrica" -e "ponraj@hpc.pik-potsdam.de" R scripts hpc postprocessing docs README.md 2>/dev/null || true)
echo "files with cluster-specific values: $(echo "$FILES" | grep -c . || true)"
[[ -n "$BASE" ]] && echo "  /p/tmp/ponraj        -> $BASE      ($(grep -rIo --exclude-dir=.git /p/tmp/ponraj $FILES | wc -l) places)"
[[ -n "$PROJ" ]] && echo "  /p/projects/climakid -> $PROJ"
[[ -n "$ACC"  ]] && echo "  HPC_ACCOUNT=agrica   -> HPC_ACCOUNT=$ACC"
[[ -n "$HOST" ]] && echo "  ponraj@hpc.pik-potsdam.de -> $HOST"
if [[ "$APPLY" != 1 ]]; then echo "(dry run) add --apply to change the files"; exit 0; fi
for f in $FILES; do
  B="$BASE" P="$PROJ" A="$ACC" H="$HOST" perl -pi -e '
    s{/p/tmp/ponraj}{$ENV{B}}g if length $ENV{B};
    s{/p/projects/climakid}{$ENV{P}}g if length $ENV{P};
    s{HPC_ACCOUNT=agrica}{HPC_ACCOUNT=$ENV{A}}g if length $ENV{A};
    s{ponraj\@hpc\.pik-potsdam\.de}{$ENV{H}}g if length $ENV{H};' "$f"
done
echo "done. Check with: git diff --stat"
