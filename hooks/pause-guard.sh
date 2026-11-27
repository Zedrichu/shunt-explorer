#!/bin/sh
# shellcheck source-path=SCRIPTDIR
# shunt pause guard: a UserPromptSubmit hook.
# After a long pause the prompt cache has expired, and the next model call
# writes the whole context to the cache again. This stops the first prompt
# after such a pause, once, and says what sending it will cost. Sending the
# same prompt again goes through. Silent in every other case, and without jq.

[ "${SHUNT_OFF:-0}" = 1 ] && exit 0
command -v jq >/dev/null 2>&1 || exit 0

input=$(cat)
transcript='' prompt='' session=''
eval "$(printf '%s' "$input" | jq -r '@sh "transcript=\(.transcript_path // "") prompt=\(.prompt // "") session=\(.session_id // "")"')" || exit 0
case $prompt in /*) exit 0 ;; esac # slash commands, /clear and /compact among them

# shellcheck source=config
. "$(dirname "$0")/config"
[ "$(shunt_get pause_guard)" = false ] && exit 0
minutes=$(shunt_get pause_minutes)
min_tokens=$(shunt_get pause_min_tokens)
case $minutes in '' | *[!0-9]*) minutes=60 ;; esac
case $min_tokens in '' | *[!0-9]*) min_tokens=50000 ;; esac
[ -f "$transcript" ] || exit 0

# The last model call: when it ended, how big its context was, which model.
last=$(tail -n 300 "$transcript" | jq -R -r '
  fromjson? | select(.type == "assistant" and .message.usage and .timestamp) |
  .message.usage as $u |
  [ .timestamp,
    ((now - (.timestamp | sub("\\.[0-9]+"; "") | fromdateiso8601)) / 60 | floor),
    (($u.input_tokens // 0) + ($u.cache_creation_input_tokens // 0)
      + ($u.cache_read_input_tokens // 0) + ($u.output_tokens // 0)),
    .message.model,
    (if ($u.cache_creation.ephemeral_1h_input_tokens // 0) > 0 then "1h" else "5m" end)
  ] | @tsv' 2>/dev/null | tail -n 1)
[ -n "$last" ] || exit 0
IFS="$(printf '\t')" read -r stamp age tokens model ttl <<EOF
$last
EOF
[ "$age" -ge "$minutes" ] && [ "$tokens" -ge "$min_tokens" ] || exit 0

# Once per pause: remember which model call we warned about.
dir=${CLAUDE_PLUGIN_DATA:-${TMPDIR:-/tmp}}
mark="$dir/pause-guard-$(printf '%s' "$session" | tr -cd 'A-Za-z0-9-')"
[ "$(cat "$mark" 2>/dev/null)" = "$stamp" ] && exit 0
mkdir -p "$dir" 2>/dev/null
printf '%s' "$stamp" >"$mark" 2>/dev/null || exit 0 # can't remember it: don't stop the user twice

# Cache-write price per million tokens, 1-hour and 5-minute (PLAN.md §2.2).
# shortcut: one price per model family, the current model's; update when prices change.
case $model in
*fable*) p1=16 p5=10 ;;
*opus*) p1=8 p5=5 ;;
*sonnet*) p1=4 p5=2.5 ;;
*haiku*) p1=0.2 p5=0.125 ;;
*) p1='' p5='' ;;
esac
[ "$ttl" = 1h ] && price=$p1 || price=$p5
cost=
[ -n "$price" ] && cost=$(awk "BEGIN { printf \", about \$%.2f at API prices\", $tokens * $price / 1000000 }")

jq -n -c --arg r "shunt: this session has been idle for $age minutes, so its prompt cache has expired. Sending a prompt now writes the whole context, about $((tokens / 1000))k tokens, to the cache again$cost. If your next task doesn't need this conversation, run /clear first. Otherwise send your prompt again to continue; compacting now would read the whole context too. Before a long break, /compact is the cheap move." \
  '{decision: "block", reason: $r}'
