#!/bin/sh
# shellcheck source-path=SCRIPTDIR
# shunt gate for Claude Code: a PreToolUse hook on Read, Bash and Agent, in the
# main conversation.
# - Read and Bash: denies a whole read of a large text file and names the
#   cheaper alternative (gate-core).
# - Agent: when your shunt.toml picks another model for shunt's reader,
#   applies it. The Agent tool only takes a changed input together with an
#   "allow", so this is the one case where the hook approves a call.
# In every other case it prints nothing, which leaves the normal permission
# flow in charge.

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

# Only the main conversation: a subagent's reads stay in its own context, and
# shunt's reader, other plugins' agents and a user's Haiku Explore must work.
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

reason=$(shunt_gate "$cwd" "$@" "the shunt:reader agent" "read it with offset and limit: any limit passes, and a limit of its line count reads it whole")
[ -z "$reason" ] || printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$reason"
