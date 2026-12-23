#!/usr/bin/env bash
# Prepare, verify, tag, and publish a NyarchBars release.
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: ./release.sh <version> [--dry-run] [--notes-file <file>]

Publishes NyarchBars from a clean, up-to-date main branch.

Arguments:
  <version>            Plain major.minor.patch version without a "v" prefix.

Options:
  --dry-run            Run preflight checks and print the planned notes,
                       commit, tag, and workflows without changing anything.
  --notes-file <file>  Use Markdown notes from <file> instead of opening an
                       editor. The version heading is added automatically.
  -h, --help           Show this help.

The script commits release metadata, pushes main, waits for CI, pushes an
annotated tag, and watches the Release workflow. It stops before tagging if CI
fails.

Requires: git, gh (authenticated), Lua 5.1 (lua5.1), and a GitHub "release"
environment with a CF_API_TOKEN secret.
EOF
}

info() {
    printf '==> %s\n' "$*"
}

die() {
    printf 'error: %s\n' "$*" >&2
    exit 1
}

normalize_notes() {
    local input="$1" output="$2" version="$3"
    awk -v heading="## $version" '
        { sub(/\r$/, "") }
        /^[[:space:]]*<!-- release\.sh:.*-->[[:space:]]*$/ { next }
        {
            if (!started) {
                if ($0 ~ /^[[:space:]]*$/) next
                if (!skipped_heading && $0 == heading) {
                    skipped_heading = 1
                    next
                }
                started = 1
            }
            lines[++count] = $0
        }
        END {
            while (count > 0 && lines[count] ~ /^[[:space:]]*$/) count--
            if (count == 0) exit 3
            for (i = 1; i <= count; i++) print lines[i]
        }
    ' "$input" > "$output"
}

extract_section() {
    local version="$1" output="$2"
    awk -v heading="## $version" '
        $0 == heading { capture = 1; next }
        capture && /^## / { exit }
        capture { print }
    ' CHANGELOG.md | sed '/./,$!d' > "$output"
}

create_draft() {
    local version="$1" previous="$2" output="$3"
    {
        printf '## %s\n\n' "$version"
        printf '<!-- release.sh: Edit these release notes, save, and close the editor. -->\n'
        if [[ -n "$previous" ]]; then
            git log --no-merges --format='%s' "$previous..HEAD" | awk '
                /^Release [0-9]+\.[0-9]+\.[0-9]+$/ { next }
                /^[[:space:]]*$/ { next }
                { print "- " $0 }
            '
        fi
    } > "$output"

    if ! grep -Eq '^- .+' "$output"; then
        printf -- '- Describe the changes in this release.\n' >> "$output"
    fi
}

