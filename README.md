# Shunt

A Claude Code plugin that keeps bulk reading out of your expensive model's context.

Everything the main model reads stays in its context, and you pay for it again on every later turn. Shunt hands large reads, long logs and pattern-following code to a cheap model (Haiku) running as a subagent, so the main model gets only the answer. It also warns you before resuming a large session whose prompt cache has expired.

It works on a bare Claude Code: no other plugins, project files or settings needed.

## Try the cheaper levers first

Measured on a month of one developer's Opus sessions (see PLAN.md, Phase 0), these need no plugin:

- **Compact or clear before a long break.** Claude Code's prompt cache lasts an hour. Come back later, and your next prompt writes the whole context to the cache again: 22% of that bill. Run `/compact` before you leave, or `/clear` when you come back to a new task.
- **Use Sonnet for routine work.** Sonnet 5.5 costs half of Opus 5.5 on every token.
- **Lower the effort** when a task doesn't need deep thinking. Thinking is billed as output.

Shunt targets tool output in the context, which was 32% of that bill, and the pause guard reminds you of the first lever.

## Install

```sh
claude plugin marketplace add <owner>/shunt-skill
claude plugin install shunt@shunt-skill
```

Or try it from a local clone without installing: `claude --plugin-dir /path/to/shunt-skill`.

Requirements:

- A POSIX shell: macOS, Linux, WSL, or Windows with Git Bash. On Windows without Git Bash, hooks don't run; the agents and the skill still work.
- `jq`, recommended. Without it, the read gate uses a simpler parser that skips unusual input, and the pause guard stays off.
- The `haiku` model alias must reach a model your account can use. On Bedrock, Vertex or a gateway, set `ANTHROPIC_DEFAULT_HAIKU_MODEL` in your Claude Code settings to the model ID there.

## What it does

| Part | What it does |
| --- | --- |
| `shunt:reader` agent | Reads files, a directory, a log or a diff on Haiku and answers one question, citing `path:line`. |
| `shunt:writer` agent | Writes one new file on Haiku from a spec and a reference file, such as tests following an existing test. Replies with a short report, not the code. |
| `shunt` skill | Tells the main model when to hand off and when not, and how to keep long command output in a file and ask the reader about it. |
| Read gate (`hooks/gate.sh`) | Stops the main model reading a whole text file of over about 16k tokens, with `Read` or `cat`, and points it to the reader or to a partial read. Subagents' reads pass. Also applies the model your settings pick for shunt's agents. |
| Pause guard (`hooks/pause-guard.sh`) | When you send a prompt after an hour's pause in a session of over 50k tokens, it stops the prompt once and says what resuming will cost. Send it again to go on. |
| Settings (`shunt.toml`) | The defaults: thresholds, and the cheap model per harness and agent. Your own file overrides them. |

The hooks never approve your tools: when they have no objection, your normal permission rules apply. The one exception is a call to shunt's own agents when your settings pick another model for them; changing a call's model needs an approval.

## How it works

1. You install the plugin. Claude Code loads the two agents, the skill and the hooks from it.
2. The skill's description sits in the main model's context, so the model knows when to hand work off.
3. When the main model tries to read a large file whole, the read gate denies the call with a reason. The model then asks `shunt:reader` a question about the file, or reads only the section it needs.
4. `shunt:reader` runs in a context of its own on Haiku, reads what it needs, and returns a short answer citing `path:line`. Only that answer enters the main context.
5. Long command output goes to a file, and the reader answers questions about it (the skill shows how).
6. When you come back to a large session after the cache has expired, the pause guard tells you what resuming costs before you pay it.

## Settings

Shunt works without any settings. The defaults are in the plugin's [`shunt.toml`](shunt.toml), which documents every key. To change one, create `~/.claude/shunt.toml`, or a file that `$SHUNT_CONFIG` names, with only the keys you change, at the top for every harness or in a harness's section.

```toml
# ~/.claude/shunt.toml
read_min_tokens = 20000        # gate whole reads from 20k tokens instead of 16k

[env.claude-code]
writer_model = "sonnet"        # the writer on Sonnet, the reader stays on Haiku

[env.copilot]
gate = false                   # on a premium-request plan, reading costs nothing extra
```

| Key | Default | Effect |
| --- | --- | --- |
| `read_min_tokens` | `16000` | Size from which the gate stops a whole read. |
| `gate` | `true` | `false` turns the read gate off. |
| `pause_minutes` | `60` | Pause after which the guard warns. |
| `pause_min_tokens` | `50000` | Smallest context the guard warns about. |
| `pause_guard` | `true` | `false` turns the pause guard off. |
| `reader_model`, `writer_model` | per harness | The cheap model of each agent, set in `[env.claude-code]`, `[env.copilot]` or `[env.antigravity]`. In Claude Code, an alias: `haiku`, `sonnet`, `opus` or `fable`. |

