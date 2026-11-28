#!/usr/bin/env bash
# fzf-pick a git project under ~/dev and open it as a tmux session.
set -uo pipefail

cache="${XDG_CACHE_HOME:-$HOME/.cache}/dev-projects.tsv"
refresh=""

for arg in "$@"; do
    case "$arg" in
        --refresh) refresh=1 ;;
        *) echo "usage: ${0##*/} [--refresh]" >&2; exit 64 ;;
    esac
done

# Repo date is the newest mtime of .git and .git/logs/HEAD: it tracks fetch and
# checkout as well as commit, but costs two processes instead of one git log per repo.
build_list() {
    fd -u -t d -H --prune '^\.git$' "$HOME/dev" -0 |
        awk 'BEGIN { RS = ORS = "\0" } { sub(/\/$/, ""); print; print $0 "/logs/HEAD" }' |
        # Repos without commits have no logs/HEAD; don't let pipefail discard the whole list.
        { xargs -0 stat -c '%y|%n' 2>/dev/null || true; } |
        awk -F'|' '{
            path = $2
            sub(/\/logs\/HEAD$/, "", path)
            sub(/\/\.git$/, "", path)
            stamp = substr($1, 1, 19)
            if (stamp > newest[path]) newest[path] = stamp
        }
        END {
            for (repo in newest) {
                name = repo
                sub(/.*\//, "", name)
                print newest[repo] "|" substr(newest[repo], 1, 10) "|" repo "|" name
            }
        }' |
        sort -t'|' -k1,1r |
        awk -F'|' '{ print $3 " :: \033[38;5;4m[" $2 "]\033[0m " $4 }'
}

pick() {
    fzf --ansi --with-nth 3,4,5 \
        --prompt="tmux session> " \
        --preview "eza --color=always --long --no-filesize --icons=always --no-time --no-user --no-permissions {1}"
}

open_session() {
    local project=$1 name=$2
    if ! tmux has-session -t "=$name" 2>/dev/null; then
        tmux new-session -ds "$name" -c "$project" -n "$name"
    fi
    if [ -n "${TMUX:-}" ]; then
        tmux switch-client -t "$name"
    else
        tmux attach -t "$name"
    fi
}

mkdir -p "$(dirname "$cache")"

if [ -n "$refresh" ] || [ ! -s "$cache" ]; then
    build_list >"$cache.$$"
    if [ ! -s "$cache.$$" ]; then
        rm -f "$cache.$$"
        echo "No projects found" >&2
        exit 1
    fi
    mv "$cache.$$" "$cache"
else
    # Refresh while fzf is open: the popup closing after the pick would SIGHUP it.
    (build_list >"$cache.$$" && mv "$cache.$$" "$cache" || rm -f "$cache.$$") >/dev/null 2>&1 &
fi

selection=$(pick <"$cache")
[ -z "$selection" ] && exit 2

project=${selection%% :: *}
name=$(basename "$project" | tr . _)

open_session "$project" "$name"
