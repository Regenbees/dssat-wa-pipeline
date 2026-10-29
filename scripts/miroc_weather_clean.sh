#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-13 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/miroc_weather_clean.sh
# =============================================================================
# MIROC WEATHER CLEANING (2026-10-13). DSSAT ends a season at the first invalid weather value, and the hist-nat files hold
# negative rain on 4.9% of all days (every file; none in historicalssp245), so every hist-nat season ended before planting.
# This writes CLEANED COPIES of the renamed weather files; the originals and the link tree are never modified.
#
#   bash miroc_weather_clean.sh --links=<link tree> --out=<clean dir> [--scenarios=hist-nat,historicalssp245]
#        [--realizations=r1i1p1f1,... | --first=N] [--mode=conserve|zero] [--window=5] [--jobs=16] [--force]
#
# Rules (identical for every scenario and realization):
#   RAIN < 0       conserve (default): the negative amount is taken from rain on wet days within +-WINDOW days (nearest first,
#                  both sides), so the total is preserved wherever it can be; only what cannot be recovered in the window is
#                  dropped (reported as "unrecovered", the net water added). zero: set to 0.0, which adds the whole negative
#                  amount as water (about +19 mm/yr in hist-nat only) and would bias a hist-nat vs historical comparison.
#   SRAD <= 0 or TMIN > TMAX   not physical in this region: SRAD, TMAX and TMIN of that day are linearly interpolated from the
#                  nearest good days (RAIN and CO2 of that day are kept).
# Everything else (DATE, CO2, headers, every untouched line) is copied byte for byte. Data lines stay 37 characters.
# Output:   <out>/links/<scenario>/<realization>/<same file names>      and a marker file .clean_done (a finished folder is
#           skipped on re-runs unless --force)
#           <out>/reports/<scenario>_<realization>.csv   one summary line per folder
set -uo pipefail
export LC_ALL=C
LINKS=""; OUT=""; SCEN="hist-nat,historicalssp245"; REALS=""; FIRST=""; MODE=conserve; WIN=5; JOBS=16; FORCE=0
for a in "$@"; do
  case "$a" in --links=*) LINKS="${a#*=}" ;; --out=*) OUT="${a#*=}" ;; --scenarios=*) SCEN="${a#*=}" ;; --realizations=*) REALS="${a#*=}" ;;
    --first=*) FIRST="${a#*=}" ;; --mode=*) MODE="${a#*=}" ;; --window=*) WIN="${a#*=}" ;; --jobs=*) JOBS="${a#*=}" ;; --force) FORCE=1 ;;
    *) echo "unknown option $a"; exit 2 ;; esac
done
[[ -n "$LINKS" && -d "$LINKS" && -n "$OUT" ]] || { echo "usage: bash $0 --links=<tree> --out=<dir> [--scenarios=a,b] [--realizations=r1i1p1f1,..|--first=N] [--mode=conserve|zero] [--window=5]"; exit 2; }
[[ "$MODE" == conserve || "$MODE" == zero ]] || { echo "ERROR: --mode must be conserve or zero"; exit 2; }
IFS=',' read -ra SL <<< "$SCEN"
if [[ -n "$REALS" ]]; then IFS=',' read -ra RL <<< "$REALS"
elif [[ -n "$FIRST" ]]; then RL=(); for ((i = 1; i <= FIRST; i++)); do RL+=("r${i}i1p1f1"); done
else RL=(r1i1p1f1); fi
export MODE WIN

