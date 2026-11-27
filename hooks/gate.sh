#!/bin/sh
# shellcheck source-path=SCRIPTDIR
# shunt gate: a PreToolUse hook on Read, Bash and Agent, in the main conversation.
# - Read and Bash: denies a whole read of a large text file and names the
#   cheaper alternative.
# - Agent: when your shunt.toml picks another model for shunt's own agents,
#   applies it. The Agent tool only takes a changed input together with an
#   "allow", so this is the one case where the hook approves a call.
# In every other case it prints nothing, which leaves the normal permission
# flow in charge.

[ "${SHUNT_OFF:-0}" = 1 ] && exit 0
input=$(cat)

if command -v jq >/dev/null 2>&1; then
  eval "$(printf '%s' "$input" | jq -r '@sh "tool=\(.tool_name // "") agent=\(.agent_id // "") cwd=\(.cwd // "") file=\(.tool_input.file_path // "") limit=\(.tool_input.limit // "") large=\(.tool_input.allow_large // "") cmd=\(.tool_input.command // "") sub=\(.tool_input.subagent_type // "")"')" || exit 0
else
  # Without jq, read plain values from the compact JSON the harness sends. A
  # value with an escaped character doesn't match, reads as empty, and the
  # gate makes no decision.
  str() { printf '%s' "$input" | sed -n "s/.*\"$1\": *\"\([^\"\\\\]*\)\".*/\1/p" | head -n 1; }
  tool=$(str tool_name) agent=$(str agent_id) cwd=$(str cwd) file=$(str file_path) cmd=$(str command) sub=$(str subagent_type)
  limit=$(printf '%s' "$input" | sed -n 's/.*"limit": *\([0-9][0-9]*\).*/\1/p' | head -n 1)
  large=$(printf '%s' "$input" | sed -n 's/.*"allow_large": *true.*/true/p' | head -n 1)
fi

# Only the main conversation: a subagent's reads stay in its own context, and
# shunt's reader, other plugins' agents and a user's Haiku Explore must work.
[ -n "$agent" ] && exit 0

# shellcheck source=config
. "$(dirname "$0")/config"

if [ "$tool" = Agent ] || [ "$tool" = Task ]; then
  case $sub in shunt:reader) key=reader_model ;; shunt:writer) key=writer_model ;; *) exit 0 ;; esac
  model=$(shunt_get "$key")
  [ "$model" != "$(shunt_default "$key")" ] || exit 0           # the agent file already says so
  case $model in haiku | sonnet | opus | fable) ;; *) exit 0 ;; esac # the Agent tool takes aliases only
  command -v jq >/dev/null 2>&1 || exit 0
  printf '%s' "$input" | jq -c --arg m "$model" '{hookSpecificOutput: {hookEventName: "PreToolUse",
    permissionDecision: "allow", permissionDecisionReason: ("shunt: " + $m + ", from shunt.toml"),
    updatedInput: (.tool_input + {model: $m})}}'
  exit 0
fi

[ "$(shunt_get gate)" = false ] && exit 0
min=$(shunt_get read_min_tokens)
case $min in '' | *[!0-9]*) min=16000 ;; esac

if [ -n "$cwd" ]; then cd "$cwd" 2>/dev/null || exit 0; fi

case $tool in
Read)
  [ -n "$limit" ] && [ "$large" != true ] && exit 0 # a section, not the whole file
  set -- "$file"
  how="read only the section you need with offset and limit"
  ;;
Bash)
  # Only a plain cat, bat, less or more of files. head, tail and sed -n print a
  # part by design; pipes, redirects, chains and variables are left alone.
  case $cmd in *'|'* | *'>'* | *'<'* | *';'* | *'&'* | *'$'* | *'`'*) exit 0 ;; esac
  set -f
  # shellcheck disable=SC2046 # splitting into words is the point
  set -- $(printf '%s' "$cmd" | tr -d "\"'") # words, with their quotes dropped
  set +f
  case $1 in cat | bat | less | more) shift ;; *) exit 0 ;; esac
  how="read only the part you need with grep, head, tail or sed -n"
  ;;
*) exit 0 ;;
esac

bytes=0
for f in "$@"; do
  case $f in -*) continue ;; esac
  [ -f "$f" ] || continue
  grep -Iq . "$f" 2>/dev/null || continue # binary or empty: a byte count says nothing about tokens
  bytes=$((bytes + $(wc -c <"$f")))
done
tokens=$((bytes * 2 / 5)) # Phase 0 measured about 2.5 characters per token
[ "$tokens" -ge "$min" ] || exit 0

printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"shunt: that is about %sk tokens. Read whole, all of it enters the context of this session and is paid for again on every later turn. To understand it, ask the shunt:reader agent a specific question about it. To edit it, %s."}}\n' "$((tokens / 1000))" "$how"
