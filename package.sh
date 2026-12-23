#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

VERSION=$(sed -n 's/^## Version: //p' NyarchBars.toc | tr -d '\r')
OUT="dist/NyarchBars-${VERSION}.zip"

bash tests/run-all.sh

mkdir -p dist
rm -f "$OUT"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/NyarchBars"
cp -r PomAnchor FullHealthFade ManaRegenFCT EUI.lua NyarchBars.toc README.md CHANGELOG.md LICENSE CREDITS.md "$STAGE/NyarchBars/"
(cd "$STAGE" && zip -qr "$OLDPWD/$OUT" NyarchBars -x '*.DS_Store' '*.git*')

echo "$OUT"
unzip -l "$OUT" | tail -n +4 | head -40
