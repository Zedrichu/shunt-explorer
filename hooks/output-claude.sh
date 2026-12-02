#!/bin/sh
# shellcheck source-path=SCRIPTDIR
# shunt output hook for Claude Code: a PostToolUse hook on Bash, in the main
# conversation. When a command prints more than read_min_tokens, it saves the
# whole output to .shunt/ and shows the main model only the last lines and
# the file's path, to ask shunt:reader about or to read in part.
# A command that fails reaches PostToolUseFailure instead, which can't change
# the output, so this only sees commands that succeed.
# Needs jq. Without it, and in every other case, it prints nothing and the
# output passes as it is.

[ "${SHUNT_OFF:-0}" = 1 ] && exit 0
command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
tool='' agent='' cwd='' id='' kind='' image='' chars=0 # set by the eval below
eval "$(printf '%s' "$input" | jq -r '@sh "tool=\(.tool_name // "") agent=\(.agent_id // "") cwd=\(.cwd // "") id=\(.tool_use_id // "") kind=\(.tool_response | type) image=\(.tool_response.isImage? // false) chars=\((.tool_response.stdout? // "") + (.tool_response.stderr? // "") | length)"')" || exit 0
# Only the main conversation, and only a Bash result of the shape we replace.
[ "$tool" = Bash ] && [ -z "$agent" ] && [ "$kind" = object ] && [ "$image" = false ] || exit 0

SHUNT_HARNESS=claude-code
# shellcheck source=config
. "$(dirname "$0")/config"
[ "$(shunt_get output_gate)" = false ] && exit 0
min=$(shunt_get read_min_tokens)
case $min in '' | *[!0-9]*) min=6000 ;; esac
tokens=$((chars * 2 / 5)) # about 2.5 characters per token
[ "$tokens" -ge "$min" ] || exit 0

case $id in '' | *[!A-Za-z0-9_-]*) id=$(date +%s)-$$ ;; esac
dir=${cwd:-.}/.shunt
mkdir -p "$dir" 2>/dev/null || exit 0
[ -f "$dir/.gitignore" ] || printf '*\n' >"$dir/.gitignore" 2>/dev/null
log=$dir/out-$id.log
printf '%s' "$input" | jq -r '.tool_response | .stdout // "", (select((.stderr // "") != "") | "--- stderr ---", .stderr)' >"$log" 2>/dev/null || exit 0

keep=30
note="shunt: this output was about $((tokens / 1000))k tokens, $(wc -l <"$log" | tr -d ' ') lines. It is saved whole in $log and only the last $keep lines are shown. To summarise it or find facts in it, ask the shunt:reader agent a bounded question about that file. To debug from it, grep it or read only the lines you need."
printf '%s' "$input" | jq -c --arg note "$note" --argjson keep "$keep" '
  def last($n): split("\n") | .[-$n:] | join("\n");
  {hookSpecificOutput: {hookEventName: "PostToolUse",
    updatedToolOutput: (.tool_response
      | .stdout = ($note + "\n...\n" + ((.stdout // "") | last($keep)))
      | .stderr = ((.stderr // "") | last(10)))}}'
