#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

for f in $(find . -name '*.lua' -not -path './dist/*' | sort); do
  luac5.1 -p "$f"
done

for scenario in priest nonpriest party raid40; do
  lua5.1 tests/pom_run.lua "$scenario"
done
lua5.1 tests/fhf_run.lua
lua5.1 tests/pack_run.lua

echo "All NyarchBars tests passed."
