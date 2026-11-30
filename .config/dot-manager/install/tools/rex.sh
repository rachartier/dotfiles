#!/bin/env bash

source "$DOT_MANAGER_DIR/helper.sh"

# Write %AppData%\rex\init.lua so the Windows Rex server loads the config kept in WSL.
use_tool_rex() {
	# WSL_DISTRO_NAME is missing in shells reached over ssh, so check the kernel instead.
	if ! grep -qi microsoft /proc/sys/kernel/osrelease; then
		log "error" "Not running in WSL."
		return 1
	fi

	local cmd_exe="/mnt/c/Windows/System32/cmd.exe"
	local appdata
	# cmd.exe refuses a UNC working directory, so run it from a Windows drive.
	appdata=$(cd /mnt/c && "$cmd_exe" /c 'echo %APPDATA%' 2>/dev/null | tr -d '\r')
	if [ -z "$appdata" ] || [ "$appdata" = "%APPDATA%" ]; then
		log "error" "Could not read %APPDATA% from $cmd_exe."
		return 1
	fi

	local stub_dir
	stub_dir="$(wslpath "$appdata")/rex"
	local wsl_config
	wsl_config=$(wslpath -w "$HOME/.config/rex/init.lua") || return 1

	mkdir -p "$stub_dir" || return 1
	cat >"$stub_dir/init.lua" <<EOF
-- Shared Rex config lives in WSL.
dofile([[$wsl_config]])
EOF

	log "success" "Wrote $stub_dir/init.lua"
}

use_tool_rex "$@"
