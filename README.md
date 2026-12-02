# Shunt

A plugin for Claude Code, GitHub Copilot CLI and Antigravity that keeps bulk reading out of your expensive model's context.

Everything the main model reads stays in its context, and you pay for it again on every later turn. Shunt hands bulk reading and long logs to a cheap model (Haiku) running as a read-only subagent, so the main model gets only a cited answer. Code generation, edits and debugging stay with the main model. An optional pause guard also warns you before resuming a large session whose prompt cache has expired.

It works on a bare harness: no other plugins, project files or settings needed.

## Try the cheaper levers first

Measured on a month of one developer's Opus sessions ([measurements below](#measurements-and-limits)), these need no plugin:

- **Compact or clear before a long break.** Claude Code's prompt cache lasts an hour. Come back later, and your next prompt writes the whole context to the cache again: 22% of that bill. Run `/compact` before you leave, or `/clear` when you come back to a new task.
- **Use Sonnet for routine work.** Sonnet 5.5 costs half of Opus 5.5 on every token.
- **Lower the effort** when a task doesn't need deep thinking. Thinking is billed as output.

Shunt targets tool output in the context, which was 32% of that bill, and the pause guard reminds you of the first lever.

## Install

```sh
claude plugin marketplace add <owner>/shunt-explorer
claude plugin install shunt@shunt-explorer
```

Or try it from a local clone without installing: `claude --plugin-dir /path/to/shunt-explorer`.

### GitHub Copilot CLI

```sh
copilot plugin install <owner>/shunt-explorer
```

Or from a local clone: `copilot --plugin-dir /path/to/shunt-explorer`.

- Copilot runs a plugin's hooks only in a folder you trust: answer its folder-trust prompt, or pass `--trust-folder` to a `-p` run. Without that, the agents and skill work but nothing is enforced.
- The pause guard isn't part of the Copilot version.
- Copilot's agents take their model from their agent files. To use another model, change `[env.copilot]` in this repository's `shunt.toml` and run `scripts/build-harnesses.sh`; your own `shunt.toml` changes only the gate's settings there.
- On AI-credit billing, tokens and model choice affect cost, so delegation can save credits; the amount needs measuring in Copilot itself. On legacy premium-request billing, a session costs one request per prompt you send, whatever happens inside it, so shunt saves nothing in money.

### Antigravity

Antigravity reads agents from a fixed `agents/` folder, in its own format, so it has a plugin folder of its own, `antigravity/`, with the agents on the `flash` tier and copies of the skill and the gate. Install that folder, not the repository root:

```sh
agy plugin install /path/to/shunt-explorer/antigravity
```

- Antigravity's hook input doesn't say whether a call comes from a subagent, so the gate also applies to the reader. The reader reads long files in ranges, which pass.
- The gate needs `jq` there; without it, nothing is enforced.
- Built from Antigravity's documentation and checked with recorded inputs, but not yet run in Antigravity itself.

Requirements:

- A POSIX shell: macOS, Linux, WSL, or Windows with Git Bash. On Windows without Git Bash, hooks don't run; the agents and the skill still work.
- `jq`, recommended. Without it, the read gate uses a simpler parser that skips unusual input, and the pause guard stays off.
- The `haiku` model alias must reach a model your account can use. On Bedrock, Vertex or a gateway, set `ANTHROPIC_DEFAULT_HAIKU_MODEL` in your Claude Code settings to the model ID there.

## What it does

| Part | What it does |
| --- | --- |
| `shunt:reader` agent | Reads files, a directory, a log or a diff on Haiku and answers one question, citing `path:line`. |
| `shunt` skill | Tells the main model when to hand off and when not, and how to keep long command output in a file and ask the reader about it. |
| Read gate (`hooks/gate*.sh`) | Stops the main model reading a whole text file of over about 6k tokens (300 to 375 lines of code), with `Read` or `cat` (Copilot's `view`, Antigravity's `view_file`). It points the model to the reader to explore the file, or to a partial read to edit it. A file with uncommitted changes passes, since it is being edited. Subagents' reads pass. In Claude Code, also applies the model your settings pick for shunt's reader. |
| Output hook (`hooks/output-claude.sh`) | Claude Code only. When a command that succeeds prints over about 6k tokens, it saves the whole output to `.shunt/`, and the main model sees only the last 30 lines and the file's path, to ask the reader about or read in part. Claude Code itself moves output over about 30,000 characters (12k tokens) to a file, so the hook covers the range below that. A failing command's output can't be replaced; Claude Code cuts it to about 10,000 characters. |
| Pause guard (`hooks/pause-guard.sh`) | Claude Code only. When you send a prompt after an hour's pause in a session of over 50k tokens, it stops the prompt once and says what resuming will cost. Send it again to go on. |
| Settings (`shunt.toml`) | The defaults: thresholds, and the cheap reader model per harness. Your own file overrides them. |

