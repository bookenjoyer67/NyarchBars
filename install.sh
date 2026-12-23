#!/usr/bin/env bash
# Install NyarchBars into the WoW Forever client, backing up legacy standalone addons,
# and merge existing legacy SavedVariables into NyarchBars.lua when possible.
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
default_root="/home/computing/Games/battlenet/pfx/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns"
root="${WOW_FOREVER_ADDONS:-$default_root}"
mode="copy"
if [[ "${1:-}" == "--link" ]]; then
    mode="link"
fi

if [[ ! -d "$root" ]]; then
    echo "AddOns directory not found: $root" >&2
    echo "Set WOW_FOREVER_ADDONS to the _forever_/Interface/AddOns path." >&2
    exit 1
fi

backup_legacy() {
    local legacy=()
    local d
    for d in PomAnchor PomAnchorRaid PomAnchorPriest FullHealthFade ManaRegenFCT; do
        if [[ -e "$root/$d" || -L "$root/$d" ]]; then
            legacy+=("$d")
        fi
    done
    if [[ ${#legacy[@]} -eq 0 ]]; then
        return 0
    fi
    local backup_dir
    backup_dir="$(dirname "$root")/NyarchBars-legacy-backup-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$backup_dir"
    for d in "${legacy[@]}"; do
        mv "$root/$d" "$backup_dir/$d"
        echo "Backed up legacy addon: $d -> $backup_dir/$d"
    done
}

migrate_savedvars() {
    local interface_dir wow_dir wtf account sv
    interface_dir="$(dirname "$root")"
    wow_dir="$(dirname "$interface_dir")"
    wtf="$wow_dir/WTF/Account"
    if [[ ! -d "$wtf" ]]; then
        echo "No WTF/Account directory found at $wtf; skipping SavedVariables migration."
        return 0
    fi
    for account in "$wtf"/*; do
        [[ -d "$account" ]] || continue
        sv="$account/SavedVariables"
        [[ -d "$sv" ]] || continue
        if [[ -f "$sv/NyarchBars.lua" ]]; then
            echo "SavedVariables already exist for $(basename "$account"); skipping migration."
            continue
        fi
        local files=()
        local f
        for f in PomAnchor.lua FullHealthFade.lua ManaRegenFCT.lua; do
            if [[ -f "$sv/$f" ]]; then
                files+=("$sv/$f")
            fi
        done
        if [[ ${#files[@]} -eq 0 ]]; then
            continue
        fi
        {
            echo "-- NyarchBars saved variables migrated from legacy addons"
            for f in "${files[@]}"; do
                echo
                cat "$f"
                echo
            done
        } > "$sv/NyarchBars.lua"
        echo "Migrated SavedVariables for $(basename "$account") -> $sv/NyarchBars.lua"
    done
}

backup_legacy
migrate_savedvars

dst="$root/NyarchBars"
if [[ "$mode" == "link" ]]; then
    rm -rf "$dst"
    ln -s "$src" "$dst"
    echo "Linked $dst -> $src"
else
    rm -rf "$dst"
    mkdir -p "$dst"
    rsync -a \
        --exclude=.git \
        --exclude=.github \
        --exclude=.gitignore \
        --exclude=tests \
        --exclude=dist \
        --exclude=install.sh \
        --exclude=package.sh \
        "$src/" "$dst/"
    echo "Installed to $dst"
fi

echo "Close the game fully (not just /reload) if it is running, then start it and open the EllesmereUI panel to see the NyarchBars section."
