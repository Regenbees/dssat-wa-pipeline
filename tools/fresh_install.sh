#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-12-15
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : tools/fresh_install.sh
# =============================================================================
# START AGAIN FROM NOTHING, to see the whole installation work: deletes the code clone, the package and its scratch folder of
# ONE site file, downloads the code again from GitHub, gets the container again (downloaded, or compiled from source here),
# and builds and checks the package. Run it on a login node of the cluster:
#
#   bash tools/fresh_install.sh --site=<name> --dry-run          what would be deleted and done (nothing is changed)
#   bash tools/fresh_install.sh --site=<name>                    do it (asks you to type DELETE first)
#
#   --site=NAME            the site file hpc/sites/NAME.env of the clone: its PKG_ROOT, SCRATCH_DIR and CONTAINER are deleted
#                          and made again. Every site file of the clone is kept (copied to ~/.dssat_wa_sites/<date>/ first;
#                          the ones not in git are put back into the new clone)
#   --dir=DIR              the code clone (default: the clone this script is in)
#   --repo=URL             where the code comes from (default https://github.com/Regenbees/dssat-wa-pipeline.git)
#   --container=pull       download the published image (default; about 610 MB, a few minutes)
#   --container=build      compile it here from source: DSSAT from github.com/DSSAT and R with every package
#                          (container/dssat_wa_source.def, apptainer build --fakeroot; 30-90 minutes)
#   --container=keep       keep the container file as it is (not deleted, not made again)
#   --delete-results       needed when the package holds results (results*/ folders): they are deleted too
#   --yes                  do not ask (for a script); the safety checks below still apply
#
# Never deleted: the weather folders of the site file (W5E5_DIR, MIROC_HIST_DIR, MIROC_HISTNAT_DIR; the script stops if one of
# them lies inside a folder it would delete), anything outside the folders listed before you confirm, and the site files.
set -uo pipefail
SITE=""; DIR=""; REPO="https://github.com/Regenbees/dssat-wa-pipeline.git"; CMODE=pull; DELRES=0; YES=0; DRY=0
IMAGE="docker://ghcr.io/regenbees/dssat-wa-pipeline:latest"
for a in "$@"; do
  case "$a" in
    --site=*) SITE="${a#*=}" ;; --dir=*) DIR="${a#*=}" ;; --repo=*) REPO="${a#*=}" ;; --container=*) CMODE="${a#*=}" ;;
    --delete-results) DELRES=1 ;; --yes) YES=1 ;; --dry-run) DRY=1 ;;
    -h|--help) sed -n 8,28p "$0"; exit 0 ;;
    *) echo "unknown option $a (see --help)"; exit 2 ;;
  esac
done
die() { echo "ERROR: $*" >&2; exit 1; }
say() { printf '\n=== %s\n' "$*"; }
[[ -n "$SITE" ]] || die "give --site=<name> (one of: $(ls "$(dirname "$0")/../hpc/sites" 2>/dev/null | sed 's/\.env$//' | grep -v TEMPLATE | tr '\n' ' '))"
[[ "$CMODE" == pull || "$CMODE" == build || "$CMODE" == keep ]] || die "--container is pull, build or keep (got '$CMODE')"
[[ -n "$DIR" ]] || DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$(cd "$DIR" 2>/dev/null && pwd -P)" || die "no clone at $DIR (give --dir=)"

# this script lives in the clone it deletes: run from a copy outside it
if [[ "${FRESH_COPY:-}" != 1 ]]; then
  t=$(mktemp -d "${TMPDIR:-/tmp}/fresh_install.XXXX"); cp "$0" "$t/fresh_install.sh"
  FRESH_COPY=1 exec bash "$t/fresh_install.sh" "$@" --dir="$DIR"
fi

# ---- 1. the site file: read it, keep a copy -------------------------------------------------------------------------------------
SF="$DIR/hpc/sites/$SITE.env"; [[ -f "$SF" ]] || die "no site file $SF"
val() { ( set +u; source "$SF" >/dev/null 2>&1; eval "printf '%s' \"\${$1:-}\"" ); }
PKG_ROOT=$(val PKG_ROOT); SCRATCH=$(val SCRATCH_DIR); CONTAINER=$(val CONTAINER); RT=$(val CONTAINER_RUNTIME); RT=${RT:-apptainer}
CMOD=$(val CONTAINER_MODULE); W5=$(val W5E5_DIR); MH=$(val MIROC_HIST_DIR); MN=$(val MIROC_HISTNAT_DIR)
real() { [[ -e "$1" ]] && (cd "$1" 2>/dev/null && pwd -P) || echo "$1"; }
[[ -n "$PKG_ROOT" ]] || die "PKG_ROOT is empty in $SF"
DEL=("$DIR" "$PKG_ROOT"); [[ -n "$SCRATCH" ]] && DEL+=("$SCRATCH")
if [[ "$CMODE" != keep && -n "$CONTAINER" && -f "$CONTAINER" ]]; then
  case "$(real "$(dirname "$CONTAINER")")/" in "$(real "$PKG_ROOT")"/*) ;; *) DEL+=("$CONTAINER") ;; esac
fi
# ---- 2. safety checks ---------------------------------------------------------------------------------------------------------
for d in "${DEL[@]}"; do
  r=$(real "$d")
  case "$r" in /|/p|/p/tmp|/p/projects|/home|/tmp|"$HOME"|"$(real "$HOME")") die "will not delete $d" ;; esac
  case "$(real "$HOME")/" in "$r"/*) die "will not delete $d: it holds your home folder" ;; esac
  for w in "$W5" "$MH" "$MN"; do
    [[ -z "$w" ]] && continue
    case "$(real "$w")/" in "$r"/*) die "the weather folder $w lies inside $d: move it out first (it is not in git)" ;; esac
  done
done
if [[ "$CMODE" == keep && -n "$CONTAINER" ]]; then
  case "$(real "$CONTAINER")" in "$(real "$PKG_ROOT")"/*) die "--container=keep, but $CONTAINER lies inside the package that is deleted: use pull or build" ;; esac
fi
RES=$(ls -d "$PKG_ROOT"/results*/ 2>/dev/null | while read -r x; do [[ -n "$(ls -A "$x" 2>/dev/null)" ]] && echo "$x"; done)
if [[ -n "$RES" && "$DELRES" != 1 ]]; then
  echo "The package holds results:"; echo "$RES" | sed 's/^/    /'
  die "add --delete-results to delete them too, or copy them elsewhere first"
