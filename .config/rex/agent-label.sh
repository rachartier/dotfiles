#!/usr/bin/env bash
# Labels this Rex pane with the agent running in it, so naming.lua shows the
# agent's task as the tab name. Called by the Claude Code and Copilot CLI
# session hooks: agent-label.sh <claude|copilot> at start, shell at the end.
set -uo pipefail

[[ -n ${REX_BLOCK:-} ]] || exit 0
"$HOME/.config/rex/rex-here" --autostart=false --timeout 2s block rename "$REX_BLOCK" "$1" >/dev/null
exit 0
