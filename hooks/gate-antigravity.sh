#!/bin/sh
# shellcheck source-path=SCRIPTDIR
# Antigravity PreToolUse hook on view_file and run_command: gate-core's read
# gate. The input doesn't mark subagent calls, so the reader is gated too; its
# ranged reads pass. Needs jq, since the input is nested.

[ "${SHUNT_OFF:-0}" = 1 ] && exit 0
command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
SHUNT_HARNESS=antigravity # picks [env.antigravity] in the settings
# shellcheck source=gate-core
. "$(dirname "$0")/gate-core"
# shellcheck source=config
. "$(dirname "$0")/config"

tool='' cwd='' file='' range='' cmd=''
# shellcheck disable=SC2016 # $a is a jq variable
eval "$(printf '%s' "$input" | jq -r '.toolCall.args as $a | @sh "tool=\(.toolCall.name // "") cwd=\($a.Cwd // .workspacePaths[0]? // "") file=\($a.AbsolutePath // "") range=\($a.StartLine // $a.EndLine // "") cmd=\($a.CommandLine // "")"')" || exit 0

case $tool in
view_file)
  [ -n "$range" ] && exit 0 # a range, not the whole file
  set -- read "$file"
  ;;
run_command) set -- shell "$cmd" ;;
*) exit 0 ;;
esac

reason=$(shunt_gate "$cwd" "$@" "the reader subagent of the shunt plugin" "view only the lines you need with StartLine and EndLine")
[ -z "$reason" ] || printf '{"decision":"deny","reason":"%s"}\n' "$reason"
