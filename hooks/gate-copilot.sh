#!/bin/sh
# shellcheck source-path=SCRIPTDIR
# shunt gate for GitHub Copilot CLI: a preToolUse hook on view and bash, in the
# main conversation. Denies a whole read of a large text file and names the
# cheaper alternative (gate-core); prints nothing otherwise. Copilot's agents
# take their model from their agent files, so task calls aren't handled here.
# Copilot denies a call when a hook exits non-zero, so hooks.json adds || true.

[ "${SHUNT_OFF:-0}" = 1 ] && exit 0
input=$(cat)
SHUNT_HARNESS=copilot # picks [env.copilot] in the settings
# shellcheck source=gate-core
. "$(dirname "$0")/gate-core"

if command -v jq >/dev/null 2>&1; then
  # shellcheck disable=SC2016 # $a is a jq variable
  eval "$(printf '%s' "$input" | jq -r '.toolArgs as $a | @sh "tool=\(.toolName // "") agent=\(.agentId // "") cwd=\(.cwd // "") file=\($a.path // "") range=\($a.view_range // "" | tostring) large=\($a.forceReadLargeFiles // "") cmd=\($a.command // "")"')" || exit 0
else
  tool=$(shunt_str toolName) agent=$(shunt_str agentId) cwd=$(shunt_str cwd) file=$(shunt_str path) cmd=$(shunt_str command)
  range=$(shunt_has view_range '\[') large=$(shunt_has forceReadLargeFiles true)
fi

[ -n "$agent" ] && exit 0 # a subagent's call

# shellcheck source=config
. "$(dirname "$0")/config"

case $tool in
view)
  [ -n "$range" ] && [ "$large" != true ] && exit 0 # a range, not the whole file
  set -- read "$file"
  ;;
bash) set -- shell "$cmd" ;;
*) exit 0 ;;
esac

reason=$(shunt_gate "$cwd" "$@" "the shunt:reader agent" "view only the lines you need with view_range")
[ -z "$reason" ] || printf '{"permissionDecision":"deny","permissionDecisionReason":"%s"}\n' "$reason"
