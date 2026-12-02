#!/bin/bash
#SBATCH --job-name=dssat_zip
#SBATCH --account=__ACCOUNT__
#SBATCH --partition=__PARTITION__
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=2
#SBATCH --mem=8G
#SBATCH --time=23:00:00
#SBATCH --output=logs/zip_dssat_wa_%j.out
#SBATCH --error=logs/zip_dssat_wa_%j.err
#
# ZIP OF THE WHOLE PACKAGE $PKG_ROOT (2026-11-20), to keep it in $PROJECT_DIR.
#   1  sizes: dssat_wa and the free space at the destination; stops if the free space is smaller than dssat_wa (SKIP_SPACE_CHECK=1 skips)
#   2  zip written straight to <DEST>/dssat_wa_<date>.zip.part; the folder unpacks as dssat_wa/. Links (WA_final_cluster) are kept as
#      links (-y), so their files are not stored twice and still work after unzipping. -1 = fast (csv.gz and rasters are packed already).
#      Left out: zip files already in dssat_wa (older package zips) and this job's own log.
#   3  check: unzip -t of every entry (SKIP_TEST=1 skips) and the number of entries against the number of files and links in dssat_wa
#   4  .part renamed to .zip, given to the sharing group (SHARE_GROUP), read and write for the group (664)
# dssat_wa itself is only read: nothing in it is changed, moved or deleted. An existing zip of the same name is never overwritten.
# Options (environment): DEST (default $PROJECT_DIR), SRC (default $PKG_ROOT), ZIP_NAME, SKIP_TEST, SKIP_SPACE_CHECK
set -uo pipefail
source "${SLURM_SUBMIT_DIR:-.}/slurm/config.env"           # PKG_ROOT, PROJECT_DIR, set_group of this cluster
SRC="${SRC:-$PKG_ROOT}"; DEST="${DEST:-$PROJECT_DIR}"
ZIP="$DEST/${ZIP_NAME:-dssat_wa_$(date +%Y-%m-%d).zip}"
step() { echo; echo "=== $* $(date '+%F %T') ==="; }
fail() { echo "STOP: $*"; exit 1; }

step "0 settings"
echo "source      $SRC"; echo "zip         $ZIP"
[[ -d "$SRC" ]] || fail "$SRC is not a folder"
[[ -e "$ZIP" ]] && fail "$ZIP exists; rename it or set ZIP_NAME=<other name>.zip"
mkdir -p "$DEST" || fail "cannot create $DEST"
[[ -w "$DEST" ]] || fail "no write permission in $DEST"
rm -f "$ZIP.part"                               # an unfinished .part of an earlier attempt of this same zip

step "1 sizes"
src_kb=$(du -sk "$SRC" | cut -f1)               # real size; links are not followed
free_kb=$(df -Pk "$DEST" | awk 'NR==2{print $4}')
n_src=$(find "$SRC" \( -type f -o -type l \) ! -name '*.zip' ! -name '*.zip.part' | wc -l)
n_dir=$(find "$SRC" -type d | wc -l)
printf "dssat_wa    %'d MB in %'d files and links, %'d folders\n" $((src_kb/1024)) "$n_src" "$n_dir"
printf "free space  %'d MB at %s\n" $((free_kb/1024)) "$DEST"
if [[ "${SKIP_SPACE_CHECK:-0}" != "1" && "$free_kb" -lt "$src_kb" ]]; then
  fail "less free space than the size of dssat_wa (the zip is usually smaller; SKIP_SPACE_CHECK=1 to try anyway)"
fi

step "2 zip"
cd "$(dirname "$SRC")" || fail "cannot enter $(dirname "$SRC")"
B=$(basename "$SRC")
zip -r -y -1 -q "$ZIP.part" "$B" -x "$B/*.zip" -x "$B/*.zip.part" -x "$B/logs/zip_dssat_wa_*"
rc=$?
# 18 = some files could not be read (e.g. a log written by another job at that moment); the zip is still complete otherwise
if [[ $rc -ne 0 && $rc -ne 18 ]]; then rm -f "$ZIP.part"; fail "zip failed with code $rc (the unfinished .part was removed)"; fi
[[ $rc -eq 18 ]] && echo "NOTE: zip code 18, some files could not be read; see the .err log"
ls -lh "$ZIP.part"

step "3 check"
n_zip=$(unzip -Z1 "$ZIP.part" | grep -cv '/$')
echo "entries in the zip: $n_zip files and links | in dssat_wa: $n_src"
[[ "$n_zip" -lt "$n_src" ]] && echo "WARNING: $((n_src - n_zip)) fewer entries than in dssat_wa (files removed or unreadable during the zip?)"
if [[ "${SKIP_TEST:-0}" != "1" ]]; then
  unzip -tq "$ZIP.part" > /dev/null || fail "unzip -t found damaged entries; the file is kept as $ZIP.part for a look"
  echo "unzip -t: every entry OK"
fi

step "4 finish"
mv "$ZIP.part" "$ZIP" || fail "rename of $ZIP.part failed"
set_group "$ZIP" 2>/dev/null; chmod 664 "$ZIP"
ls -lh "$ZIP"
echo "top folders in the zip:"; unzip -Z1 "$ZIP" | awk -F/ 'NF>2{print $1"/"$2}' | sort -u
echo; echo "unpack with:  cd <folder> && unzip $(basename "$ZIP")     (gives dssat_wa/)"
step "finished"
