#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc_pik/transfer/get_sowing_checks.sh
# =============================================================================
# Copies the results of the two sowing checks (maps, summaries, tables) from the cluster to this Mac.
# The Mac rsync takes one source per command, so every file is copied on its own. Missing files are reported, not fatal.
#   bash get_sowing_checks.sh [crop]        (default Maize)
CROP=${1:-Maize}
HERE="$(cd "$(dirname "$0")/.." && pwd)"
# laptop settings (login host, package folder on the cluster, sharing group): transfer/remote.env, made from remote.env.example
[[ -f "$HERE/transfer/remote.env" ]] && source "$HERE/transfer/remote.env"
REMOTE="${REMOTE_HOST:?set REMOTE_HOST in transfer/remote.env}:${REMOTE_PKG:?set REMOTE_PKG in transfer/remote.env}/results_autoplant"
DEST="${LOCAL_REVIEW_DIR:-$HERE/review}/sowing_checks"
mkdir -p "$DEST/sowing_test" "$DEST/sowing_interaction"

get() {   # get <remote file> <local folder>
  if rsync -a "$REMOTE/$1" "$2/" 2>/dev/null; then echo "  ok      $1"; else echo "  MISSING $1"; fi
}
echo "sowing-condition test -> $DEST/sowing_test"
for f in map_pct_sown_shift-30.png map_pct_sown_shift+0.png map_pct_sown_shift+30.png \
         SOWING_TEST_SUMMARY.txt sowing_test_overall.csv sowing_test_by_zone.csv sowing_test_by_country.csv sowing_test_by_cell.csv.gz; do
  get "sowing_test/$f" "$DEST/sowing_test"
done
echo "sowing-interaction analysis -> $DEST/sowing_interaction"
for f in SOWING_INTERACTION.txt by_parameter.csv by_province.csv best_offset_by_province.csv; do
  get "sowing_interaction/$CROP/$f" "$DEST/sowing_interaction"
done
open "$DEST" 2>/dev/null || true
