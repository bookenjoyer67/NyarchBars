#!/usr/bin/env bash
# Write a release version into the TOC and the pack runtime version.
set -euo pipefail

version="${1:-}"
if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    echo "Version must be a plain major.minor.patch tag without a 'v' prefix, got: '$version'" >&2
    exit 1
fi

cd "$(git rev-parse --show-toplevel)"

if [[ "$(grep -c '^## Version:' NyarchBars.toc)" -ne 1 ]]; then
    echo "Expected exactly one '## Version:' line in NyarchBars.toc" >&2
    exit 1
fi
if [[ "$(grep -c '^pack\.VERSION = ' EUI.lua)" -ne 1 ]]; then
    echo "Expected exactly one 'pack.VERSION =' assignment in EUI.lua" >&2
    exit 1
fi

sed -i -E "s/^## Version:.*/## Version: ${version}/" NyarchBars.toc
sed -i -E "s/^pack\.VERSION = .*/pack.VERSION = \"${version}\"/" EUI.lua

grep -qx "## Version: ${version}" NyarchBars.toc
grep -qx "pack.VERSION = \"${version}\"" EUI.lua
echo "Stamped NyarchBars ${version} into NyarchBars.toc and EUI.lua"