open_editor() {
    local file="$1"
    if [[ ! -t 0 || ! -t 1 ]]; then
        die "No terminal is available for the release-notes editor; use --notes-file."
    fi

    local editor="${VISUAL:-${EDITOR:-}}"
    local -a editor_cmd=()
    if [[ -n "$editor" ]]; then
        read -r -a editor_cmd <<< "$editor"
        command -v "${editor_cmd[0]}" >/dev/null 2>&1 \
            || die "Editor not found: ${editor_cmd[0]} (check VISUAL and EDITOR)."
    else
        local candidate
        for candidate in nvim vim vi nano; do
            if command -v "$candidate" >/dev/null 2>&1; then
                editor_cmd=("$candidate")
                break
            fi
        done
        [[ ${#editor_cmd[@]} -gt 0 ]] \
            || die "No editor found. Set VISUAL or EDITOR (for example: EDITOR=nvim ./release.sh <version>)."
    fi

    info "Opening release notes in ${editor_cmd[0]}"
    "${editor_cmd[@]}" "$file" || die "Editor exited with an error; release aborted."
}

insert_changelog_section() {
    local version="$1" notes="$2"
    local section="$tmp_dir/section.md" updated="$tmp_dir/CHANGELOG.md"

    {
        printf '## %s\n\n' "$version"
        cat "$notes"
        printf '\n'
    } > "$section"

    if ! awk -v section="$section" '
        NR == 1 {
            if ($0 !~ /^# Changelog[[:space:]]*$/) exit 3
            print
            print ""
            while ((getline line < section) > 0) print line
            close(section)
            print ""
            skip_blanks = 1
            next
        }
        skip_blanks && /^[[:space:]]*$/ { next }
        {
            skip_blanks = 0
            print
        }
    ' CHANGELOG.md > "$updated"; then
        die "CHANGELOG.md must start with '# Changelog'."
    fi

    mv "$updated" CHANGELOG.md
}

wait_for_run() {
    local workflow="$1" sha="$2" label="$3"
    local run_id="" attempt url conclusion

    for attempt in $(seq 1 30); do
        run_id="$(gh run list --workflow "$workflow" --commit "$sha" --limit 1 \
            --json databaseId --jq '.[0].databaseId // empty' 2>/dev/null || true)"
        if [[ -n "$run_id" ]]; then
            break
        fi
        sleep 2
    done

    if [[ -z "$run_id" ]]; then
        printf 'error: timed out waiting for a %s run for commit %s\n' "$label" "$sha" >&2
        return 1
    fi

    url="$(gh run view "$run_id" --json url --jq '.url' 2>/dev/null || true)"
    info "$label run: ${url:-$run_id}"

    if ! gh run watch "$run_id" --compact --exit-status; then
        conclusion="$(gh run view "$run_id" --json conclusion --jq '.conclusion' 2>/dev/null || true)"
        printf 'error: %s failed (%s): %s\n' "$label" "${conclusion:-unknown}" "${url:-run $run_id}" >&2
        return 1
    fi

    conclusion="$(gh run view "$run_id" --json conclusion --jq '.conclusion' 2>/dev/null || true)"
    if [[ "$conclusion" != "success" ]]; then
        printf 'error: %s ended with %s: %s\n' "$label" "${conclusion:-unknown}" "${url:-run $run_id}" >&2
        return 1
    fi

    info "$label passed"
}

version=""
dry_run=0
notes_file=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run)
            dry_run=1
            shift
            ;;
        --notes-file)
            [[ $# -ge 2 ]] || die "--notes-file requires a path"
            notes_file="$2"
            shift 2
            ;;
        --notes-file=*)
            notes_file="${1#*=}"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            die "Unknown option: $1 (use --help)"
            ;;
        *)
            [[ -z "$version" ]] || die "Unexpected argument: $1"
            version="$1"
            shift
            ;;
    esac
done

[[ -n "$version" ]] || { usage >&2; exit 2; }
if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    die "Version must be a plain major.minor.patch without a 'v' prefix, got: '$version'"
fi

if [[ -n "$notes_file" ]]; then
    [[ -f "$notes_file" ]] || die "Release notes file not found: $notes_file"
    notes_file="$(cd "$(dirname "$notes_file")" && pwd)/$(basename "$notes_file")"
fi

for command in git gh awk sed grep lua5.1; do
    command -v "$command" >/dev/null 2>&1 || die "Required command not found: $command"
done

repo_root="$(git rev-parse --show-toplevel 2>/dev/null)" || die "Not inside a Git repository"
cd "$repo_root"

branch="$(git symbolic-ref --short HEAD 2>/dev/null || true)"
[[ "$branch" == "main" ]] || die "Releases must run from 'main' (currently '${branch:-detached HEAD}')."

dirty="$(git status --porcelain --untracked-files=normal)"
if [[ -n "$dirty" ]]; then
    printf '%s\n' "$dirty" >&2
    die "Working tree must be clean. Commit what should ship or stash WIP, then rerun."
fi

git fetch --tags --prune --quiet origin || die "Could not fetch from origin."

head_sha="$(git rev-parse HEAD)"
main_sha="$(git rev-parse --verify refs/remotes/origin/main 2>/dev/null)" \
    || die "Could not resolve origin/main."
[[ "$head_sha" == "$main_sha" ]] \
    || die "Local main ($head_sha) does not match origin/main ($main_sha). Push or pull first."

if git rev-parse -q --verify "refs/tags/$version" >/dev/null; then
    die "Tag '$version' already exists locally."
fi
remote_tag="$(git ls-remote --tags origin "refs/tags/$version")" \
    || die "Could not query tags on origin."
[[ -z "$remote_tag" ]] || die "Tag '$version' already exists on origin."

previous=""
while IFS= read -r tag; do
    if [[ "$tag" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
        previous="$tag"
        break
    fi
done < <(git tag --merged refs/remotes/origin/main --list --sort=-v:refname)

if [[ -n "$previous" ]]; then
    highest="$(printf '%s\n%s\n' "$previous" "$version" | sort -V | tail -n 1)"
    [[ "$highest" == "$version" && "$version" != "$previous" ]] \
        || die "Version $version must be newer than the latest release ($previous)."
fi

gh auth status >/dev/null 2>&1 || die "gh is not authenticated. Run 'gh auth login' first."
slug="$(gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null)" \
    || die "Could not determine the GitHub repository."
gh api "repos/$slug/environments/release" >/dev/null 2>&1 \
    || die "GitHub environment 'release' is missing in $slug."
if ! gh api "repos/$slug/environments/release/secrets" --jq '.secrets[].name' 2>/dev/null \
    | grep -Fxq 'CF_API_TOKEN'; then
    die "Secret CF_API_TOKEN is missing from the 'release' environment in $slug."
fi

tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/actionhouse-release.XXXXXX")"
trap 'rm -rf "$tmp_dir"' EXIT

section_count="$(grep -Fxc -- "## $version" CHANGELOG.md || true)"
if [[ "$section_count" -gt 1 ]]; then
    die "CHANGELOG.md contains more than one '## $version' heading."
fi

notes_out="$tmp_dir/notes.md"
if [[ "$section_count" -eq 1 ]]; then
    if [[ -n "$notes_file" ]]; then
        die "CHANGELOG.md already contains '## $version'; edit it directly or remove it before using --notes-file."
    fi
    extract_section "$version" "$notes_out"
    if ! grep -q '[^[:space:]]' "$notes_out"; then
        die "The '## $version' section in CHANGELOG.md is empty."
    fi
    info "Using the existing CHANGELOG.md section for $version"
else
    raw_notes="$notes_file"
    if [[ -z "$raw_notes" ]]; then
        raw_notes="$tmp_dir/draft.md"
        create_draft "$version" "$previous" "$raw_notes"
        if [[ "$dry_run" -eq 0 ]]; then
            open_editor "$raw_notes"
        fi
    fi

    if ! normalize_notes "$raw_notes" "$notes_out" "$version"; then
        die "Release notes are empty; release aborted."
    fi
    if grep -Eq '^## ' "$notes_out"; then
        die "Release notes must not contain level-2 headings; use ### for subsections."
    fi
fi

if [[ "$dry_run" -eq 1 ]]; then
    info "Dry run for NyarchBars $version (previous release: ${previous:-none})"
    printf '\nRelease notes:\n\n'
    sed 's/^/  /' "$notes_out"
    printf '\n'
    if [[ "$section_count" -eq 0 ]]; then
        info "Would add the section to CHANGELOG.md"
    else
        info "Would keep the existing CHANGELOG.md section"
    fi
    info "Would stamp $version into NyarchBars.toc and EUI.lua"
    info "Would commit any metadata changes as 'Release $version' and push main"
    info "Would wait for CI on the release commit"
    info "Would create and push annotated tag $version, then wait for Release"
    info "Dry run complete; nothing was changed."
    exit 0
fi

if [[ "$section_count" -eq 0 ]]; then
    insert_changelog_section "$version" "$notes_out"
    info "Added CHANGELOG.md section for $version"
fi

bash .github/scripts/stamp-version.sh "$version"

info "Running local tests for $version"
if ! bash tests/run-all.sh; then
    git checkout -- CHANGELOG.md NyarchBars.toc EUI.lua
    die "Tests failed; release aborted and release metadata was reverted."
fi

while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    path="${line:3}"
    case "$path" in
        CHANGELOG.md|NyarchBars.toc|EUI.lua) ;;
        *) die "Unexpected working-tree change after preparing release: $line" ;;
    esac
done < <(git status --porcelain --untracked-files=normal)

if [[ -n "$(git status --porcelain --untracked-files=normal)" ]]; then
    info "Release metadata changes:"
    git --no-pager diff --stat -- CHANGELOG.md NyarchBars.toc EUI.lua
    git add -- CHANGELOG.md NyarchBars.toc EUI.lua
    git commit -m "Release $version"
    info "Pushing main"
    git push origin main || die "Could not push main; the release commit exists locally but was not published."
else
    info "Release metadata is already committed; no new commit needed."
fi

sha="$(git rev-parse HEAD)"
info "Waiting for CI on $sha"
if ! wait_for_run ci.yml "$sha" "CI"; then
    cat >&2 <<EOF

error: CI failed; no tag was pushed.
Fix the issue, commit and push to main, then rerun:
  ./release.sh $version
EOF
    exit 1
fi

git fetch --no-tags --quiet origin
[[ "$(git rev-parse HEAD)" == "$(git rev-parse refs/remotes/origin/main)" ]] \
    || die "main moved while waiting for CI; refusing to tag. Rerun the script."
remote_tag="$(git ls-remote --tags origin "refs/tags/$version")" \
    || die "Could not query tags on origin."
[[ -z "$remote_tag" ]] || die "Tag '$version' appeared on origin while waiting; refusing to continue."

info "Creating and pushing annotated tag $version"
git tag -a "$version" -m "NyarchBars $version"
git push origin "refs/tags/$version" || die "Could not push tag $version; the tag exists locally."

info "Waiting for Release on tag $version"
if ! wait_for_run release.yml "$sha" "Release"; then
    cat >&2 <<EOF

error: Release failed after tag $version was pushed.
If CurseForge already accepted the file and only GitHub failed, rerun Release
with the skip_curseforge input. Do not rerun a normal release after both
uploads succeeded.
EOF
    exit 1
fi

release_url="$(gh release view "$version" --json url --jq '.url' 2>/dev/null || true)"
if [[ -z "$release_url" ]]; then
    release_url="https://github.com/$slug/releases/tag/$version"
fi
website="$(sed -n -E 's/^## X-Website:[[:space:]]*//p' NyarchBars.toc | head -n 1)"
curseforge_url="${website:+${website%/}/files}"

printf '\nReleased NyarchBars %s\n' "$version"
printf '  GitHub:      %s\n' "$release_url"
if [[ -n "$curseforge_url" ]]; then
    printf '  CurseForge:  %s\n' "$curseforge_url"
fi
