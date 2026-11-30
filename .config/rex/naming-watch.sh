#!/usr/bin/env bash
# Temporary: keeps naming.lua running with `rex do --all` against the WSL and
# Windows Rex servers, because rex.on in init.lua needs a later Rex. init.lua
# starts it on every config load; the lock makes every later start a no-op.
#
# When a server's Rex runs rex.on in init.lua, its watcher logs "obsolete" in
# ~/.local/state/rex/naming-<server>.log and stops. Then:
#   1. In init.lua, replace the start_naming_watch() block with
#      dofile(<path to naming.lua>).
#   2. Delete this file.
#   3. To stop a watcher still running on Windows, kill its rex-server.exe
#      "do --all" process: killing the WSL side leaves it running.
# agent-label.sh and its hooks (~/.claude/settings.json SessionStart and
# SessionEnd, ~/.copilot/hooks/rex-label.json) stay while Rex can't tell which
# agent runs in a Windows pane.
set -uo pipefail

script=$HOME/.config/rex/naming.lua
state=${XDG_STATE_HOME:-$HOME/.local/state}/rex
probe=$state/handler-probe.lua
mkdir -p "$state"
echo 'rex.on("session_created", function() end)' >"$probe"

needs_watcher() {
	local rex_bin=$1
	REX_CONFIG=$probe WSLENV=REX_CONFIG/p "$rex_bin" config check 2>&1 |
		grep -q 'rex.on handler here does nothing'
}

# Restarts the watcher when its server stops; --autostart=false so a stopped
# server stays stopped.
watch() {
	local name=$1 rex_bin=$2
	local log=$state/naming-$name.log
	exec 9>"$state/naming-$name.lock"
	flock -n 9 || return 0
	if ! needs_watcher "$rex_bin"; then
		echo "obsolete: this Rex runs rex.on in init.lua; see naming-watch.sh" >"$log"
		return 0
	fi
	while :; do
		env -u REX_BLOCK -u REX_SESSION "$rex_bin" --autostart=false do --all - \
			<"$script" >"$log" 2>&1
		sleep 10
	done
}

watch wsl rex &
if windows_rex=$("$HOME/.config/rex/windows-rex"); then
	watch windows "$windows_rex" &
fi
