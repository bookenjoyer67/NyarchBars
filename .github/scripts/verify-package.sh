#!/usr/bin/env bash
# Verify that a packaged NyarchBars zip is complete and contains no dev files.
# Usage: verify-package.sh <zip> [expected-version]
set -euo pipefail

zipfile="${1:-}"
expected_version="${2:-}"
if [[ -z "$zipfile" || ! -f "$zipfile" ]]; then
    echo "Usage: $0 <zip> [expected-version]" >&2
    exit 1
fi

entries="$(unzip -Z1 "$zipfile")"

if grep -Eq '(^/|(^|/)\.\.(/|$))' <<< "$entries"; then
    echo "Package contains an absolute or parent-relative path" >&2
    exit 1
fi

top_levels="$(awk -F/ 'NF { print $1 }' <<< "$entries" | sort -u)"
if [[ "$top_levels" != "NyarchBars" ]]; then
    echo "Package must contain a single top-level NyarchBars/ directory, got:" >&2
    printf '%s\n' "$top_levels" >&2
    exit 1
fi

for required in NyarchBars/NyarchBars.toc NyarchBars/EUI.lua NyarchBars/PomAnchor/Core.lua NyarchBars/FullHealthFade/Core.lua NyarchBars/ManaRegenFCT/Core.lua; do
    if ! grep -Fxq "$required" <<< "$entries"; then
        echo "Package is missing required file: $required" >&2
        exit 1
    fi
done

forbidden='(^|/)\.git(/|$)|(^|/)\.github(/|$)|^NyarchBars/(tests|dist|\.release)(/|$)|^NyarchBars/(\.pkgmeta|\.gitignore|install\.sh|package\.sh|release\.sh|\.release-notes\.md|\.release-pkgmeta\.yaml)$'
if grep -Eq "$forbidden" <<< "$entries"; then
    echo "Package contains files that must not ship:" >&2
    grep -E "$forbidden" <<< "$entries" >&2
    exit 1
fi

toc="$(unzip -p "$zipfile" NyarchBars/NyarchBars.toc | tr -d '\r')"

toc_files=()
while IFS= read -r line; do
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    if [[ "$line" == *" "* || "$line" == *$'\t'* ]]; then
        echo "Unsupported TOC entry with inline arguments: $line" >&2
        exit 1
    fi
    toc_files+=("$line")
    if ! grep -Fxq "NyarchBars/$line" <<< "$entries"; then
        echo "TOC lists a file missing from the package: $line" >&2
        exit 1
    fi
done <<< "$toc"

toc_lua="$(printf '%s\n' "${toc_files[@]}" | grep '\.lua$' | sort)"
zip_lua="$(grep '^NyarchBars/.*\.lua$' <<< "$entries" | sed 's#^NyarchBars/##' | sort)"
if [[ "$toc_lua" != "$zip_lua" ]]; then
    echo "Packaged Lua files and TOC entries do not match" >&2
    diff -u <(printf '%s\n' "$toc_lua") <(printf '%s\n' "$zip_lua") >&2 || true
    exit 1
fi

toc_version="$(sed -n -E 's/^## Version:[[:space:]]*//p' <<< "$toc")"
core_version="$(unzip -p "$zipfile" NyarchBars/EUI.lua | tr -d '\r' | sed -n -E 's/^pack\.VERSION = "([^"]+)"$/\1/p')"
if [[ -z "$toc_version" || "$toc_version" != "$core_version" ]]; then
    echo "Version mismatch in package: TOC='$toc_version', EUI.lua='$core_version'" >&2
    exit 1
fi
if [[ -n "$expected_version" && "$toc_version" != "$expected_version" ]]; then
    echo "Packaged version '$toc_version' does not match expected '$expected_version'" >&2
    exit 1
fi

cf_project="$(sed -n -E 's/^## X-Curse-Project-ID:[[:space:]]*//p' <<< "$toc")"
if [[ "$cf_project" != "1896112" ]]; then
    echo "Unexpected CurseForge project ID in TOC: '$cf_project' (expected 1896112)" >&2
    exit 1
fi

echo "Verified $zipfile: NyarchBars ${toc_version}, ${#toc_files[@]} TOC entries, CurseForge project ${cf_project}"
