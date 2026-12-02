# Shunt

A multi-harness plugin that hands bulk reading to a cheaper model. README.md holds the design rationale, measurements and limitations; read the section you need.

## Layout

- `.claude-plugin/`: `plugin.json`, and `marketplace.json` with this repository as its one plugin.
- `.github/plugin/`: Copilot's manifest and hook file, and generated agents. `antigravity/`: Antigravity's own plugin folder, mostly generated.
- `scripts/build-harnesses.sh`: writes the Copilot and Antigravity copies from the Claude Code files, which are the source of truth; `tests/hooks/run` fails while a copy is out of date.
- `agents/reader.md`: the cheap read-only subagent (`shunt:reader`).
- `skills/shunt/SKILL.md`: when to hand off and how, and the pattern for long command output.
- `hooks/`: `gate-core` holds the read gate's decision; `gate-claude.sh` (Claude Code), `gate-copilot.sh` and `gate-antigravity.sh` each read their harness's hook input, call it, and answer in their harness's format. `output-claude.sh` is Claude Code's PostToolUse hook that saves long command output to `.shunt/`, `nudge-claude.sh` the one that suggests the reader after a run of searches and reads, and `pause-guard.sh` its UserPromptSubmit hook. `hooks.json` registers Claude Code's four hooks. The hooks source `config` for the settings.
- `shunt.toml`: the defaults, documented. Users override keys in `~/.claude/shunt.toml` or `$SHUNT_CONFIG`.
- `tests/hooks/run`: hook tests, free, no model. `tests/live/run`: the whole flow in real sessions, paid.
- `tests/fixture/build`: builds the synthetic fixture repository that the live checks, the evals and the benchmark work in. `tests/fixture/public`: pinned public code (SQLite, Django, requests, the Changesets monorepo), downloaded once into a cache. Both are deterministic; change a fixture there, not in a case.
- `evals/<case>/`: cases for `claude plugin eval`, each a `case.yaml` and `fixture.sh`, a link to one of the fixture builders that the case runs as its scaffold. Tag a case `reads` or `edits`, and `public` if it uses the public fixture. Don't put other files in `evals/`; results go to `evals/results/`, which git ignores.
- `tests/bench/run`: the `reads` cases with and without shunt, per main model; paid. `tests/bench/copilot`: the same prompts in Copilot CLI, in AI credits.
- `scripts/profile-sessions.py`: profiles where your own sessions spend tokens; a development tool.

## Rules

- The plugin works on a bare harness: no other plugins, no CLAUDE.md, no settings are assumed present alongside. Don't depend on anything else being installed.
- Harness details (input fields, tool names, output format, wording) stay in that harness's gate script; the decision stays in `gate-core`. Each gate script sets `SHUNT_HARNESS`, which picks its `[env.<harness>]` settings.
- Hooks deny or block, or print nothing and exit 0. The output hook is the one that replaces a result, and only after the command has run; the nudge hook only adds a note after a tool has run. The one `allow` is the gate's Agent branch, which changes the model of a call to shunt's own agents; never add another, since an `allow` skips the user's permission prompt.
- A hook that hits anything unexpected makes no decision.
- The gate only watches the main conversation; subagent calls (with an `agent_id`) pass.
- A new setting goes into `shunt.toml` with a comment, is read with `shunt_get`, and gets a case in `tests/hooks/run`. The reader file's `model:` must match `shunt.toml`'s `[env.claude-code]` default; the tests check it.
- Never change the user's settings or other agents' models from the plugin. Offer such steps in the README instead.
- Agent and skill descriptions say plainly when to use them and when not. Avoid MUST and CRITICAL; current models over-apply them. Don't put ": " in a description: it isn't valid YAML, and Copilot's and Antigravity's parsers reject it.
- Agent bodies and the skill name no harness's tools, so the copies work everywhere.

## Checks

```sh
sh tests/hooks/run                  # hook tests, with and without jq
shellcheck -x -s sh hooks/gate*.sh hooks/output-claude.sh hooks/nudge-claude.sh hooks/gate-core hooks/pause-guard.sh hooks/config tests/*/run tests/bench/copilot tests/fixture/build tests/fixture/public scripts/build-harnesses.sh
claude plugin validate .            # manifests, agents, skill
scripts/profile-sessions.py --selftest
sh tests/live/run                   # paid; outside Claude Code's sandbox
claude plugin eval . --scaffold --allow-tools Write Edit --no-publish --model opus   # paid; outside the sandbox
```
