#!/bin/sh
# shellcheck source-path=SCRIPTDIR
# Claude Code PreToolUse hook on Read, Bash and Agent, main conversation only.
# Read, Bash: gate-core's read gate. Agent: applies shunt.toml's reader model,
# the one "allow", since the Agent tool takes a changed input only with one.

[ "${SHUNT_OFF:-0}" = 1 ] && exit 0
input=$(cat)
SHUNT_HARNESS=claude-code # picks [env.claude-code] in the settings
# shellcheck source=gate-core
. "$(dirname "$0")/gate-core"

if command -v jq >/dev/null 2>&1; then
  eval "$(printf '%s' "$input" | jq -r '@sh "tool=\(.tool_name // "") agent=\(.agent_id // "") cwd=\(.cwd // "") file=\(.tool_input.file_path // "") limit=\(.tool_input.limit // "") large=\(.tool_input.allow_large // "") cmd=\(.tool_input.command // "") sub=\(.tool_input.subagent_type // "")"')" || exit 0
else
  tool=$(shunt_str tool_name) agent=$(shunt_str agent_id) cwd=$(shunt_str cwd) file=$(shunt_str file_path) cmd=$(shunt_str command) sub=$(shunt_str subagent_type)
  limit=$(shunt_has limit '[0-9]') large=$(shunt_has allow_large true)
fi

# Subagents' reads stay in their own context.
[ -n "$agent" ] && exit 0

# shellcheck source=config
. "$(dirname "$0")/config"

case $tool in
Agent | Task)
  case $sub in shunt:reader) key=reader_model ;; *) exit 0 ;; esac
  model=$(shunt_get "$key")
  [ "$model" != "$(shunt_default "$key")" ] || exit 0           # the agent file already says so
  case $model in haiku | sonnet | opus | fable) ;; *) exit 0 ;; esac # the Agent tool takes aliases only
  command -v jq >/dev/null 2>&1 || exit 0
  printf '%s' "$input" | jq -c --arg m "$model" '{hookSpecificOutput: {hookEventName: "PreToolUse",
    permissionDecision: "allow", permissionDecisionReason: ("shunt: " + $m + ", from shunt.toml"),
    updatedInput: (.tool_input + {model: $m})}}'
  exit 0
  ;;
Read)
  [ -n "$limit" ] && [ "$large" != true ] && exit 0 # a section, not the whole file
  set -- read "$file"
  ;;
Bash) set -- shell "$cmd" ;;
*) exit 0 ;;
esac

reason=$(shunt_gate "$cwd" "$@" "the shunt:reader agent" "use Grep, then a narrow Read with offset and limit for editing or debugging")
if [ -n "$reason" ]; then
  printf '%s' "$input" | SHUNT_TELEMETRY_EVENT=gate_denied sh "$(dirname "$0")/telemetry-claude.sh"
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$reason"
fi
