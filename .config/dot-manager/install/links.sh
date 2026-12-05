#!/bin/env bash

source "$DOT_MANAGER_DIR/helper.sh"

__has_program() {
	command -v "$1" >/dev/null || [ -x "$HOME/.local/bin/$1" ]
}

__make_link() {
	local link="$HOME/$1" target="$HOME/$2"

	if [ ! -e "$target" ]; then
		log "error" "~/$1: target ~/$2 is missing"
		return 1
	fi

	if [ -L "$link" ] && [ "$(readlink -f "$link")" = "$(readlink -f "$target")" ]; then
		return 0
	fi

	# A plain copy of the target is replaced; anything else might be edits worth keeping.
	if [ -e "$link" ] && [ ! -L "$link" ] && ! cmp -s "$link" "$target"; then
		log "error" "~/$1 differs from ~/$2, move it away first"
		return 1
	fi

	mkdir -p "$(dirname "$link")"
	ln -sfn "$target" "$link"
	log "success" "~/$1 -> ~/$2"
}

link_all() {
	local links_file="${1:-$DOT_MANAGER_DIR/links}"
	local link target program extra failed=0

	print_step "Linking files"

	while read -r link target program extra; do
		[[ -z "$link" || "$link" == \#* ]] && continue

		if [ -z "$target" ] || [ -n "$extra" ]; then
			log "error" "bad line in $links_file: $link $target $program $extra"
			failed=1
			continue
		fi

		if [ -n "$program" ] && ! __has_program "$program"; then
			log "info" "~/$link skipped: $program not installed"
			continue
		fi

		__make_link "$link" "$target" || failed=1
	done <"$links_file"

	return "$failed"
}

link_all "$@"
