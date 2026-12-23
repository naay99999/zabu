#!/bin/bash
# Prints the path of the GPU shaders for the MLX version in Package.swift, downloading them the first time.
set -euo pipefail
cd "$(dirname "$0")/.."

wheel=https://files.pythonhosted.org/packages/28/1a/7c90ef75e831b9cc8ce01b8461d04b05ce9579318c77723131e1097ddfc6/mlx_metal-0.32.5-py3-none-macosx_15_0_arm64.whl
wheel_sha=4d1803083d1d04092ebb0fdbc1e204bbc6c4c1ddce3732a2409b33ff3b04e26c
sha=e7dc3cbe97a092265b2ec78f9e19adf5bd6810c5435b8c45260c074fdbac45f4
file=build/cache/mlx-0.32.5.metallib

check() { echo "$2  $1" | shasum -a 256 --check --status; }

if ! { [ -f "$file" ] && check "$file" "$sha"; }; then
  mkdir -p build/cache
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  curl --fail --silent --show-error --location -o "$work/mlx.whl" "$wheel"
  check "$work/mlx.whl" "$wheel_sha" || { echo "error: the MLX download is damaged" >&2; exit 1; }
  unzip -q -j "$work/mlx.whl" mlx/lib/mlx.metallib -d "$work"
  check "$work/mlx.metallib" "$sha" || { echo "error: the MLX shaders are not the expected ones" >&2; exit 1; }
  mv "$work/mlx.metallib" "$file"
fi
echo "$file"
