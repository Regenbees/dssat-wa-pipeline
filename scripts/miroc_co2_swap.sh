#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-13 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/miroc_co2_swap.sh
# =============================================================================
# WEATHER COLUMN SWAP TEST (2026-10-11, generalized 2026-10-13): copy one realization of a scenario's weather files,
# replacing ONLY the chosen columns with the same columns of another scenario (same realization, same dates).
# Everything else is untouched. Running the model on this tree and comparing with the original isolates which
# weather variable (or CO2) drives a difference. The new files are real copies, named like the links.
#
#   bash miroc_co2_swap.sh --links=<links tree> --out=<new folder> [--scenario=hist-nat] [--co2-from=historicalssp245]
#                          [--realization=r1i1p1f1] [--columns=CO2] [--jobs=16]
#
#   --columns   comma list of SRAD,TMAX,TMIN,RAIN,CO2 (default CO2); --co2-from is the scenario they are taken from
#
# Output: <out>/links/<scenario>/<realization>/<GridID><YY><NN>.WTH   (use as --links=<out>/links)
# Fixed layout of the data lines (as in the MIROC files): DATE 1-5, SRAD 6-12, TMAX 13-18, TMIN 19-24, RAIN 25-30, CO2 31-37.
set -uo pipefail
LINKS=""; OUT=""; SCEN="hist-nat"; FROM="historicalssp245"; REAL="r1i1p1f1"; JOBS=16; COLS="CO2"
for a in "$@"; do
  case "$a" in --links=*) LINKS="${a#*=}" ;; --out=*) OUT="${a#*=}" ;; --scenario=*) SCEN="${a#*=}" ;; --co2-from=*) FROM="${a#*=}" ;;
    --realization=*) REAL="${a#*=}" ;; --jobs=*) JOBS="${a#*=}" ;; --columns=*) COLS="${a#*=}" ;; *) echo "unknown option $a"; exit 2 ;; esac
done
[[ -d "$LINKS/$SCEN/$REAL" && -d "$LINKS/$FROM/$REAL" && -n "$OUT" ]] || { echo "usage: bash $0 --links=<tree> --out=<dir> [--scenario=hist-nat] [--co2-from=historicalssp245] [--realization=r1i1p1f1] [--columns=CO2]"; exit 2; }
IFS=',' read -ra CC <<< "$COLS"
for c in "${CC[@]}"; do case "$c" in SRAD|TMAX|TMIN|RAIN|CO2) ;; *) echo "ERROR: unknown column $c (use SRAD,TMAX,TMIN,RAIN,CO2)"; exit 2 ;; esac; done
D="$OUT/links/$SCEN/$REAL"; mkdir -p "$D"
swap_one() {
  local name="$1" src ref
  src=$(readlink -f "$LINKS/$SCEN/$REAL/$name"); ref=$(readlink -f "$LINKS/$FROM/$REAL/$name")
  [[ -f "$src" && -f "$ref" ]] || { echo "MISSING $name"; return; }
  if [[ $(wc -l < "$src") != $(wc -l < "$ref") ]]; then echo "LENGTH-MISMATCH $name"; return; fi
  awk -v cols="$COLS" '
    BEGIN { n = split(cols, a, ","); for (i = 1; i <= n; i++) sel[a[i]] = 1
            st["SRAD"] = 6; ln["SRAD"] = 7; st["TMAX"] = 13; ln["TMAX"] = 6; st["TMIN"] = 19; ln["TMIN"] = 6
            st["RAIN"] = 25; ln["RAIN"] = 6; st["CO2"] = 31; ln["CO2"] = 7 }
    NR == FNR { if (FNR > 4) r[FNR] = $0; next }
    FNR > 4 { s = $0
              if (substr(s, 1, 5) != substr(r[FNR], 1, 5)) bad = 1
              for (k in sel) s = substr(s, 1, st[k] - 1) substr(r[FNR], st[k], ln[k]) substr(s, st[k] + ln[k])
              print s; next }
    { print }
    END { if (bad) print "DATE-MISMATCH" > "/dev/stderr" }' "$ref" "$src" > "$D/$name"
}
export -f swap_one; export LINKS SCEN FROM REAL D COLS
ls "$LINKS/$SCEN/$REAL" | xargs -P "$JOBS" -n 50 bash -c 'for n; do swap_one "$n"; done' _ 2>&1 | sort | uniq -c | head
n=$(ls "$D" | wc -l); echo "=== files written: $n in $D  (columns $COLS taken from $FROM)"
f=$(ls "$D" | head -1)
echo "--- example $f:"; sed -n '4,6p' "$D/$f"; tail -n 2 "$D/$f"