A key is looked up in this order, and the first match wins: your `[env.<harness>]`, the top of your file, then the plugin's defaults. The format is a subset of TOML: one `key = value` per line. To turn shunt off for a session, set `SHUNT_OFF=1`.

### Why 16k tokens

A hand-off saves money from about 2k tokens, so cost doesn't set the threshold. The risk is a double read: the reader summarizes a file, and the main model reads it anyway because it needs the exact text to edit it. In one developer's month of sessions, about half the files read whole at 2k–16k tokens were edited afterwards, and only 1 of the 8 above 16k was.

The sample is small, and dense repositories may do better with a lower threshold, which is why it's a setting. PLAN.md §4.4 and Phase 0 have the numbers; the Phase 2 benchmark is meant to tune it.

## Optional: run Explore on Haiku

Claude Code's built-in Explore agent runs on your main model. To run it on Haiku in every project, save this as `~/.claude/agents/Explore.md`. Shunt doesn't do this for you, since it changes your own setup.

```markdown
---
name: Explore
description: Fast read-only codebase search. Use to find files, symbols, call sites and config without making changes.
tools: Read, Grep, Glob
model: haiku
omitClaudeMd: true
---

You are a read-only code search agent. Find what was asked using Grep, Glob and Read.
Follow re-exports and imports to the real definition. Return a short report with
file paths and line numbers. Never edit files.
```

## Package layout

The repository is both the marketplace and its one plugin. Claude Code loads `.claude-plugin/`, `agents/`, `skills/` and `hooks/`, and the hooks read `shunt.toml`; the rest is for development.

```text
shunt-skill/
├── .claude-plugin/
│   ├── marketplace.json     # the marketplace: one plugin, "shunt", at "./"
│   └── plugin.json          # the plugin's name, description and author
├── agents/
│   ├── reader.md            # shunt:reader: answers one question about files, on Haiku
│   └── writer.md            # shunt:writer: writes one file from a spec and a reference
├── skills/
│   └── shunt/SKILL.md       # when to hand off, how, and the pattern for long output
├── hooks/
│   ├── hooks.json           # registers the two hooks with Claude Code
│   ├── gate.sh              # PreToolUse on Read, Bash, Agent: the read gate and agent models
│   ├── pause-guard.sh       # UserPromptSubmit: the warning before an expensive resume
│   └── config               # sourced by both hooks: reads shunt.toml and yours
├── shunt.toml               # the defaults, documented
├── tests/
│   ├── hooks/run            # hook tests: JSON in, decision out; free, no model
│   └── live/run             # the whole flow in real sessions; paid, about $0.20
├── scripts/
│   └── profile-sessions.sh  # where your own sessions spend tokens (Phase 0)
├── .antigravity-plugin/     # Antigravity's manifest (Phase 4)
├── PLAN.md                  # analysis, design and phases
├── AGENTS.md                # rules for agents working on this repository
├── CLAUDE.md                # imports AGENTS.md
└── README.md
```

Phase 2 adds `evals/<case>/`, cases for Claude Code's `claude plugin eval`. Phase 3 adds `.github/plugin/` for Copilot.

## How hooks, tests and evals are used

- **Hooks** are part of the plugin. Claude Code runs them as shell commands at fixed events, as `hooks/hooks.json` says: `gate.sh` before every Read, Bash and Agent call, and `pause-guard.sh` when you send a prompt. Each gets the event as JSON on stdin and answers with JSON on stdout, or with nothing to stay out of the way. You don't run them yourself.
- **Tests** are for working on the plugin, and Claude Code never loads them. `tests/hooks/run` feeds the hooks fixed JSON inputs and checks their decisions, with and without `jq`; it's free and takes seconds, so run it after every change. `tests/live/run` checks the whole flow in real headless sessions: the gate's denial, the reader and writer on their models, a model from your settings, and the pause guard. It costs money, so run it before a release or after a Claude Code update. Run it outside Claude Code's sandbox.
- **Evals** measure behaviour rather than check it: does the main model hand off when it should, and not when it shouldn't, and what does that save? Phase 2 writes them for `claude plugin eval`, which runs each case several times against a no-plugin baseline and grades it.

## Extending

Shunt is small enough to start your own plugin from. To add a cheap agent, add `agents/<name>.md` with `model: haiku` and the tools it needs, describe plainly when to use it and when not, and mention it in `skills/shunt/SKILL.md`. Its reads aren't gated, since the gate only watches the main conversation. To make its model a setting, add a key for it to `shunt.toml` and to the Agent branch of `hooks/gate.sh`.

## Development

```sh
sh tests/hooks/run          # hook tests, with and without jq; free
sh tests/live/run           # the whole flow in real sessions; paid, outside the sandbox
claude plugin validate .
scripts/profile-sessions.sh # where your own sessions spend tokens
```

`claude plugin test` doesn't apply: it runs the TypeScript tests of mods, and shunt's hooks are shell commands, which Copilot and Antigravity can run too.

PLAN.md has the analysis, the design and the phases.
