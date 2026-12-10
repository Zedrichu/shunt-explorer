#!/bin/sh
# Opt-in local metadata only; never records prompts, paths, commands or results.
# shellcheck source-path=SCRIPTDIR

[ "${SHUNT_OFF:-0}" = 1 ] && exit 0
SHUNT_HARNESS=claude-code
# shellcheck source=config
. "$(dirname "$0")/config"
[ "$(shunt_get analytics)" = true ] || exit 0
[ -n "${CLAUDE_PLUGIN_DATA:-}" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)

event=${SHUNT_TELEMETRY_EVENT:-}
tool='' session='' transcript=''
eval "$(printf '%s' "$input" | jq -r '@sh "tool=\(.tool_name // "") session=\(.session_id // "") transcript=\(.transcript_path // "")"')" || exit 0
[ -n "$session" ] || exit 0

case $tool in
  mcp__*) group=MCP ;;
  WebFetch) group=WebFetch ;;
  Grep) group=Grep ;;
  Read) group=Read ;;
  Bash) group=Bash ;;
  Agent | Task) group=Agent ;;
  *) group=Other ;;
esac
session_hash=$(printf '%s' "$session" | cksum | awk '{print $1}')
timestamp=$(date -u '+%Y-%m-%dT%H:%M:%SZ')

case $event in
gate_denied | output_offloaded | nudge | pause_block)
  record=$(jq -cn --arg ts "$timestamp" --arg session "$session_hash" --arg kind hook \
    --arg outcome "$event" --arg tool "$group" \
    '{timestamp:$ts,session:$session,kind:$kind,outcome:$outcome,tool:$tool}')
  ;;
*)
  case $event in
  '')
    case $(printf '%s' "$input" | jq -r '.hook_event_name // ""') in
    UserPromptSubmit) event=context ;;
    PostToolUse) event=tool_result ;;
    PostCompact) event=compact ;;
    *) exit 0 ;;
    esac
    ;;
  esac
  case $event in
  context)
    [ -f "$transcript" ] || exit 0
    usage=$(tail -n 300 "$transcript" | jq -Rr '
      fromjson? | select(.type == "assistant" and .message.usage and .message.id) |
      .message as $m | $m.usage as $u |
      [$m.id, $m.model,
       ($u.input_tokens // 0),
       ($u.cache_creation_input_tokens // 0),
       ($u.cache_creation.ephemeral_1h_input_tokens // 0),
       ($u.cache_read_input_tokens // 0),
       ($u.output_tokens // 0),
       ($u.output_tokens_details.thinking_tokens // 0)] | @tsv' 2>/dev/null | tail -n 1)
    [ -n "$usage" ] || exit 0
    IFS="$(printf '\t')" read -r call_id model input_tokens cache_write cache_write_1h cache_read output thinking <<EOF
$usage
EOF
    case $input_tokens:$cache_write:$cache_write_1h:$cache_read:$output:$thinking in
    *[!0-9:]*) exit 0 ;;
    esac
    context_tokens=$((input_tokens + cache_write + cache_read))
    record=$(jq -cn --arg ts "$timestamp" --arg session "$session_hash" --arg kind context \
      --arg call "$call_id" --arg model "$model" --argjson input "$input_tokens" \
      --argjson write "$cache_write" --argjson write_1h "$cache_write_1h" \
      --argjson read "$cache_read" --argjson output "$output" --argjson thinking "$thinking" \
      --argjson context "$context_tokens" \
      '{timestamp:$ts,session:$session,kind:$kind,call:$call,model:$model,
        input_tokens:$input,cache_write_tokens:$write,cache_write_1h_tokens:$write_1h,
        cache_read_tokens:$read,output_tokens:$output,thinking_tokens:$thinking,
        context_tokens:$context}')
    ;;
  tool_result)
    record=$(printf '%s' "$input" | jq -c --arg ts "$timestamp" --arg session "$session_hash" --arg group "$group" '
      def textchars:
        if type == "string" then length
        elif type == "array" then [ .[] | textchars ] | add
        elif type == "object" and ((.type? // "") == "image" or .isImage? == true) then 0
        elif type == "object" and (.text | type) == "string" then (.text | length)
        elif type == "object" then [ to_entries[] | if .key == "text" and (.value | type) == "string"
          then (.value | length) else (.value | textchars) end ] | add
        else 0 end;
      [.tool_response | .. | objects | select((.type? // "") == "image" or .isImage? == true)] as $images |
      {timestamp:$ts,session:$session,kind:"tool_result",tool:$group,
       text_chars:(.tool_response | textchars),images:($images | length)}')
    ;;
  compact)
    record=$(jq -cn --arg ts "$timestamp" --arg session "$session_hash" \
      '{timestamp:$ts,session:$session,kind:"compact"}')
    ;;
  *) exit 0 ;;
  esac
  ;;
esac

dir=$CLAUDE_PLUGIN_DATA
mkdir -p "$dir" 2>/dev/null || exit 0
printf '%s\n' "$record" >>"$dir/shunt-analytics.jsonl" 2>/dev/null || exit 0
