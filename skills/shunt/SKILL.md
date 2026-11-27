---
name: shunt
description: Keeps bulk reading and long command output out of this session's context by handing them to the cheap shunt:reader and shunt:writer agents. Use before reading a large file or log, reading across many files, running a command with long output, or writing a file that follows an existing pattern. Not for debugging, or for code you are about to edit.
---

# Shunt

Everything you read stays in this session's context and is paid for again on every later turn, at the price of the model you run on. The `shunt:reader` and `shunt:writer` agents run on a cheap model in a context of their own and return only their answer.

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

- **Reader.** Call the Agent tool with `subagent_type: shunt:reader`. Name the paths and ask one specific question, and say what you need back, for example: "In `src/auth/`, where is a session token validated, and what happens when it has expired? Give path:line for each step."
- **Writer.** Call the Agent tool with `subagent_type: shunt:writer`. Give it a spec, a reference file whose conventions it should copy, and the target path. It replies with a report, not the code. Check its work by running the tests, and read first the parts it says it was unsure of.
- Before you edit code the reader told you about, read the lines it cited, with offset and limit.

## Long command output

Run commands that print a lot, such as test suites, builds, installs and linters, with their output saved to a file:

```sh
mkdir -p .shunt && printf '*\n' > .shunt/.gitignore
<command> > .shunt/out.log 2>&1; echo "exit=$?"; tail -n 5 .shunt/out.log
```

If the exit status and the last lines answer your question, you're done. If not, ask `shunt:reader` about `.shunt/out.log`, for example: "Which tests failed? For each, give the test name, the assertion message and the path:line it points to." Run commands with short output normally.