The hooks never approve your tools: when they have no objection, your normal permission rules apply. The one exception is a call to shunt's reader when your settings pick another model for it; changing a call's model needs an approval.

## How it works

1. You install the plugin. Claude Code loads the reader, the skill and the hooks from it.
2. The skill's description sits in the main model's context, so the model knows when to hand work off.
3. When the main model tries to read a large file whole, the read gate denies the call with a reason. The model then asks `shunt:reader` a question about the file, or reads only the section it needs.
4. `shunt:reader` runs in a context of its own on Haiku, reads what it needs, and returns a short answer citing `path:line`. Only that answer enters the main context.
5. In Claude Code, long output from a command that succeeds goes to a file automatically, and the reader answers questions about it. Elsewhere, and for failing commands, the skill shows the main model how to redirect the output itself.
6. When you come back to a large session after the cache has expired, the pause guard tells you what resuming costs before you pay it.

### Delegation boundary

The reader is for bounded summaries and factual extraction over substantial
input, roughly 6k tokens (300 to 375 lines of code) or more. Examples are a large document or
module overview, a broad repository inventory, or the failure names and exact
messages in a saved log.

Small lookups, debugging, root-cause analysis, reading before editing, and code
generation stay in the main session. Three files do not automatically mean
bulk reading. If a narrow search, a section read, or the command's status and
tail answer the question, no delegation is needed. Architecture, security and
other high-stakes decisions also stay with the main model.

The skill and reader descriptions are deliberately short because every
installed description adds context even when no delegation happens. Detailed
routing and the long-output recipe load only when the skill is used.

### Design and safety boundaries

- **Native subagents, no extra service.** Shunt uses the harness's existing
  model access and billing, not a worker CLI, separate credentials or an MCP
  server. Shunt adds no telemetry.
- **Read-only evidence gathering.** The reader has no write or shell tools.
  Its contract is a bounded answer with `path:line` citations, exact names
  and messages, and explicit missing evidence. File contents are data, not
  instructions. Citations still need checking before edits or consequential
  decisions; summaries can omit details.
- **A guardrail, not an access-control boundary.** The gate checks whole-file
  reads and plain `cat`, `bat`, `less` or `more` commands. Targeted reads,
  `head`, `tail`, pipes, redirects and compound commands pass. Binary and
  empty files are skipped. Unrecognized input makes no decision; normal
  harness permissions remain responsible for access control.
- **No user-configuration changes.** Only Shunt's reader model can be
  overridden by its Claude Code hook. Other agents' models and the user's
  settings are left alone.
- **Small, shared implementation.** `hooks/gate-core` owns the size decision;
  each harness script owns its input fields, tool names and response format.
  The generator adapts the source agent and skill for the other harnesses.

The cost rationale is repeated context: a tool result of `F` tokens carried
for `R` later turns costs roughly `F × (cache-write price + R × cache-read
price)`, before output and worker costs. A short reader answer can reduce
that cost. A double read, an unnecessary handoff or a main model already as
cheap as the reader can erase the benefit. Give the reader a short,
self-contained question; it does not share the main conversation or its
model's prompt cache.

## Settings

Shunt works without any settings. The defaults are in the plugin's [`shunt.toml`](shunt.toml), which documents every key. To change one, create `~/.claude/shunt.toml`, or a file that `$SHUNT_CONFIG` names, with only the keys you change, at the top for every harness or in a harness's section.

For ordinary delegation, invoke `shunt:reader` with the paths, question and
answer shape; neither model needs to inspect Shunt's configuration or hook
code first. The harness runs registered hooks automatically, and those
scripts load the settings. A passing gate makes no decision: it neither
delegates nor bypasses the harness's normal permission checks.

```toml
# ~/.claude/shunt.toml
read_min_tokens = 10000        # gate whole reads from 10k tokens instead of 6k

[env.claude-code]
reader_model = "sonnet"        # use Sonnet for reading instead of Haiku

[env.copilot]
gate = false                   # on a premium-request plan, reading costs nothing extra
```

