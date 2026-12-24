#!/bin/bash
# Speaks scripts/edge/sentences.txt with the system's Thai voice, for tuning. usage: speak.sh OUTDIR
set -euo pipefail
out="$1"; mkdir -p "$out"; i=0
while IFS= read -r line; do
  i=$((i + 1)); spoken=$(printf '%s' "$line" | sed -E 's/ ?\{[^=}]*=([^}]*)\} ?/\1/g')
  for rate in 150 190 230; do
    say -v Kanya -r "$rate" --file-format=WAVE --data-format=LEI16@16000 -o "$out/$(printf '%02d' $i)-$rate.wav" "$spoken"
  done
done < "$(dirname "$0")/sentences.txt"
