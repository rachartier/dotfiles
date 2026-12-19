#!/bin/env bash

DOT_MANAGER_DIR="${DOT_MANAGER_DIR:-$HOME/.config/dot-manager}"
DOT_MANAGER_CACHE_DIR="${DOT_MANAGER_CACHE_DIR:-$HOME/.cache/dot-manager}"
source "$DOT_MANAGER_DIR/helper.sh"

REX_DOTFILES_APP_DIR="$HOME/.config/rex/windows"
REX_ANSWERS_FILE="$DOT_MANAGER_CACHE_DIR/rex-answers"
REX_WINDOWS_CLI_CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/rex/windows-rex"

# Print the answer saved for $1 by an earlier run, or nothing.
__rex_recall() {
	[ -f "$REX_ANSWERS_FILE" ] && sed -n "s/^$1=//p" "$REX_ANSWERS_FILE"
	return 0
}

# Save $2 as the answer for $1, replacing the one saved before.
__rex_remember() {
	local others
	mkdir -p "$DOT_MANAGER_CACHE_DIR"
	others=$(grep -v "^$1=" "$REX_ANSWERS_FILE" 2>/dev/null)
	printf '%s\n%s=%s\n' "$others" "$1" "$2" | sed '/^$/d' >"$REX_ANSWERS_FILE"
}