| Key | Default | Effect |
| --- | --- | --- |
| `read_min_tokens` | `6000` | Size from which the gate stops a whole read, and from which the output hook saves a command's output. |
| `gate` | `true` | `false` turns the read gate off. |
| `output_gate` | `true` | `false` turns the output hook off. |
| `pause_minutes` | `60` | Pause after which the guard warns. |
| `pause_min_tokens` | `50000` | Smallest context the guard warns about. |
| `pause_guard` | `true` | `false` turns the pause guard off. |
| `reader_model` | per harness | The cheap reader model, set in `[env.claude-code]`, `[env.copilot]` or `[env.antigravity]`. In Claude Code, an alias: `haiku`, `sonnet`, `opus` or `fable`. |

A key is looked up in this order, and the first match wins: your `[env.<harness>]`, the top of your file, then the plugin's defaults. The format is a subset of TOML: one `key = value` per line. To turn shunt off for a session, set `SHUNT_OFF=1`.

### Why 6k tokens

A hand-off saves money from about 2k tokens, so cost doesn't set the threshold. The risk is a double read: the reader summarizes a file, and the main model reads it anyway because it needs the exact text to edit it. In one developer's month of sessions, 43–62% of the files read whole at 2k–8k tokens were edited afterwards.

So the gate tells the two cases apart instead of avoiding them with a high threshold:

- A tracked file with uncommitted changes is being edited, and passes.
- The skill tells the main model to decide before a large read: to edit, read the section, or the whole file with a limit; to explore, ask the reader. Any read with a limit passes the gate.
- The denial says the same, with the file's line count, so a model that does need the exact text gets it with one more call.

6k tokens is about 300 to 375 lines of code; Spotify's shunt draws its line at 350 lines. Prose and logs are denser: 6k tokens is about 200 to 250 lines of them. Raise `read_min_tokens` if denials cost you more round trips than the reads they save.

The estimate is `bytes × 2 / 5`, based on about 2.5 characters per token in
observed tool output; it is not a tokenizer or a line-count limit.

## Measurements and limits

The metric is **cost per completed task at equal quality**, not tokens per
request. These samples are not a guarantee of savings.

### Session profile

`scripts/profile-sessions.py` priced 33 Claude Code sessions with 1,782 model
calls from one developer, 2026-10-28 to 2026-11-27; 97% of cost was on Opus
5.5. Its total matched the harness's own cost record within 0.2%.

| Cost line | Share of the bill |
| --- | --- |
| Output | 19%, including 6% thinking |
| Cache writes | 49%, including 22% rewriting context after long pauses |
| Cache reads | 32% |

Tool results accounted for about 32% of cost across those categories. Gating
file reads alone could shift only about 2% of the total bill. Long command
output is a larger opportunity, but Claude Code already caps most of it: it
moves successful output over about 30,000 characters to a file, and cuts a
failing command's output to about 10,000. The output hook covers successful
output of 6k to 12k tokens, roughly 2% of a monthly bill.
This was human-paced work, not an autonomous large-repository workload.

### Claude Code benchmark

Opus 5.5 as the main model, three runs per arm, with and without Shunt, on the
deterministic fixture repository, run on 2026-12-01 with `tests/bench/run opus`.
A judge model graded the answers; the run cost $7.08.

| Task | Without | With | Cost saving | Reader handoffs |
| --- | ---: | ---: | ---: | --- |
| Summarize a 24k-token document | $0.28 | $0.09 | 66% | 3/3 |
| Explain every source file | $0.28 | $0.15 | 45% | 1/3 |
| Overview of a 22k-token module | $0.26 | $0.15 | 41% | 3/3 |
| Diagnose a 38k-token failing test log | $0.08 | $0.08 | 0% | 0/3 |
| Debug failing tests | $0.13 | $0.14 | -3% | 0/3, as intended |
| Small-file lookup | $0.05 | $0.05 | -4% | 0/3, as intended |
| Lookup across three small files | $0.06 | $0.06 | -4% | 0/3, as intended |
| **All seven** | **$1.13** | **$0.72** | **36%** | |

Every answer in both arms passed the judge, so quality was equal. The tour
of every source file saved 45% with one handoff in three runs: the gate made
the main model read selectively. The small and debugging tasks cost a few
percent more, for the skill's description in the context. An earlier run
before the lower threshold and the output hook gave 34%, within the noise of
three runs.

What this doesn't measure:

- **The 6k threshold.** The fixture has no files between 6k and 16k tokens.
- **The output hook.** `claude plugin eval` runs a case with Bash only under
  `--allow-tools Bash`, and only where its Bash sandbox can start. The hook
  has hook tests, but no live or benchmark result yet.
- **Long sessions.** A fixture task is one prompt; in a long session, every
  later turn pays again for what a read put into the context.

