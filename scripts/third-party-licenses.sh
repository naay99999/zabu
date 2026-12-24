#!/bin/bash
# Writes Licenses/THIRD-PARTY.txt: the licence of everything that is compiled into the app or copied into it.
# Run it after changing a package, with the packages already fetched by `swift build`.
set -euo pipefail
cd "$(dirname "$0")/.."

out=Licenses/THIRD-PARTY.txt
draft=$(mktemp)
trap 'rm -f "$draft"' EXIT

# add <name and version> <link> <folder>
add() {
  local texts=() file
  for file in "$3"/LICENSE* "$3"/NOTICE* "$3"/ACKNOWLEDGMENTS*; do [ -f "$file" ] && texts+=("$file"); done
  case "${texts[*]:-}" in *LICENSE*) ;; *) echo "error: no licence found for $1" >&2; exit 1 ;; esac
  printf '%s\n%s\n%s\n\n' "================================================================" "$1" "$2" >> "$draft"
  for file in "${texts[@]}"; do cat "$file" >> "$draft"; printf '\n\n' >> "$draft"; done
}

echo "Zabu contains the software below. Zabu's own licence is in LICENSE.
The models are named in the about window." > "$draft"
echo >> "$draft"

pins=$(plutil -convert json -o - Package.resolved | /usr/bin/python3 -c '
import json, sys
for pin in json.load(sys.stdin)["pins"]:
    print(pin["identity"], pin["state"]["version"], pin["location"])')
while read -r name version link; do
  # Only runs while building.
  [ "$name" = swift-syntax ] && continue
  folder=.build/checkouts/$(basename "$link" .git)
  add "$name $version" "$link" "$folder"
done <<<"$pins"

mlx=.build/checkouts/mlx-swift/Source/Cmlx
add "MLX (inside mlx-swift)" https://github.com/ml-explore/mlx "$mlx/mlx"
# Its licence is the comment at the top of the file.
fft=$(mktemp -d)
sed -n '1,/\*\//p' "$mlx/mlx/mlx/3rdparty/pocketfft.h" > "$fft/LICENSE"
grep -q "Redistribution and use" "$fft/LICENSE" || { echo "error: no licence found for pocketfft" >&2; exit 1; }
add "pocketfft (inside mlx-swift)" https://gitlab.mpcdf.mpg.de/mtr/pocketfft "$fft"
rm -r "$fft"
add "MLX C (inside mlx-swift)" https://github.com/ml-explore/mlx-c "$mlx/mlx-c"
add "fmt (inside mlx-swift)" https://github.com/fmtlib/fmt "$mlx/fmt"
add "JSON for Modern C++ (inside mlx-swift)" https://github.com/nlohmann/json "$mlx/json"
add "metal-cpp (inside mlx-swift)" https://developer.apple.com/metal/cpp/ "$mlx/metal-cpp"
shaders=$(sed -n 's/^file=.*mlx-\(.*\)\.metallib$/\1/p' scripts/fetch-metallib.sh)
add "MLX shaders $shaders" https://pypi.org/project/mlx-metal/ "$mlx/mlx"

mv "$draft" "$out"
chmod 644 "$out"
echo "$out"
