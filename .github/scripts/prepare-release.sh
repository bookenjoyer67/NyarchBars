#!/usr/bin/env bash
# Validate a release tag, extract its changelog section, stamp the build, and
# create packager metadata that uses that section as the release notes.
set -euo pipefail

version="${1:-}"
if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    echo "Release tags must be plain major.minor.patch without a 'v' prefix, got: '$version'" >&2
    exit 1
fi

if [[ -n "${GITHUB_REF_NAME:-}" && "$GITHUB_REF_NAME" != "$version" ]]; then
    echo "Version '$version' does not match ref '$GITHUB_REF_NAME'" >&2
    exit 1
fi

cd "$(git rev-parse --show-toplevel)"

tag_ref="refs/tags/$version"
if ! git rev-parse -q --verify "$tag_ref" >/dev/null; then
    echo "Missing tag '$version'" >&2
    exit 1
fi
if [[ "$(git cat-file -t "$tag_ref")" != "tag" ]]; then
    echo "Tag '$version' must be annotated (git tag -a $version -m \"...\")" >&2
    exit 1
fi

tag_commit="$(git rev-parse --verify "$tag_ref^{commit}")"
git fetch --no-tags --quiet origin "+refs/heads/main:refs/remotes/origin/main"
if ! git merge-base --is-ancestor "$tag_commit" refs/remotes/origin/main; then
    echo "Tag '$version' ($tag_commit) is not reachable from origin/main; refusing to publish" >&2
    exit 1
fi

heading="## $version"
heading_count="$(grep -Fxc -- "$heading" CHANGELOG.md || true)"
if [[ "$heading_count" -ne 1 ]]; then
    echo "CHANGELOG.md must contain exactly one '$heading' section (found $heading_count)" >&2
    exit 1
fi

notes_tmp="$(mktemp)"
trap 'rm -f "$notes_tmp"' EXIT
awk -v heading="$heading" '
    $0 == heading { capture = 1; next }
    capture && /^## / { exit }
    capture { print }
' CHANGELOG.md | sed '/./,$!d' > "$notes_tmp"

if ! grep -q '[^[:space:]]' "$notes_tmp"; then
    echo "The '$heading' section in CHANGELOG.md is empty" >&2
    exit 1
fi

{
    printf '# NyarchBars %s\n\n' "$version"
    cat "$notes_tmp"
} > .release-notes.md

add_notes=1
add_meta=1
if grep -Eq '^[[:space:]]+-[[:space:]]+\.release-notes\.md[[:space:]]*$' .pkgmeta; then
    add_notes=0
fi
if grep -Eq '^[[:space:]]+-[[:space:]]+\.release-pkgmeta\.yaml[[:space:]]*$' .pkgmeta; then
    add_meta=0
fi

awk -v add_notes="$add_notes" -v add_meta="$add_meta" '
    function add_missing() {
        if (add_notes) print "  - .release-notes.md"
        if (add_meta) print "  - .release-pkgmeta.yaml"
        add_notes = 0
        add_meta = 0
    }
    /^ignore:/ { in_ignore = 1; print; next }
    in_ignore && /^[[:space:]]+-[[:space:]]/ { print; next }
    {
        if (in_ignore) {
            add_missing()
            in_ignore = 0
        }
        print
    }
    END {
        if (in_ignore) add_missing()
    }
' .pkgmeta > .release-pkgmeta.yaml

cat >> .release-pkgmeta.yaml <<'YAML'

manual-changelog:
  filename: .release-notes.md
  markup-type: markdown
changelog-title: NyarchBars
YAML

bash .github/scripts/stamp-version.sh "$version"
echo "Prepared release notes and packager metadata for NyarchBars ${version}"