__rex_usage() {
	cat <<EOF
Usage: rex.sh [--save | --install] [--dry-run] [--user <name>]

Sync Windows Rex app settings (config.ini, palettes/*.ini) with
$REX_DOTFILES_APP_DIR.

Without --save or --install, runs interactively (also writes the
%AppData%\rex\init.lua stub).

Options:
  --save          Copy Windows app settings into the dotfiles
  --install       Copy dotfiles settings to Windows (quit Rex first)
  --dry-run       Show planned copies without modifying files
  --user <name>   Windows profile name under C:\Users
  -h, --help      Show this help
EOF
}

# Resolve the Windows username from saved answers or cached windows-rex path.
__rex_detect_windows_user() {
	local user
	user=$(__rex_recall windows_user)
	if [ -n "$user" ]; then
		echo "$user"
		return 0
	fi

	if [ -r "$REX_WINDOWS_CLI_CACHE" ]; then
		local cached_path
		cached_path=$(<"$REX_WINDOWS_CLI_CACHE")
		user=$(sed -n 's|^.*/Users/\([^/]*\)/AppData/.*$|\1|p' <<<"$cached_path")
		if [ -n "$user" ]; then
			echo "$user"
			return 0
		fi
	fi

	return 1
}

# Copy config.ini and palettes/*.ini from Windows into the dotfiles.
__rex_save_settings() {
	local app_dir="$1"
	local dry_run="${2:-0}"

	if [ ! -f "$app_dir/config.ini" ]; then
		log "error" "$app_dir/config.ini not found."
		return 1
	fi

	local palettes=()
	shopt -s nullglob
	palettes=("$app_dir"/palettes/*.ini)
	shopt -u nullglob

	if [ "$dry_run" = "1" ]; then
		log "info" "[dry-run] copy $app_dir/config.ini -> $REX_DOTFILES_APP_DIR/config.ini"
		local palette
		for palette in "${palettes[@]}"; do
			log "info" "[dry-run] copy $palette -> $REX_DOTFILES_APP_DIR/palettes/$(basename "$palette")"
		done
		return 0
	fi

	mkdir -p "$REX_DOTFILES_APP_DIR/palettes" || return 1
	cp "$app_dir/config.ini" "$REX_DOTFILES_APP_DIR/config.ini" || return 1
	if [ "${#palettes[@]}" -gt 0 ]; then
		cp "${palettes[@]}" "$REX_DOTFILES_APP_DIR/palettes/" || return 1
	fi
	log "success" "Saved app settings to $REX_DOTFILES_APP_DIR (commit them with dot)"
}

# Copy config.ini and palettes/*.ini from the dotfiles into Windows.
__rex_install_settings() {
	local app_dir="$1"
	local dry_run="${2:-0}"

	if [ ! -f "$REX_DOTFILES_APP_DIR/config.ini" ]; then
		log "error" "$REX_DOTFILES_APP_DIR/config.ini not found. Save it from a PC first."
		return 1
	fi

	local palettes=()
	shopt -s nullglob
	palettes=("$REX_DOTFILES_APP_DIR"/palettes/*.ini)
	shopt -u nullglob

	if [ "$dry_run" = "1" ]; then
		if [ -f "$app_dir/config.ini" ]; then
			log "info" "[dry-run] backup $app_dir/config.ini -> $app_dir/config.ini.bak"
		fi
		log "info" "[dry-run] copy $REX_DOTFILES_APP_DIR/config.ini -> $app_dir/config.ini"
		local palette
		for palette in "${palettes[@]}"; do
			log "info" "[dry-run] copy $palette -> $app_dir/palettes/$(basename "$palette")"
		done
		return 0
	fi

	if [ -f "$app_dir/config.ini" ]; then
		cp "$app_dir/config.ini" "$app_dir/config.ini.bak" || return 1
	fi
	cp "$REX_DOTFILES_APP_DIR/config.ini" "$app_dir/config.ini" || return 1
	if [ "${#palettes[@]}" -gt 0 ]; then
		mkdir -p "$app_dir/palettes" || return 1
		cp "${palettes[@]}" "$app_dir/palettes/" || return 1
	fi
	log "success" "Installed app settings (previous config.ini kept as config.ini.bak)"
}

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

	local saved_distro distro
	saved_distro=$(__rex_recall distro)
	read -r -e -p "WSL distro name: " -i "${saved_distro:-$detected_distro}" distro
	if [ -z "$distro" ]; then
		log "error" "No distro name given."
		return 1
	fi
	__rex_remember distro "$distro"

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
	"i") __rex_install_settings "$app_dir" ;;
	"s") __rex_save_settings "$app_dir" ;;
	*) log "info" "Skipped the app settings." ;;
	esac
}

use_tool_rex() {
	local mode="" dry_run=0 windows_user=""
	while [ $# -gt 0 ]; do
		case "$1" in
		--save)
			if [ -n "$mode" ]; then
				log "error" "Cannot combine --save and --install." >&2
				return 1
			fi
			mode="save"
			;;
		--install)
			if [ -n "$mode" ]; then
				log "error" "Cannot combine --save and --install." >&2
				return 1
			fi
			mode="install"
			;;
		--dry-run) dry_run=1 ;;
		--user)
			if [ $# -lt 2 ] || [ -z "$2" ]; then
				log "error" "--user requires a Windows profile name." >&2
				return 1
			fi
			windows_user="$2"
			shift
			;;
		-h | --help)
			__rex_usage
			return 0
			;;
		*)
			log "error" "Unknown option: $1 (see --help)" >&2
			return 1
			;;
		esac
		shift
	done

	local users_dir
	users_dir=$(wslpath -u 'C:\Users') || return 1

	if [ -n "$mode" ]; then
		if [ -z "$windows_user" ]; then
			windows_user=$(__rex_detect_windows_user) || {
				log "error" "Could not detect Windows user. Pass --user <name> or run 'dot tool rex' interactively." >&2
				return 1
			}
		fi
		local app_dir="$users_dir/$windows_user/AppData/Local/Superlogical/Rex"
		if [ ! -d "$app_dir" ]; then
			log "error" "$app_dir not found. Check --user or whether Rex for Windows is installed." >&2
			return 1
		fi
		if [ "$mode" = "save" ]; then
			__rex_save_settings "$app_dir" "$dry_run"
		else
			__rex_install_settings "$app_dir" "$dry_run"
		fi
		return $?
	fi

	echo "Windows profiles in $users_dir:"
	ls -1 "$users_dir"

	read -r -e -p "Windows user: " -i "$(__rex_recall windows_user)" windows_user
	local windows_home="$users_dir/$windows_user"
	if [ -z "$windows_user" ] || [ ! -d "$windows_home/AppData" ]; then
		log "error" "$windows_home/AppData not found."
		return 1
	fi
	__rex_remember windows_user "$windows_user"

	__rex_write_stub "$windows_home" || return 1
	__rex_sync_app_settings "$windows_home"
}

use_tool_rex "$@"
