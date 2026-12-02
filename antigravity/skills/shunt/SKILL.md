---
name: shunt
description: Keeps bulk reading and long command output out of this session's context by handing them to the cheap shunt:reader agent. Use for bulk summaries of documents or factual extraction from large files, logs, command outputs or broad file sets. Not for small lookups, debugging, further edits or code generation.
---

# Shunt

Bulk evidence stays in the cheap reader's context (the `shunt:reader` agent); only its cited answer enters yours.

## Decide first: edit or explore

Before reading a file of more than about 300 lines, or output of more than a screen, decide what you need it for.

- **You will edit it next, or debug from its exact text**: read the part you need yourself, with offset and limit or with grep. A limit of the file's line count reads it whole.
- **You are exploring** (what it does, where something is, a summary, facts from it): ask the reader. A cited summary is enough, and you can read the cited lines later if you do edit.

## When to hand off

- A question about files you won't edit in this step: what a module does, where something is handled, an API surface, a config.
- A question across three or more files, or a directory.
- Logs, test and build output, diffs and pull requests too long to read whole.
- A new file that is mostly predictable from an existing one: tests following an existing test, DTOs, config, docstrings, stubs.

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

In Claude Code, a command's output over about 6k tokens is saved to `.shunt/` automatically, and you see its last lines and the file's path. Ask the reader about that file for a summary or extraction; grep it or read lines from it to debug.

A failing command's output isn't saved, and other harnesses don't save it. Save expected long output to a file yourself:

```sh
mkdir -p .shunt && printf '*\n' > .shunt/.gitignore
<command> > .shunt/out.log 2>&1; echo "exit=$?"; tail -n 5 .shunt/out.log
```

Stop if the status and tail suffice. For bulk extraction, ask the reader for failure names, exact messages and locations. For debugging, inspect the relevant evidence yourself. Run short-output commands normally.
