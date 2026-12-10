#!/bin/sh
# shellcheck source-path=SCRIPTDIR
# Claude Code PostToolUse hook on Bash, main conversation only. Saves a
# successful command's long output to .shunt/, and shows the model its tail and
# the file's path: from log_min_tokens for a build or test, from
# output_min_tokens for a command it doesn't know, never for a read. Failed commands go to PostToolUseFailure,
# which can't replace output. Needs jq.

[ "${SHUNT_OFF:-0}" = 1 ] && exit 0
command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
tool='' agent='' cwd='' id='' kind='' image='' chars=0 cmd='' # set by the eval below
eval "$(printf '%s' "$input" | jq -r '@sh "tool=\(.tool_name // "") agent=\(.agent_id // "") cwd=\(.cwd // "") id=\(.tool_use_id // "") cmd=\(.tool_input.command // "") kind=\(.tool_response | type) image=\(.tool_response.isImage? // false) chars=\((.tool_response.stdout? // "") + (.tool_response.stderr? // "") | length)"')" || exit 0
# Only the main conversation, and only a Bash result of the shape we replace.
[ "$tool" = Bash ] && [ -z "$agent" ] && [ "$kind" = object ] && [ "$image" = false ] || exit 0

SHUNT_HARNESS=claude-code
# shellcheck source=config
. "$(dirname "$0")/config"
[ "$(shunt_get output_gate)" = false ] && exit 0

# A log has its result at the end; a read's output is the answer, and its tail
# would be read back. A final tee preserves the upstream command's classification.
what=other
case $cmd in
*'|'*)
  tee=${cmd##*|}
  tee=$(printf '%s' "$tee" | sed 's/^[[:space:]]*//')
  case $tee in *'|'* | *'>'* | *'<'* | *';'* | *'&'* | *'$'* | *'`'*) exit 0 ;; esac
  set -f
  # shellcheck disable=SC2086 # splitting into words is the point
  set -- $tee
  set +f
  if [ "${1##*/}" = tee ] && [ -n "${cmd%|*}" ]; then
    upstream=${cmd%|*}
    case $upstream in *'|'*) exit 0 ;; esac
    cmd=$upstream
  else
    exit 0
  fi
  ;;
esac
last=${cmd##*&&} && last=${last##*;}
set -f
# shellcheck disable=SC2086 # splitting into words is the point
set -- $last
set +f
while [ $# -gt 1 ]; do case $1 in *=*) shift ;; *) break ;; esac; done # VAR=value prefixes
case ${1##*/} in python | python3) [ "${2:-}" = -m ] && shift 2 ;; esac
sub=${2:-}
case ${1##*/} in
cat | bat | sed | awk | head | tail | nl | grep | rg | ugrep | find | ls | tree | jq | yq | gh) what="read" ;;
git) case $sub in diff | show | log | blame | grep) what="read" ;; esac ;;
pytest | tox | jest | vitest | tsc | mvn | mvnw | gradle | gradlew | make | ctest | ninja | bazel | rspec | phpunit) what=log ;;
npm | pnpm | yarn | bun) case $sub in test | t | run | install | i | ci | add | build) what=log ;; esac ;;
cargo) case $sub in build | test | check | clippy) what=log ;; esac ;;
go) case $sub in build | test | vet) what=log ;; esac ;;
dotnet) case $sub in build | test | restore | publish) what=log ;; esac ;;
pip | pip3) [ "$sub" = install ] && what=log ;;
esac
case $what in
read) exit 0 ;;
log) min=$(shunt_get log_min_tokens) && case $min in '' | *[!0-9]*) min=3000 ;; esac ;;
*) min=$(shunt_get output_min_tokens) && case $min in '' | *[!0-9]*) min=6000 ;; esac ;;
esac
tokens=$((chars * 2 / 5)) # about 2.5 characters per token
[ "$tokens" -ge "$min" ] || exit 0

case $id in '' | *[!A-Za-z0-9_-]*) id=$(date +%s)-$$ ;; esac
dir=${cwd:-.}/.shunt
mkdir -p "$dir" 2>/dev/null || exit 0
[ -f "$dir/.gitignore" ] || printf '*\n' >"$dir/.gitignore" 2>/dev/null
log=$dir/out-$id.log
printf '%s' "$input" | jq -r '.tool_response | .stdout // "", (select((.stderr // "") != "") | "--- stderr ---", .stderr)' >"$log" 2>/dev/null || exit 0

keep=30
# A few long lines: the tail would be most of the output, and the note on top would add to it.
[ $(($(tail -n "$keep" "$log" | wc -c) * 2)) -lt "$chars" ] || { rm -f "$log"; exit 0; }
note="shunt: this output was about $((tokens / 1000))k tokens, $(wc -l <"$log" | tr -d ' ') lines. It is saved whole in $log and only the last $keep lines are shown. To summarise it or find facts in it, ask the shunt:reader agent a bounded question about that file. To debug from it, grep it or read only the lines you need."
printf '%s' "$input" | SHUNT_TELEMETRY_EVENT=output_offloaded sh "$(dirname "$0")/telemetry-claude.sh"
printf '%s' "$input" | jq -c --arg note "$note" --argjson keep "$keep" '
  def last($n): split("\n") | .[-$n:] | join("\n");
  {hookSpecificOutput: {hookEventName: "PostToolUse",
    updatedToolOutput: (.tool_response
      | .stdout = ($note + "\n...\n" + ((.stdout // "") | last($keep)))
      | .stderr = ((.stderr // "") | last(10)))}}'
