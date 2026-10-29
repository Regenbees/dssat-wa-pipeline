#!/bin/bash
# =============================================================================
# Created by : Ponraj
# Dated on   : 2026-10-13 (last updated)
# Project    : DSSAT West Africa calibration and climate-scenario pipeline
# File       : scripts/miroc_weather_scan_values.sh
# =============================================================================
# WEATHER VALUE AND FORMAT SCAN (2026-10-13). The first audit checked dates and structure only. DSSAT then ended every hist-nat
# season with "Precipitation data error on YR DOY" and zero yield, and DSSAT reads these files by fixed column positions
# and is case sensitive. This scans every file of one realization per scenario for invalid VALUES and for deviations from the
# FORMAT of the W5E5 files that DSSAT already reads correctly. Read-only: nothing is written or changed.
#
#   bash miroc_weather_scan_values.sh --links=<links tree> [--scenarios=hist-nat,historicalssp245] [--realization=r1i1p1f1]
#                                     [--w5e5=<folder of <GridID>7941.WTH>] [--w5e5-suffix=7941] [--jobs=16]
#
# Reference layout (verified on the W5E5 files):  lines 1-4 are 20/54/53/37 characters
#   *WEATHER DATA : AAAC
#   @ INSI      LAT     LONG  ELEV   TAV   AMP REFHT WNDHT
#    AAAC   12.250   13.750   -99   -99   -99   2.0   2.0
#   @DATE   SRAD  TMAX  TMIN  RAIN    CO2
#   60001   18.6  29.0  14.0   0.0  284.7        data lines: 37 characters, DATE 1-5, SRAD 6-12, TMAX 13-18, TMIN 19-24,
#                                                 RAIN 25-30, CO2 31-37, one decimal each, LF line ends, ASCII only
# Issue codes: NAME file name not <4 upper-case/digits><4 digits>.WTH | L1 line 1 | L2 line 2 | L3 line 3 (INSI, widths,
#   numbers) | L3REF header differs from the W5E5 file of the same cell | L4 line 4 | LEN data line not 37 characters | CR
#   carriage return | TAB tab | CHR non-ASCII | FLD a field not numeric with one decimal | DATE gap, duplicate or
#   out-of-order date | RAINNEG negative rain | SRAD0 radiation <= 0 | TXN TMIN > TMAX | RNG implausible temperature, radiation
#   or rain | CO2RNG CO2 outside 150-1500 | NOEOL no final newline | BLANK blank line.
# Cleaning is done by scripts/miroc_weather_clean.sh (one rule for every scenario); this script only reports.
set -uo pipefail
export LC_ALL=C
LINKS=""; SCEN="hist-nat,historicalssp245"; REAL="r1i1p1f1"; JOBS=16; W5=""; W5S=7941
for a in "$@"; do
  case "$a" in --links=*) LINKS="${a#*=}" ;; --scenarios=*) SCEN="${a#*=}" ;; --realization=*) REAL="${a#*=}" ;; --jobs=*) JOBS="${a#*=}" ;;
    --w5e5=*) W5="${a#*=}" ;; --w5e5-suffix=*) W5S="${a#*=}" ;; *) echo "unknown option $a"; exit 2 ;; esac
