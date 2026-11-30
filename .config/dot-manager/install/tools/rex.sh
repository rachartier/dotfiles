#!/bin/env bash

source "$DOT_MANAGER_DIR/helper.sh"

# Write %AppData%\rex\init.lua so the Windows Rex server loads the config kept in WSL.
use_tool_rex() {
	local users_dir
	users_dir=$(wslpath -u 'C:\Users') || return 1

	echo "Windows profiles in $users_dir:"
	ls -1 "$users_dir"

	local windows_user
	read -r -e -p "Windows user: " windows_user
	local roaming="$users_dir/$windows_user/AppData/Roaming"
	if [ -z "$windows_user" ] || [ ! -d "$roaming" ]; then
		log "error" "$roaming not found."
		return 1
	fi

	local detected_distro
	detected_distro=$(wslpath -w / | cut -d '\' -f 4)
	local distro
	read -r -e -p "WSL distro name: " -i "$detected_distro" distro
	if [ -z "$distro" ]; then
		log "error" "No distro name given."
		return 1
	fi

	local stub="$roaming/rex/init.lua"
	local wsl_config="\\\\wsl.localhost\\$distro${HOME//\//\\}\\.config\\rex\\init.lua"
	echo "Write $stub"
	printf 'loading %s\n' "$wsl_config"

	local answer
	read -r -p "Continue? [y/N] " answer
	if [ "$answer" != "y" ]; then
		log "info" "Cancelled."
		return 0
	fi

	mkdir -p "$(dirname "$stub")" || return 1
	cat >"$stub" <<EOF
-- Shared Rex config lives in WSL.
dofile([[$wsl_config]])
EOF

	log "success" "Wrote $stub"
}

use_tool_rex "$@"
