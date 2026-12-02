#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-31
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : hpc_pik/transfer/push_scripts.sh
# =============================================================================
# Copies every script of this package mirror (hpc_pik/scripts, hpc_pik/slurm and hpc_pik/R) to the cluster in one go, with ONE
# password prompt: it opens one SSH connection first and the copies reuse it (SSH connection sharing, closed at the end).
#   bash push_scripts.sh            copy
#   bash push_scripts.sh --dry-run  only list what would be copied
# Safe: never deletes anything on the cluster (no --delete), skips files that are NEWER on the cluster (-u), never
# sends slurm/config.env (cluster-specific) or hidden temporary files. Afterwards gives scripts, slurm and docs the sharing
# group REMOTE_GROUP of transfer/remote.env (read and write for the group), if one is set.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
# laptop settings (login host, package folder on the cluster, sharing group): transfer/remote.env, made from remote.env.example
[[ -f "$HERE/transfer/remote.env" ]] && source "$HERE/transfer/remote.env"
HOST="${REMOTE_HOST:?set REMOTE_HOST in transfer/remote.env (ssh alias or user@login host)}"; REMOTE="${REMOTE_PKG:?set REMOTE_PKG in transfer/remote.env (PKG_ROOT on the cluster)}"
DRY=""; [[ "${1:-}" == "--dry-run" ]] && DRY="-n"
CP="$HOME/.ssh/cm-%C"
SSHC="ssh -o ControlPath=$CP"

echo "opening one connection to $HOST (password once) ..."
ssh -o ControlMaster=yes -o ControlPath="$CP" -o ControlPersist=15m -fN "$HOST"
trap 'ssh -o ControlPath="$CP" -O exit "$HOST" 2>/dev/null || true' EXIT

for d in scripts slurm R; do
  echo; echo "=== $d/ ${DRY:+(dry run)} ==="
  rsync -avu $DRY -e "$SSHC" --exclude=config.env --exclude='.*' "$HERE/$d/" "$HOST:$REMOTE/$d/"
done
# the copy keeps the laptop's group: hand the copied folders back to the sharing group so colleagues can read them
if [[ -z "$DRY" && -n "${REMOTE_GROUP:-}" ]]; then
  $SSHC "$HOST" "cd $REMOTE && for d in scripts slurm R docs; do [ -d \$d ] && chgrp -R $REMOTE_GROUP \$d && chmod -R g+rwX \$d && find \$d -type d -exec chmod g+s {} +; done; echo 'group $REMOTE_GROUP set on scripts, slurm, R, docs'"
fi
echo; echo "done${DRY:+ (dry run: nothing copied)}."