clean_files() {   # <outdir> <statsfile> files...
  local o="$1" st="$2" f; shift 2
  for f in "$@"; do
    awk -v nm="$(basename "$f")" -v mode="$MODE" -v W="$WIN" -v sf="$st" '
      FNR <= 4 { print; next }
      { n++; L[n] = $0
        if (length($0) != 37) odd++
        s[n] = substr($0, 6, 7) + 0; tx[n] = substr($0, 13, 6) + 0; tn[n] = substr($0, 19, 6) + 0; r[n] = substr($0, 25, 6) + 0 }
      END {
        for (i = 1; i <= n; i++) bad[i] = (s[i] <= 0 || tn[i] > tx[i])
        for (i = 1; i <= n; i++) if (bad[i]) {
          p = i - 1; while (p >= 1 && bad[p]) p--
          q = i + 1; while (q <= n && bad[q]) q++
          if (p >= 1 && q <= n) { f = (i - p) / (q - p); s[i] = s[p] + f * (s[q] - s[p]); tx[i] = tx[p] + f * (tx[q] - tx[p]); tn[i] = tn[p] + f * (tn[q] - tn[p]) }
          else if (p >= 1) { s[i] = s[p]; tx[i] = tx[p]; tn[i] = tn[p] }
          else if (q <= n) { s[i] = s[q]; tx[i] = tx[q]; tn[i] = tn[q] }
          nbad++; chg[i] = 1 }
        for (i = 1; i <= n; i++) if (r[i] < 0) {
          neg++; a = -r[i]; negmm += a; r[i] = 0; chg[i] = 1
          if (mode == "conserve")
            for (k = 1; k <= W && a > 1e-9; k++)
              for (sd = -1; sd <= 1 && a > 1e-9; sd += 2) { j = i + sd * k
                if (j >= 1 && j <= n && r[j] > 0) { t = (r[j] < a ? r[j] : a); r[j] -= t; a -= t; chg[j] = 1 } }
          unrec += (a > 1e-9 ? a : 0) }
        for (i = 1; i <= n; i++) {
          if (!chg[i] || length(L[i]) != 37) { print L[i]; continue }
          rr = r[i]; if (rr < 0.0001) rr = 0
          printf "%s%7.1f%6.1f%6.1f%6.1f%s\n", substr(L[i], 1, 5), s[i], tx[i], tn[i], rr, substr(L[i], 31) }
        printf "%s,%d,%d,%.1f,%.1f,%d,%d\n", nm, n, neg, negmm, unrec, nbad, odd >> sf }' "$f" > "$o/$(basename "$f")"
  done
}
export -f clean_files

for s in "${SL[@]}"; do for r in "${RL[@]}"; do
  d="$LINKS/$s/$r"; o="$OUT/links/$s/$r"
  [[ -d "$d" ]] || { echo "ERROR: missing $d"; exit 2; }
  nsrc=$(find -L "$d" -maxdepth 1 -iname '*.WTH' | wc -l)
  if [[ "$FORCE" != 1 && -f "$o/.clean_done" ]] && (( $(find "$o" -maxdepth 1 -iname '*.WTH' | wc -l) == nsrc )); then echo "$s/$r: already cleaned ($nsrc files)"; continue; fi
  mkdir -p "$o" "$OUT/reports"; rm -f "$o/.clean_done"
  ST=$(mktemp); t0=$(date +%s)
  find -L "$d" -maxdepth 1 -iname '*.WTH' | sort | xargs -P "$JOBS" -n 25 bash -c 'clean_files "'"$o"'" "'"$ST"'" "$@"' _
  nout=$(find "$o" -maxdepth 1 -iname '*.WTH' | wc -l)
  (( nout == nsrc )) || { echo "ERROR: $s/$r wrote $nout of $nsrc files"; rm -f "$ST"; exit 1; }
  rep="$OUT/reports/${s}_${r}.csv"
  awk -F, -v s="$s" -v r="$r" -v mode="$MODE" -v w="$WIN" '
    BEGIN { print "scenario,realization,mode,window,files,days,negative_days,negative_mm,unrecovered_mm,bad_rad_temp_days,odd_length_lines,mean_negative_mm_per_year,mean_unrecovered_mm_per_year" }
    { f++; days += $2; neg += $3; nm += $4; un += $5; bad += $6; odd += $7 }
    END { yrs = days / f / 365.25
          printf "%s,%s,%s,%d,%d,%d,%d,%.0f,%.0f,%d,%d,%.2f,%.2f\n", s, r, mode, w, f, days, neg, nm, un, bad, odd, nm / f / yrs, un / f / yrs }' "$ST" > "$rep"
  rm -f "$ST"; touch "$o/.clean_done"
  echo "$s/$r: $nout files cleaned in $(( $(date +%s) - t0 )) s ($MODE) -> $rep"; tail -n 1 "$rep"
done; done
