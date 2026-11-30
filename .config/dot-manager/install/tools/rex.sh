#!/bin/env bash

source "$DOT_MANAGER_DIR/helper.sh"

REX_DOTFILES_APP_DIR="$HOME/.config/rex/windows"

# Ask a yes/no question; true only on "y".
__rex_confirm() {
	local answer
	read -r -p "$1 [y/N] " answer
	[ "$answer" = "y" ]
}

# Write %AppData%\rex\init.lua so the Windows Rex server loads the config kept in WSL.
__rex_write_stub() {
	local windows_home="$1"
	local detected_distro
	detected_distro=$(wslpath -w / | cut -d '\' -f 4)

	local distro
	read -r -e -p "WSL distro name: " -i "$detected_distro" distro
	if [ -z "$distro" ]; then
		log "error" "No distro name given."
		return 1
	fi

	local stub="$windows_home/AppData/Roaming/rex/init.lua"
	local wsl_config="\\\\wsl.localhost\\$distro${HOME//\//\\}\\.config\\rex\\init.lua"
	echo "Write $stub"
	printf 'loading %s\n' "$wsl_config"
	if ! __rex_confirm "Continue?"; then
		log "info" "Skipped the init.lua stub."
		return 0
	fi

	mkdir -p "$(dirname "$stub")" || return 1
	cat >"$stub" <<EOF
-- Shared Rex config lives in WSL.
dofile([[$wsl_config]])
EOF
	log "success" "Wrote $stub"
}

# Copy the Windows app's settings (config.ini, palettes) between the PC and the dotfiles.
__rex_sync_app_settings() {
	local app_dir="$1/AppData/Local/Superlogical/Rex"
	if [ ! -d "$app_dir" ]; then
		log "error" "$app_dir not found. Is Rex for Windows installed?"
		return 1
	fi

	echo "Windows app settings (config.ini, palettes) in $app_dir:"
	echo "  i) install from the dotfiles (quit Rex first, it rewrites config.ini on exit)"
	echo "  s) save into the dotfiles ($REX_DOTFILES_APP_DIR)"
	echo "  n) nothing"
	local choice
	read -r -p "Choice [i/s/N] " choice

	case "$choice" in
	"i")
		if [ ! -f "$REX_DOTFILES_APP_DIR/config.ini" ]; then
			log "error" "$REX_DOTFILES_APP_DIR/config.ini not found. Save it from a PC first."
			return 1
		fi
		cp "$app_dir/config.ini" "$app_dir/config.ini.bak" || return 1
		cp "$REX_DOTFILES_APP_DIR/config.ini" "$app_dir/config.ini" || return 1
		mkdir -p "$app_dir/palettes" || return 1
		cp "$REX_DOTFILES_APP_DIR"/palettes/*.ini "$app_dir/palettes/" || return 1
		log "success" "Installed app settings (previous config.ini kept as config.ini.bak)"
		;;
	"s")
		mkdir -p "$REX_DOTFILES_APP_DIR/palettes" || return 1
		cp "$app_dir/config.ini" "$REX_DOTFILES_APP_DIR/config.ini" || return 1
		cp "$app_dir"/palettes/*.ini "$REX_DOTFILES_APP_DIR/palettes/" || return 1
		log "success" "Saved app settings to $REX_DOTFILES_APP_DIR (commit them with dot)"
		;;
	*) log "info" "Skipped the app settings." ;;
	esac
}

use_tool_rex() {
	local users_dir
	users_dir=$(wslpath -u 'C:\Users') || return 1

	echo "Windows profiles in $users_dir:"
	ls -1 "$users_dir"

	local windows_user
	read -r -e -p "Windows user: " windows_user
	local windows_home="$users_dir/$windows_user"
	if [ -z "$windows_user" ] || [ ! -d "$windows_home/AppData" ]; then
		log "error" "$windows_home/AppData not found."
		return 1
	fi

	__rex_write_stub "$windows_home" || return 1
	__rex_sync_app_settings "$windows_home"
}

use_tool_rex "$@"
