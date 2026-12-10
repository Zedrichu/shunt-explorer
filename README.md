# Shunt

A plugin for Claude Code, GitHub Copilot CLI and Antigravity that keeps bulk reading out of your expensive model's context. It hands large files, directories and logs to a cheap read-only subagent, and the main model gets back a short answer with `path:line` citations. Edits, debugging and code generation stay with the main model.

What it saves, and the measurements behind it: [COSTS.md](COSTS.md).

## What it does

| Part | Harness | What it does |
| --- | --- | --- |
| `shunt:reader` agent | all | Reads files, a directory, a log or a diff on a cheap model and answers one question with citations. It has no write or shell tools. |
| `shunt` skill | all | Tells the main model when to hand off, when not, and how. |
| Read gate | all | Denies a whole read of a text file over about 6k tokens (~350 lines of code) with `Read` or a plain `cat`, `bat`, `less` or `more`, and a `head` or `tail` that would print that much. The denial points to the reader for exploring, or to a ranged read for editing. Ranged reads, files with uncommitted changes and subagents' reads pass. |
| Output hook | Claude Code | Saves a successful build or test log from 3k tokens, or other command output from 6k, to `.shunt/`, and shows the model its last 30 lines and the file's path. Reads such as `cat`, `sed`, `grep` and `git diff` are never cut. Claude Code already moves output over 12k tokens to a file. |
| Nudge | Claude Code | After 4 searches and reads in a row with no edit or hand-off, suggests the reader once. It never denies. |
| Pause guard | Claude Code | After an hour's pause in a session of over 50k tokens, stops your next prompt once and says what resuming costs. Send it again to go on. |

The hooks deny or stay silent, so your permission rules still apply. The one exception: when your settings pick another model for the reader, the gate approves that call to change its model. The gate is a guardrail, not access control: pipes, `head -c`, `tail -f` and anything it doesn't recognise pass. Shunt adds no service, credentials or telemetry.

## Install
<details open>
<summary><strong>Claude Code</strong></summary>

```sh
claude plugin marketplace add Zedrichu/shunt-explorer
claude plugin install shunt@shunt-explorer
```

</details>


<details>
<summary><strong>Copilot CLI</strong></summary>

```sh
copilot plugin install Zedrichu/shunt-explorer
```

Copilot runs a plugin's hooks only in a folder you trust: answer its prompt, or pass `--trust-folder` with `-p`. On premium-request billing a prompt costs the same whatever happens inside it, so shunt saves nothing there.
</details>

<details>
<summary><strong>Antigravity</strong></summary>
Antigravity installs its own folder:

```sh
agy plugin install  https://github.com/Zedrichu/shunt-explorer.git --path antigravity
```

The Antigravity version is built from its documentation and recorded inputs, and hasn't run in Antigravity yet.
</details>


To try a clone without installing: `claude --plugin-dir .` or `copilot --plugin-dir .`.

Requirements:

- A POSIX shell: macOS, Linux, WSL, or Git Bash on Windows. Without one, only the agent and the skill work.
- `jq`, recommended. Without it, the Claude Code and Copilot gates use a narrow parser that skips unusual input, and the other hooks stay silent.
- On Bedrock, Vertex or a gateway, set `ANTHROPIC_DEFAULT_HAIKU_MODEL` to the Haiku model ID there.

## Settings

None are needed. [`shunt.toml`](shunt.toml) holds and documents the defaults like cheapest models per harness and token threshold; to change one, put that key in `~/.claude/shunt.toml`. `SHUNT_OFF=1` turns shunt off for a session.

## Optional: run Explore on Haiku

Claude Code's built-in Explore agent runs on your main model. To run it on Haiku instead,
save this agent as `~/.claude/agents/Explore.md` or run `sh scripts/install-explore-haiku`. 
It will not overwrite an existing `~/.claude/agents/Explore.md` and shunt won't do it
automatically to change your own setup.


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

## Layout

The repository is both the marketplace and its one plugin. The Claude Code files are the source of truth; `scripts/build-harnesses.sh` writes the Copilot and Antigravity copies from them.

