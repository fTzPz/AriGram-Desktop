#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tree=${1:-upstream}
test -d "$tree"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cmake -S tests -B "$work" -DARIGRAM_CLIENT_TREE="$(realpath "$tree")" -DCMAKE_BUILD_TYPE=Release
cmake --build "$work" --config Release --parallel 2
ctest --test-dir "$work" -C Release --output-on-failure