done
[[ -n "$LINKS" && -d "$LINKS" ]] || { echo "usage: bash $0 --links=<tree> [--scenarios=a,b] [--realization=r1i1p1f1] [--w5e5=<dir>]"; exit 2; }
[[ -z "$W5" || -d "$W5" ]] || { echo "ERROR: --w5e5 folder not found: $W5"; exit 2; }
IFS=',' read -ra SL <<< "$SCEN"
export W5 W5S
scan_files() {   # F|name|days|first|last|codes|neg|miss|minrain|sumneg   and   EX|code|name|line|text
  local f bn ref3 eol
  for f in "$@"; do
    bn=$(basename "$f"); ref3=""
    if [[ -n "$W5" && -f "$W5/${bn:0:4}${W5S}.WTH" ]]; then ref3=$(sed -n 3p "$W5/${bn:0:4}${W5S}.WTH"); fi
    eol=$(tail -c1 "$f" | od -An -tx1 | tr -d ' \n')
    cr=$(head -c 4096 "$f" | tr -cd '\r' | wc -c | tr -d ' ')   # byte level: CRLF line ends
    awk -v nm="$bn" -v ref3="$ref3" -v eol="$eol" -v cr="$cr" '
      function leap(y) { return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 }
      function flag(c, txt) { if (!(c in seen)) { seen[c] = 1; codes = codes (codes ? "," : "") c; ex[c] = FNR "|" txt } }
      function num(s) { return s ~ /^ *-?[0-9]+\.[0-9]$/ }
      BEGIN { insi = substr(nm, 1, 4); L2 = "@ INSI      LAT     LONG  ELEV   TAV   AMP REFHT WNDHT"; L4 = "@DATE   SRAD  TMAX  TMIN  RAIN    CO2"
              if (nm !~ /^[A-Z0-9][A-Z0-9][A-Z0-9][A-Z0-9][0-9][0-9][0-9][0-9]\.WTH$/) flag("NAME", nm)
              if (eol != "0a") flag("NOEOL", "last byte " eol)
              if (cr + 0 > 0) flag("CR", "carriage returns (CRLF line ends)") }
      { if ($0 ~ /\r/) flag("CR", "carriage return"); if ($0 ~ /\t/) flag("TAB", "tab character")
        if ($0 ~ /[^ -~\r\t]/) flag("CHR", "non-ASCII byte"); if ($0 ~ /^ *$/) flag("BLANK", "blank line") }
      FNR == 1 { if ($0 != "*WEATHER DATA : " insi) flag("L1", $0) }
      FNR == 2 { if ($0 != L2) flag("L2", $0) }
      # line 3 is compared by tokens and numbers, not by column width: the W5E5 files that DSSAT reads correctly write a
      # single-digit latitude or longitude one character narrower (e.g. " AAXY   5.750   -9.750")
      FNR == 3 { nt = split($0, t, " ")
                 ok = (nt == 8 && substr($0, 1, 1) == " " && t[1] == insi && t[2] ~ /^-?[0-9]+\.[0-9]+$/ && t[3] ~ /^-?[0-9]+\.[0-9]+$/)
                 for (i = 4; i <= 8; i++) if (t[i] !~ /^-?[0-9]+(\.[0-9]+)?$/) ok = 0
                 if (!ok) flag("L3", $0)
                 if (ref3 != "") { nr = split(ref3, rr, " "); same = (nr == nt && rr[1] == t[1])
                   for (i = 2; same && i <= 8; i++) if ((t[i] - rr[i]) * (t[i] - rr[i]) > 1e-6) same = 0
                   if (!same) flag("L3REF", $0 "  vs W5E5: " ref3) } }
      FNR == 4 { if ($0 != L4) flag("L4", $0) }
      FNR > 4 { days++
        if (length($0) != 37) flag("LEN", "length " length($0) ": " $0)
        d = substr($0, 1, 5); s = substr($0, 6, 7); tx = substr($0, 13, 6); tn = substr($0, 19, 6); rn = substr($0, 25, 6); co = substr($0, 31, 7)
        # the date sequence is followed independently of the other fields, so one malformed line cannot cascade
        if (d ~ /^[0-9][0-9][0-9][0-9][0-9]$/) {
          yy = substr(d, 1, 2) + 0; doy = substr(d, 3, 3) + 0; yr = (yy >= 50 ? 1900 : 2000) + yy
          if (first == "") first = d
          else if (yr != ey || doy != ed) flag("DATE", "got " d " expected " sprintf("%02d%03d", ey % 100, ed))
          ey = yr; ed = doy + 1; if (ed > (leap(yr) ? 366 : 365)) { ey = yr + 1; ed = 1 }
          last = d
        } else flag("FLD", $0)
        if (!(num(s) && num(tx) && num(tn) && num(rn) && num(co))) flag("FLD", $0)
        else {
          r = rn + 0; if (r < 0) { neg++; sneg += r; if (r < minr) minr = r; if (r <= -90) miss++; flag("RAINNEG", $0) }
          if (s + 0 <= 0) flag("SRAD0", $0)
          if (tn + 0 > tx + 0) flag("TXN", $0)
          if (tx + 0 > 60 || tx + 0 < -30 || tn + 0 < -40 || s + 0 > 45 || r > 1000) flag("RNG", $0)
          c = co + 0; if (c < 150 || c > 1500) flag("CO2RNG", $0)
        } }
      END { printf "F|%s|%d|%s|%s|%s|%d|%d|%.1f|%.1f\n", nm, days, first, last, (codes ? codes : "-"), neg, miss, minr, sneg
            for (c in ex) printf "EX|%s|%s|%s\n", c, nm, ex[c] }' "$f"
  done
}
export -f scan_files
for s in "${SL[@]}"; do
  d="$LINKS/$s/$REAL"; [[ -d "$d" ]] || { echo "ERROR: missing $d"; continue; }
  echo "=================== $s / $REAL${W5:+   (header reference: $W5)}"
  T=$(mktemp)
  find -L "$d" -maxdepth 1 -iname '*.WTH' | sort | xargs -P "$JOBS" -n 40 bash -c 'scan_files "$@"' _ > "$T"
  awk -F'|' '
    $1 == "F" { nf++; days += $3; per[$4 " to " $5 ", " $3 " days"]++; neg += $7; miss += $8; if ($9 < minr) minr = $9; sneg += $10
                if ($6 == "-") clean++; else { n = split($6, parts, ","); for (i = 1; i <= n; i++) cnt[parts[i]]++ } }
    $1 == "EX" { if (!($2 in exs)) { exs[$2] = $3 "  line " $4 ": " $5 "|" $6 } }
    END { printf "files scanned: %d | files with NO issue: %d | files with issues: %d\n", nf, clean, nf - clean
          print "periods found (first date to last date):"; for (p in per) printf "   %6d files  %s\n", per[p], p
          if (length(cnt)) { print "issues (number of files, one example each):"
            for (c in cnt) { split(exs[c], e, "|"); printf "   %-8s %6d files   %s\n", c, cnt[c], e[1] (e[2] != "" ? "|" e[2] : "") } }
          else print "no format or value issue found"
          printf "negative rain: %d days of %d (%.2f%%), %d of them -99 style | most negative %.1f mm | sum %.0f mm\n", neg, days, (days ? 100 * neg / days : 0), miss, minr, sneg }' "$T"
  rm -f "$T"
done
