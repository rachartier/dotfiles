#!/bin/env bash

source "$DOT_MANAGER_DIR/helper.sh"

install_casquette() {
	print_step "Installing casquette skills"

	local repo="$HOME/dev/casquette"
	local skills_dir="$HOME/.agents/skills"

	if [ -d "$repo/.git" ]; then
		if ! git -C "$repo" pull --quiet >>"$DOT_MANAGER_LOG" 2>&1; then
			log "error" "casquette update failed"
			return 1
		fi
	else
		local url="https://github.com/rachartier/casquette.git"
		[ "$GIT_CLONE_METHOD" = "ssh" ] && url="git@github.com:rachartier/casquette.git"

		if ! git clone --quiet "$url" "$repo" >>"$DOT_MANAGER_LOG" 2>&1; then
			log "error" "casquette clone failed"
			return 1
		fi
	fi

	mkdir -p "$skills_dir"

	# Drops the old single link to the pre-plugins skills/ folder and links to skills removed upstream.
	local link
	for link in "$skills_dir"/casquette*; do
		[ -L "$link" ] && [ ! -e "$link" ] && rm "$link"
	done

	local skill name count=0
	for skill in "$repo"/plugins/*/skills/*/; do
		skill="${skill%/}"
		name=$(basename "$skill")
		link="$skills_dir/$name"

		if [ -e "$link" ] && [ ! -L "$link" ]; then
			log "error" "$link is not a symlink, move it away first"
			return 1
		fi

		ln -sfn "$skill" "$link"
		count=$((count + 1))
	done

	if [ "$count" -eq 0 ]; then
		log "error" "no skills found in $repo/plugins/*/skills/"
		return 1
	fi

	log "success" "$count casquette skills linked in $skills_dir"
}

install_casquette "$@"
