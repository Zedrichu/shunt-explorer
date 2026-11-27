# Shunt

A Claude Code plugin (Copilot and Antigravity follow in later phases) that hands bulk reading and pattern-following code to a cheap model. PLAN.md holds the analysis, the design and the phases; read the section you need, not the whole file.

## Layout

- `.claude-plugin/`: `plugin.json`, and `marketplace.json` with this repository as its one plugin.
- `agents/reader.md`, `agents/writer.md`: the cheap subagents (`shunt:reader`, `shunt:writer`).
- `skills/shunt/SKILL.md`: when to hand off and how, and the pattern for long command output.
- `hooks/hooks.json`: registers `hooks/gate.sh` (PreToolUse on Read, Bash and Agent) and `hooks/pause-guard.sh` (UserPromptSubmit). Both source `hooks/config`.
- `shunt.toml`: the defaults, documented. Users override keys in `~/.claude/shunt.toml` or `$SHUNT_CONFIG`.
- `tests/hooks/run`: hook tests, free, no model. `tests/live/run`: the whole flow in real sessions, paid.
- `evals/`: reserved for `claude plugin eval` cases (Phase 2); don't put other files there.
- `scripts/profile-sessions.sh`: the Phase 0 profiler, a development tool.

## Rules

- The plugin works on a bare harness: no other plugins, no CLAUDE.md, no settings. Don't depend on anything else being installed.
- Hooks are POSIX `sh`. They use `jq` when it's there; the gate falls back to `sed`, and the pause guard stays silent without it.
- Hooks deny or block, or print nothing and exit 0. The one `allow` is the gate's Agent branch, which changes the model of a call to shunt's own agents; never add another, since an `allow` skips the user's permission prompt.
- A hook that hits anything unexpected makes no decision.
- The gate only watches the main conversation; subagent calls (with an `agent_id`) pass.
- A new setting goes into `shunt.toml` with a comment, is read with `shunt_get`, and gets a case in `tests/hooks/run`. The agent files' `model:` must match `shunt.toml`'s `[env.claude-code]` defaults; the tests check it.
- Never change the user's settings or other agents' models from the plugin. Offer such steps in the README instead.
- Agent and skill descriptions say plainly when to use them and when not. Avoid MUST and CRITICAL; current models over-apply them.

## Checks

```sh
sh tests/hooks/run                  # hook tests, with and without jq
shellcheck -x -s sh hooks/gate.sh hooks/pause-guard.sh hooks/config tests/hooks/run tests/live/run
claude plugin validate .            # manifests, agents, skill
scripts/profile-sessions.sh --selftest
sh tests/live/run                   # paid; outside Claude Code's sandbox
```

`claude plugin test` is for mods (hooks written as a TypeScript module) and has nothing to run here: shunt's hooks are shell commands, so they also work in Copilot and Antigravity.