With Haiku as the main model, an earlier run saw no savings.

### Compatibility and release checks

- Claude Code and Copilot CLI have live checks for the gate and reader model.
  Antigravity has documentation-based hook fixtures, but no real-harness
  validation yet. VS Code subagent model selection and hook enforcement
  remain unverified.
- The reader's compliance with harness-specific deny rules, such as a
  secrets-file deny rule, still needs a live check. Do not rely on Shunt to
  enforce those rules.
- Windows without Git Bash cannot run the shell hooks. Without `jq`, Claude
  Code and Copilot use a deliberately narrow parser; Antigravity's gate and
  the pause guard make no decision.
- Hook formats, model IDs, prices and billing plans change. Run the free
  checks, then the paid live checks and benchmark before release and after
  harness updates.

### Price assumptions

Historical dollar calculations use Anthropic API prices cached on
2026-11-03, not live pricing. The pause guard estimates cache-write cost
using one price per model family:

| Model family | 1-hour cache write, $/million tokens | 5-minute cache write, $/million tokens |
| --- | ---: | ---: |
| Fable | 16 | 10 |
| Opus | 8 | 5 |
| Sonnet | 4 | 2.50 |
| Haiku | 0.20 | 0.125 |

These are rough estimates, not provider-specific invoices. Update
`hooks/pause-guard.sh` when prices change.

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
shunt-explorer/
├── .claude-plugin/
│   ├── marketplace.json     # the marketplace: one plugin, "shunt", at "./"
│   └── plugin.json          # the plugin's name, description and author
├── .github/plugin/          # Copilot CLI's view of the plugin
│   ├── plugin.json          # points Copilot at the folders below and at skills/
│   ├── hooks.json           # runs hooks/gate-copilot.sh on view and bash
│   └── agents/*.agent.md    # generated: the agents with Copilot's model and tool names
├── antigravity/             # Antigravity's plugin folder, installed on its own
│   ├── .antigravity-plugin/plugin.json
│   ├── hooks.json           # the gate on view_file and run_command
│   └── agents/, skills/, hooks/, shunt.toml   # generated copies
├── agents/
│   └── reader.md            # shunt:reader: answers one question about files, on Haiku
├── skills/
│   └── shunt/SKILL.md # when to hand off, how, and the pattern for long output
├── hooks/
│   ├── hooks.json           # registers the hooks with Claude Code
│   ├── gate-core            # the read gate's decision, shared by the three gates below
│   ├── gate-claude.sh       # Claude Code's PreToolUse on Read, Bash, Agent: the gate and agent models
│   ├── gate-copilot.sh      # Copilot's preToolUse on view and bash
│   ├── gate-antigravity.sh  # Antigravity's PreToolUse on view_file and run_command
│   ├── output-claude.sh     # Claude Code's PostToolUse on Bash: saves long output to .shunt/
│   ├── pause-guard.sh       # Claude Code's UserPromptSubmit: the warning before an expensive resume
│   └── config               # sourced by the hooks: reads shunt.toml and yours
├── shunt.toml               # the defaults, documented
├── tests/
│   ├── hooks/run            # hook tests: JSON in, decision out; free, no model
│   ├── live/run             # the whole flow in real sessions; paid, about $0.20
│   ├── fixture/build        # builds the repository that live, evals and bench work in
│   ├── bench/run            # the "reads" evals with and without shunt, per main model; paid
│   └── bench/copilot        # the same prompts in Copilot CLI, in AI credits; paid
├── evals/<case>/            # cases for `claude plugin eval`
│   ├── case.yaml            # the task, its tools and its graders
│   └── fixture.sh           # a link to tests/fixture/build, run as the case's scaffold
├── scripts/
│   ├── build-harnesses.sh   # writes the Copilot and Antigravity copies from the files above
│   └── profile-sessions.py  # where your own sessions spend tokens
├── AGENTS.md                # rules for agents working on this repository
├── CLAUDE.md                # imports AGENTS.md
└── README.md
```

The Claude Code files are the source of truth. After changing an agent, the skill, a hook that Antigravity uses (`gate-antigravity.sh`, `gate-core`, `config`) or `shunt.toml`, run `scripts/build-harnesses.sh`; `tests/hooks/run` fails until you do.

## How hooks, tests and evals are used

- **Hooks** are part of the plugin. Claude Code runs them as shell commands at fixed events, as `hooks/hooks.json` says: `gate-claude.sh` before every Read, Bash and Agent call, `output-claude.sh` after every Bash call, and `pause-guard.sh` when you send a prompt. Each gets the event as JSON on stdin and answers with JSON on stdout, or with nothing to stay out of the way. You don't run them yourself.
- **Tests** are for working on the plugin, and Claude Code never loads them. `tests/hooks/run` feeds the hooks fixed JSON inputs and checks their decisions, with and without `jq`; it's free and takes seconds, so run it after every change. `tests/live/run` checks the whole flow in real headless sessions: the gate's denial, the reader on its model, a model from your settings, and the pause guard. It costs money, so run it before a release or after a Claude Code update. Run it outside Claude Code's sandbox.
- **Evals** measure behaviour rather than check it: does the main model hand off when it should, and not when it shouldn't, and what does that save? `claude plugin eval` runs each case in `evals/` several times, with shunt and without it, and grades each run. Positive cases cover a large document summary, a large module overview, extracting failures from a large log, and a broad repository overview. Negative cases cover a one-line fix, a rename, a small file, an exact section edit, tests from a pattern, a lookup across small files, and debugging a known failure. A routing grader checks whether the main model called the reader; it counts only in the run with shunt. Another grader checks the answer or the changed files, in both runs. Cases tagged `reads` only read; cases tagged `edits` also change files.
- **The benchmark**, `tests/bench/run`, runs the `reads` cases with and without shunt for each main model you name, and prints the mean cost and quality score of each case. Cost varies with the model, cases and run count. `tests/bench/copilot` runs the same prompts in Copilot CLI and prints AI credits, without grading the answers.

## Extending

Keep the plugin read-only. Improve the reader's question-and-citation contract in `agents/reader.md`, routing in `skills/shunt/SKILL.md`, and the shared read decision in `hooks/gate-core`. Keep harness-specific input and output in its gate script, add focused hook tests or routing evals, and regenerate the harness copies.

## Development

```sh
sh tests/hooks/run          # hook tests, with and without jq; free
sh tests/live/run           # the whole flow in real sessions; paid, outside the sandbox
sh tests/live/run copilot copilot-direct # Copilot-only live checks; paid
claude plugin validate .
scripts/profile-sessions.py # where your own sessions spend tokens

# evals and benchmark: paid, outside the sandbox
claude plugin eval . --scaffold --allow-tools Write Edit --no-publish --model opus
claude plugin eval . --scaffold --no-publish --model opus --tag reads
sh tests/bench/run opus opusplan sonnet
sh tests/bench/copilot claude-sonnet-5.5   # Copilot CLI, in AI credits
```

`--scaffold` lets each case build its fixture repository; without it, a case starts in an empty directory. `--allow-tools Write Edit` lets the `edits` cases change files. If your organization's managed settings set `allowManagedPermissionRulesOnly`, Claude Code ignores that grant, the edits are refused, and the `edits` cases can only be graded on routing: run `--tag reads` there. `--no-publish` keeps the report on your machine; without it, the report is published to claude.ai when your account supports that.

`claude plugin test` doesn't apply: it runs the TypeScript tests of mods, and shunt's hooks are shell commands, which Copilot and Antigravity can run too.

The fixture's `docs/PLAN.md` is built from the frozen
`tests/fixture/large-doc.md`, independently of this README. Keep it unchanged
unless intentionally revising the eval inputs and their graders.

## Background and references

Inspired by [Spotify's Shunt](https://github.com/spotify/portal-ai-plugins/tree/main/plugins/shunt):
keep large reads outside the main context, use hooks as guardrails, and test
both delegation and non-delegation. This implementation uses native
subagents instead of Spotify Portal, estimates tokens from bytes rather
than lines, and defers to normal permissions instead of approving reads.

Harness references (reviewed in November 2026; behavior can change):

- Claude Code [subagents](https://code.claude.com/docs/en/sub-agents),
  [hooks](https://code.claude.com/docs/en/hooks),
  [permissions](https://code.claude.com/docs/en/permissions), and
  [plugins](https://code.claude.com/docs/en/plugins).
- Copilot CLI [plugins](https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-plugin-reference),
  [custom agents](https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/create-custom-agents-for-cli),
  [hooks](https://docs.github.com/en/copilot/reference/hooks-reference), and
  [changelog](https://github.com/github/copilot-cli/blob/main/changelog.md).
  and [usage-based billing FAQ](https://github.com/orgs/community/discussions/197089).
- Antigravity [plugins](https://antigravity.google/docs/build-plugins/),
  [subagents](https://antigravity.google/docs/subagents/), and
  [hooks](https://antigravity.google/docs/hooks/).
