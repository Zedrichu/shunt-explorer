#!/bin/sh
# shellcheck source-path=SCRIPTDIR
# Claude Code PostToolUse hook, main conversation only. After nudge_after
# searches and reads in a row with no edit or hand-off, suggests the reader
# once. Never denies; an edit or a hand-off starts the count again. Needs jq.

[ "${SHUNT_OFF:-0}" = 1 ] && exit 0
command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
tool='' agent='' session='' # set by the eval below
eval "$(printf '%s' "$input" | jq -r '@sh "tool=\(.tool_name // "") agent=\(.agent_id // "") session=\(.session_id // "")"')" || exit 0
[ -z "$agent" ] || exit 0
session=$(printf '%s' "$session" | tr -cd 'A-Za-z0-9-')
[ -n "$session" ] || exit 0

SHUNT_HARNESS=claude-code
# shellcheck source=config
. "$(dirname "$0")/config"
n=$(shunt_get nudge_after)
case $n in '' | 0 | *[!0-9]*) exit 0 ;; esac

state=${CLAUDE_PLUGIN_DATA:-${TMPDIR:-/tmp}}/nudge-$session
case $tool in
Read | Grep | Glob) ;;
*) rm -rf "$state" "$state.sent"; exit 0 ;; # an edit or a hand-off
esac
mkdir -p "$(dirname "$state")" 2>/dev/null || exit 0
echo >>"$state"
[ "$(wc -l <"$state")" -ge "$n" ] || exit 0
mkdir "$state.sent" 2>/dev/null || exit 0 # once per run of reads, even with parallel calls

printf '%s' "$input" | SHUNT_TELEMETRY_EVENT=nudge sh "$(dirname "$0")/telemetry-claude.sh"
jq -n -c --arg n "$n" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext:
  ("shunt: that is " + $n + " searches and reads in a row without an edit. If you are exploring (how something works, where it is handled, a flow across files) rather than debugging or preparing an edit, hand the rest to the shunt:reader agent: give it the paths and one bounded question, and use its cited answer.")}}'
