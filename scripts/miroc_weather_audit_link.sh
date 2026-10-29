#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-11 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/miroc_weather_audit_link.sh
# =============================================================================
# MIROC WEATHER ENSEMBLE: audit the files and build DSSAT-style names (2026-10-11).
# DSSAT finds a weather file by the 8-character station code in the FileX, and this project's
# convention is <GridID><YY of first year><NN number of years>.WTH (AAAC7941 = 1979, 41 years).
# The MIROC files are named <GridID>.WTH only. This script
#   1. AUDITS: reads the first and last date of every file (fast: header lines and the last line only),
#      derives the start year, end year and number of years, and writes weather_audit.csv
#   2. SUMMARISES: counts how many files share each (scenario, first date, last date, years) combination,
#      so any file with a different period shows up immediately
#   3. LINKS (only with --apply): creates <out>/links/<scenario>/<realization>/<GridID><YY><NN>.WTH as
#      symbolic links to the originals. Nothing in the source folders is ever changed or copied.
#
#   bash miroc_weather_audit_link.sh --src=<Weather_MIROC_WA> --out=<folder for the new tree> [--apply] [--jobs=16]
#                                    [--scenarios=hist-nat,historicalssp245] [--realizations=r1i1p1f1,r2i1p1f1]
#
#   --realizations   restrict to some realizations (default all) - e.g. one for a quick test
#   --apply          create the links; without it only the audit and the summary are made
#
# Two-digit years: YY >= 50 is read as 19YY, otherwise 20YY (the project's weather runs 1960 to 2020 and
# 1979 to 2019 with this reading). A span of more than 99 years cannot be coded and is flagged.
set -uo pipefail
SRC=""; OUT=""; APPLY=0; JOBS=16; SCEN=""; REAL=""
for a in "$@"; do
  case "$a" in
    --src=*) SRC="${a#--src=}" ;; --out=*) OUT="${a#--out=}" ;; --apply) APPLY=1 ;; --jobs=*) JOBS="${a#--jobs=}" ;;
    --scenarios=*) SCEN="${a#--scenarios=}" ;; --realizations=*) REAL="${a#--realizations=}" ;;
    *) echo "unknown option $a"; exit 2 ;;
  esac
done
[[ -d "$SRC" && -n "$OUT" ]] || { echo "usage: bash $0 --src=<dir> --out=<dir> [--apply] [--jobs=16] [--scenarios=..] [--realizations=..]"; exit 2; }
mkdir -p "$OUT"
AUDIT="$OUT/weather_audit.csv"
if [[ -z "$SCEN" ]]; then SCEN=$(ls "$SRC" | paste -sd, -); fi

audit_one() {   # path -> one CSV line
  local f="$1" rel scen real base first last l1 l4 hdr_ok
  rel="${f#"$SRC"/}"; scen="${rel%%/*}"; rel="${rel#*/}"; real="${rel%%/*}"; base="$(basename "$f" .WTH)"
  l1=$(sed -n '1p' "$f"); l4=$(sed -n '4p' "$f")
  first=$(sed -n '5{p;q}' "$f" | awk '{print $1}'); last=$(tail -n 1 "$f" | awk '{print $1}')
  hdr_ok=0; [[ "$l1" == "*WEATHER DATA"* && "$l4" == "@DATE"* ]] && hdr_ok=1
  awk -v s="$scen" -v r="$real" -v g="$base" -v a="$first" -v b="$last" -v h="$hdr_ok" -v by="$(stat -c %s "$f" 2>/dev/null || echo 0)" 'BEGIN {
      ya = -1; yb = -1; da = -1; db = -1; fmt = "yydoy"
      if (length(a) == 5) { ya = substr(a, 1, 2) + 0; da = substr(a, 3) + 0; ya = ya + (ya >= 50 ? 1900 : 2000) }
      else if (length(a) == 7) { ya = substr(a, 1, 4) + 0; da = substr(a, 5) + 0; fmt = "yyyydoy" }
      if (length(b) == 5) { yb = substr(b, 1, 2) + 0; db = substr(b, 3) + 0; yb = yb + (yb >= 50 ? 1900 : 2000) }
      else if (length(b) == 7) { yb = substr(b, 1, 4) + 0; db = substr(b, 5) + 0 }
      n = (ya > 0 && yb > 0) ? yb - ya + 1 : 0
      ok = (h == 1 && ya > 0 && yb > 0 && n >= 1 && n <= 99) ? 1 : 0
      suf = ok ? sprintf("%02d%02d", ya % 100, n) : "ERR"
      printf "%s,%s,%s,%s,%s,%d,%d,%d,%d,%d,%s,%s,%d,%d\n", s, r, g, a, b, ya, yb, da, db, n, fmt, suf, by, ok }'
}
export -f audit_one; export SRC

echo "scenario,realization,gridid,first_date,last_date,first_year,last_year,first_doy,last_doy,n_years,date_format,suffix,bytes,ok" > "$AUDIT"
IFS=',' read -ra SL <<< "$SCEN"
for s in "${SL[@]}"; do
  if [[ -n "$REAL" ]]; then IFS=',' read -ra RL <<< "$REAL"; else mapfile -t RL < <(ls "$SRC/$s"); fi
  for r in "${RL[@]}"; do
    [[ -d "$SRC/$s/$r" ]] || { echo "skip: no folder $SRC/$s/$r" >&2; continue; }
    find "$SRC/$s/$r" -maxdepth 1 -name '*.WTH' -type f | sort | xargs -P "$JOBS" -n 100 bash -c 'for f; do audit_one "$f"; done' _ >> "$AUDIT"
  done
  echo "audited scenario $s" >&2
done

echo
echo "=== files audited: $(($(wc -l < "$AUDIT") - 1))   -> $AUDIT"
echo "=== files per (scenario, first date, last date, years, suffix, ok):"
awk -F, 'NR > 1 { k = $1 " | first " $4 " (" $6 ") | last " $5 " (" $7 ") | years " $10 " | suffix " $12 " | ok " $14; c[k]++ } END { for (k in c) printf "%8d  %s\n", c[k], k }' "$AUDIT" | sort -k2
echo "=== files with problems (header not as expected, or years not codable): $(awk -F, 'NR > 1 && $14 != 1' "$AUDIT" | wc -l)"
echo "=== realizations and files per realization:"
awk -F, 'NR > 1 { c[$1 "," $2]++ } END { for (k in c) print c[k]}' "$AUDIT" | sort | uniq -c | awk '{printf "  %d realization folder(s) with %d files\n", $1, $2}'
echo "=== grid IDs identical in every realization? distinct grid IDs: $(awk -F, 'NR > 1 {print $3}' "$AUDIT" | sort -u | wc -l)"

if [[ "$APPLY" == 1 ]]; then
  LINKS="$OUT/links"; n=0; bad=0
  while IFS=, read -r s r g a b ya yb da db ny fmt suf by ok; do
    if [[ "$ok" != 1 ]]; then bad=$((bad + 1)); continue; fi
    d="$LINKS/$s/$r"; [[ -d "$d" ]] || mkdir -p "$d"
    ln -sfn "$SRC/$s/$r/$g.WTH" "$d/${g}${suf}.WTH" && n=$((n + 1))
  done < <(tail -n +2 "$AUDIT")
  echo "=== links created: $n   skipped (problem files): $bad   -> $LINKS/<scenario>/<realization>/<GridID><YY><NN>.WTH"
else
  echo "=== dry run: no links created (add --apply to create them under $OUT/links)"
fi