```text
shunt-explorer/
├── .claude-plugin/          # plugin.json, and marketplace.json listing this plugin
├── .github/plugin/          # Copilot: plugin.json, hooks.json, generated agents
├── antigravity/             # Antigravity's plugin folder: manifest, hooks.json, generated copies
├── agents/reader.md         # shunt:reader
├── skills/shunt/SKILL.md    # when and how to hand off
├── hooks/
│   ├── hooks.json           # Claude Code's hook registrations
│   ├── gate-core            # the read gate's decision
│   ├── gate-claude.sh       # the gate per harness: its input and output format
│   ├── gate-copilot.sh
│   ├── gate-antigravity.sh
│   ├── output-claude.sh     # the output hook
│   ├── nudge-claude.sh      # the nudge
│   ├── pause-guard.sh       # the pause guard
│   └── config               # reads shunt.toml and yours
├── shunt.toml               # the default settings
├── evals/<case>/            # cases for claude plugin eval: case.yaml and a fixture.sh link
├── tests/
│   ├── hooks/run            # hook tests
│   ├── live/run             # live checks in real sessions
│   ├── bench/run            # evals and paired hook benchmarks in Claude Code
│   ├── bench/multi-turn     # resumed-session benchmark across follow-up prompts
│   ├── bench/copilot        # the benchmark prompts in Copilot CLI
│   ├── fixture/build        # builds the synthetic repository that evals, live checks and benchmark use
│   └── fixture/public       # pinned public code: SQLite, Django, requests, the Changesets monorepo
├── scripts/
│   ├── build-harnesses.sh   # writes the Copilot and Antigravity copies
│   ├── install-explore-haiku.sh # optional Explore override installer
│   └── profile-sessions.py  # where your own sessions spend tokens
├── AGENTS.md                # rules for agents working here; CLAUDE.md imports it
└── COSTS.md                 # measurements and the reasons behind the defaults
```

## Test and evaluate

Free, after every change:

```sh
sh tests/hooks/run                 # hook tests, with and without jq
shellcheck -x -s sh hooks/gate*.sh hooks/output-claude.sh hooks/nudge-claude.sh hooks/gate-core hooks/pause-guard.sh hooks/config tests/*/run tests/bench/copilot tests/bench/multi-turn tests/fixture/build tests/fixture/public scripts/build-harnesses.sh scripts/install-explore-haiku.sh
claude plugin validate .
scripts/profile-sessions.py --selftest
```

Paid, before a release and after harness updates; run them outside Claude Code's sandbox:

```sh
sh tests/live/run                  # the gate, reader model, pause guard and Copilot in real sessions
claude plugin eval . --scaffold --allow-tools Write Edit --no-publish --model opus
sh tests/bench/run opus sonnet     # the "reads" cases with and without shunt
sh tests/bench/run --multi-turn    # one large read and ten resumed follow-up prompts
sh tests/bench/run --nudge-ablation # nudge_after=0 vs 4 on the read cases
sh tests/bench/run --output        # verbose build/test cases with Bash and output gating
sh tests/bench/copilot             # the same prompts in Copilot CLI, in AI credits
```

The eval cases in `evals/` check that the main model hands off when it should (large documents, modules, logs, a repository tour) and not when it shouldn't (debugging, edits, small files). Each run is also graded on its answer or changed files, with and without shunt. Cases are tagged `reads`, `edits` or `output`; those tagged `public` run on pinned public code, a monorepo and files of 12k tokens to 9 MB, downloaded once into `~/.cache/shunt-fixtures`.

- `--scaffold` builds each case's fixture repository; `--allow-tools Write Edit` lets the `edits` cases change files. Where managed settings set `allowManagedPermissionRulesOnly`, that grant is ignored: run `--tag reads` there.
- `--tag output --allow-tools Bash --verbose` runs the two build/test log cases through the output hook.
- `--no-publish` keeps the report on your machine.

## References

Inspired by [Spotify's Shunt](https://github.com/spotify/portal-ai-plugins/tree/main/plugins/shunt), with native subagents instead of Spotify Portal, a token threshold instead of lines, and no hook approvals. Harness documentation, reviewed in November and December 2026:

- Claude Code: [subagents](https://code.claude.com/docs/en/sub-agents), [hooks](https://code.claude.com/docs/en/hooks), [permissions](https://code.claude.com/docs/en/permissions), [plugins](https://code.claude.com/docs/en/plugins), [tools](https://code.claude.com/docs/en/tools-reference).
- Copilot CLI: [plugins](https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-plugin-reference), [custom agents](https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/create-custom-agents-for-cli), [hooks](https://docs.github.com/en/copilot/reference/hooks-reference), [usage-based billing](https://github.com/orgs/community/discussions/197089).
