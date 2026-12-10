---
name: shunt
description: Hands read-only exploration, tracing and summary questions to shunt:reader when the evidence will not be edited next. Receive only the cited answer in the context, from searching and bulk-reading text across logs, files and directories. Not for debugging, small lookups or code changes.
---

# Shunt

Bulk evidence stays in the cheap reader's context (the `shunt:reader` agent); only its cited answer enters yours.

## Decide first: edit or explore

Before reading a file of more than about 300 lines, or output of more than a screen, decide what you need it for.

- **You will edit it next, or debug from its exact text**: use Grep to locate the relevant lines, then read only a narrow slice with offset and limit.
- **You are exploring** (what it does, where something is, a summary, facts from it): ask the reader. A cited summary is enough, and you can read the cited lines later if you do edit.

## When to hand off

- A question about files you won't edit in this step: how something works, what a module does, where something is handled, an API surface, a config.
- A flow traced across three or more files, packages or a directory. If you expect more than a few searches and reads to answer, hand it off before you start.
- Logs, test and build output, diffs and pull requests too long to read whole.

## When not to

- Debugging and root-cause analysis: you need the details yourself.
- Reading in order to edit. Read the section you need with offset and limit.
- Small files and short output: reading them is cheaper than a hand-off.
- Security decisions, architecture, or anything where a missed detail is costly.
- Anything that needs this conversation to be understood. The agents don't see it.

## How

Invoke the reader directly; hooks load Shunt's configuration and the harness selects its model. Do not read Shunt's settings or implementation.

Give the agent `shunt:reader` the paths, one self-contained question and the required answer shape. It does not see this conversation. For example, "Summarize docs/design.md in five bullets, citing path:line for each."

Use the cited answer without rereading the same scope. If it is incomplete, ask a focused follow-up or inspect only the missing lines. Before editing code it identified, read the cited lines yourself.

## Long command output

Run commands in their quiet form: tests that report only failures, quiet builds, one-line logs and short status. Filter output you need only part of.

In Claude Code, a build or test log over about 3k tokens, or other command output over about 6k, is saved to `.shunt/` automatically, and you see its last lines and the file's path. Ask the reader about that file for a summary or extraction; grep it or read lines from it to debug.

A failing command's output isn't saved, and other harnesses don't save it. Save expected long output to a file yourself:

```sh
mkdir -p .shunt && printf '*\n' > .shunt/.gitignore
<command> > .shunt/out.log 2>&1; echo "exit=$?"; tail -n 5 .shunt/out.log
```

Stop if the status and tail suffice. For bulk extraction, ask the reader for failure names, exact messages and locations. For debugging, inspect the relevant evidence yourself. Run short-output commands normally.

## Optional local analytics

Claude Code analytics are disabled by default. To enable them, set `analytics = true` in `~/.claude/shunt.toml`; Shunt writes metadata to `$CLAUDE_PLUGIN_DATA/shunt-analytics.jsonl` only. It records context-token snapshots, estimated usage inputs, tool-result character/image counts, compaction events, and hook outcomes. A checksummed session identifier groups events; prompts, paths, commands, and raw tool results are not recorded, and nothing is sent anywhere.

Summarize the log with `scripts/profile-sessions.py --analytics` from the plugin checkout, or pass a log path with `--analytics PATH`. Context and cost samples are taken at prompt submission, so cost is an estimate of sampled usage records, not the full session bill. Hook execution latency is not reported because Claude Code does not provide it to these hooks.