fi
command -v git >/dev/null || die "git not found"

say "Fresh installation of site $SITE"
echo "  deleted:"; for d in "${DEL[@]}"; do [[ -e "$d" ]] && printf '    %-60s %s\n' "$d" "$(du -sh "$d" 2>/dev/null | cut -f1)" || printf '    %-60s (not there)\n' "$d"; done
[[ -n "$RES" ]] && echo "  with the results: $(echo $RES)"
echo "  kept:     the site files of the clone (copied to ~/.dssat_wa_sites/<date>/ and put back), the weather ${W5:-?} ${MH:+, $MH}${MN:+, $MN}"
echo "  then:     git clone $REPO $DIR"
case "$CMODE" in
  pull)  echo "            container: download $IMAGE -> $CONTAINER" ;;
  build) echo "            container: compile from source (container/dssat_wa_source.def) -> $CONTAINER, 30-90 minutes" ;;
  keep)  echo "            container: kept as it is ($CONTAINER)" ;;
esac
echo "            package: bash tools/setup_cluster.sh --site=$SITE --no-pull (builds $PKG_ROOT and checks the site)"
[[ "$DRY" == 1 ]] && { echo; echo "(dry run: nothing deleted or changed)"; exit 0; }
if [[ "$YES" != 1 ]]; then
  read -r -p "Type DELETE to delete the folders above and install again: " v; [[ "$v" == DELETE ]] || { echo "nothing done"; exit 0; }
fi

# ---- 3. delete, download, build ------------------------------------------------------------------------------------------------
KD="$HOME/.dssat_wa_sites/$(date +%Y%m%d_%H%M%S)"; mkdir -p "$KD"; cp "$DIR"/hpc/sites/*.env "$KD/"   # every site file of the clone
KEEP="$KD/$SITE.env"; echo "site files kept in $KD"
LOG="$KD/fresh_install_$(date +%Y%m%d_%H%M%S).log"; exec > >(tee -a "$LOG") 2>&1; echo "log: $LOG"
cd "$HOME"
say "1/4 deleting"
for d in "${DEL[@]}"; do [[ -e "$d" || -L "$d" ]] || continue; echo "  rm -rf $d"; rm -rf "$d" || die "could not delete $d"; done
say "2/4 code from $REPO"
git clone "$REPO" "$DIR" || die "git clone failed"
for f in "$KD"/*.env; do [[ -e "$DIR/hpc/sites/$(basename "$f")" ]] || cp "$f" "$DIR/hpc/sites/"; done   # your own site files back
cp "$KEEP" "$DIR/hpc/sites/$SITE.env"
echo "  $(git -C "$DIR" log --oneline -1)"
say "3/4 container"
if [[ "$CMODE" != keep ]]; then
  if ! command -v "$RT" >/dev/null && [[ -n "$CMOD" ]]; then source /etc/profile.d/modules.sh 2>/dev/null || true; module load "$CMOD" 2>/dev/null || true; fi
  command -v "$RT" >/dev/null || die "$RT not found (CONTAINER_MODULE in the site file)"
  mkdir -p "$(dirname "$CONTAINER")"
  if [[ "$CMODE" == pull ]]; then
    "$RT" pull "$CONTAINER" "$IMAGE" || die "download of the container failed"
  else
    ( cd "$DIR" && "$RT" build --fakeroot "$CONTAINER" container/dssat_wa_source.def ) \
      || die "the container build failed (message above). If --fakeroot is not allowed here, use --container=pull"
  fi
  "$RT" test "$CONTAINER" 2>/dev/null | tail -3 || true
fi
say "4/4 package"
# no questions (stdin from /dev/null): the folders, container and weather are those of the site file, exactly as before
cd "$DIR" && bash tools/setup_cluster.sh --site="$SITE" --no-pull --weather="$W5" ${MH:+--hist="$MH"} ${MN:+--histnat="$MN"} \
  < /dev/null || die "setup_cluster.sh failed (message above)"
say "fresh installation done. Next:  cd $PKG_ROOT && bash slurm/menu.sh   (log: $LOG)"
