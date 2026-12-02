#!/usr/bin/env bash
# Symlink every skill under ~/.agents/skills (any depth, following symlinks) flat into ~/.claude/skills.
# A "skill" is any directory containing a SKILL.md.
# First, when the work repo exists, sync its enp-casquette-* skills into the
# personal casquette repo as casquette-*, and link new ones into SRC.
#
# Usage: link-skills.sh [-n]   (-n = dry run)
# Override paths with SRC=... DST=... CASQUETTE_FROM=... CASQUETTE_TO=... env vars.

set -euo pipefail

SRC="${SRC:-$HOME/.agents/skills}"
DST="${DST:-$HOME/.claude/skills}"
CASQUETTE_FROM="${CASQUETTE_FROM:-$HOME/dev/enp-casquette-main}"
CASQUETTE_TO="${CASQUETTE_TO:-$HOME/dev/casquette}"
# Michelin-only: points uv and pip at the company Artifactory.
CASQUETTE_SKIP="enp-casquette-python-artifactory"
DRY=0
[[ "${1:-}" == "-n" ]] && DRY=1

run() { if ((DRY)); then echo "  [dry] $*"; else "$@"; fi; }

sync_casquette() {
    local src name plugin dst link

    [[ -d "$CASQUETTE_TO" ]] || {
        echo "No personal casquette repo: $CASQUETTE_TO" >&2
        exit 1
    }

    for src in "$CASQUETTE_FROM"/plugins/*/skills/*/; do
        src=${src%/}
        name=$(basename "$src")
        [[ " $CASQUETTE_SKIP " == *" $name "* ]] && continue

        plugin=$(basename "$(dirname "$(dirname "$src")")")
        dst="$CASQUETTE_TO/plugins/${plugin#enp-}/skills/${name/#enp-casquette-/casquette-}"
        echo "Syncing $name -> ${dst#"$CASQUETTE_TO"/}"
        run mkdir -p "$dst"
        run rsync -a --delete "$src/" "$dst/"
        run find "$dst" -type f -exec perl -pi -e 's/enp-casquette-/casquette-/g' {} +

        link="$SRC/$(basename "$dst")"
        [[ -e "$link" || -L "$link" ]] || run ln -s "$dst" "$link"
    done
}

[[ -d "$SRC" ]] || {
    echo "No source dir: $SRC" >&2
    exit 1
}

if [[ -d "$CASQUETTE_FROM" ]]; then
    sync_casquette
else
    echo "No work repo at $CASQUETTE_FROM: skipping casquette sync"
fi

# If DST is itself a symlink (e.g. to SRC), replace it with a real dir.
if [[ -L "$DST" ]]; then
    echo "Replacing symlinked $DST with a real directory"
    run rm "$DST"
fi
run mkdir -p "$DST"

# Drop stale links we created earlier (pointing into SRC but now broken).
if [[ -d "$DST" ]]; then
    for l in "$DST"/*; do
        [[ -L "$l" ]] || continue
        target=$(readlink "$l")
        if [[ "$target" == "$SRC"/* && ! -e "$l" ]]; then
            echo "Removing stale link: $(basename "$l")"
            run rm "$l"
        fi
    done
fi

linked=0 skipped=0
seen=$'\n' # newline-separated names (no assoc arrays: macOS ships bash 3.2)

while IFS= read -r -d '' skillmd; do
    dir=$(dirname "$skillmd")
    rel=${dir#"$SRC"/}
    name=$(basename "$dir")

    # Leaf name collides with another skill in this run? use the full path, dashed.
    if [[ "$seen" == *$'\n'"$name"$'\n'* ]]; then
        name=${rel//\//-}
    fi
    seen+="$name"$'\n'

    link="$DST/$name"

    if [[ -L "$link" ]]; then
        if [[ "$(readlink "$link")" == "$dir" ]]; then
            continue # already correct
        fi
        echo "Relinking $name -> $rel"
        run ln -sfn "$dir" "$link"
    elif [[ -e "$link" ]]; then
        echo "SKIP $name: a real file/dir already exists at $link" >&2
        ((skipped++)) || true
        continue
    else
        echo "Linking $name -> $rel"
        run ln -s "$dir" "$link"
    fi
    ((linked++)) || true
done < <(find -L "$SRC/" -name SKILL.md -type f -print0 | sort -z)

echo "Done: $linked linked/updated, $skipped skipped. Restart Claude Code to pick them up."
