# Shunt

A multi-harness plugin that hands bulk reading to a cheaper model. README.md has the design rationale, layout and limitations; COSTS.md has the measurements; `shunt.toml` documents the settings.

## Rules

- The plugin works on a bare harness: no other plugins, no CLAUDE.md, no settings are assumed present alongside. Don't depend on anything else being installed.
- The Claude Code files are the source of truth. Run `scripts/build-harnesses.sh` after changing them; `tests/hooks/run` fails while a Copilot or Antigravity copy is out of date.
- Harness details (input fields, tool names, output format, wording) stay in that harness's gate script; the decision stays in `gate-core`. Each gate script sets `SHUNT_HARNESS`, which picks its `[env.<harness>]` settings.
- Hooks deny or block, or print nothing and exit 0. The output hook is the one that replaces a result, and only after the command has run; the nudge hook only adds a note after a tool has run. The one `allow` is the gate's Agent branch, which changes the model of a call to shunt's own agents; never add another, since an `allow` skips the user's permission prompt.
- A hook that hits anything unexpected makes no decision.
- The hooks only watch the main conversation; subagent calls (with an `agent_id`) pass.
- A new setting goes into `shunt.toml` with a comment, is read with `shunt_get`, and gets a case in `tests/hooks/run`. The reader file's `model:` must match `shunt.toml`'s `[env.claude-code]` default; the tests check it.
- Never change the user's settings or other agents' models from the plugin. Offer such steps in the README instead.
- Agent and skill descriptions say plainly when to use them and when not. Avoid MUST and CRITICAL; current models over-apply them. Don't put ": " in a description: it isn't valid YAML.
- Agent bodies and the skill name no harness's tools, so the copies work everywhere.
- Paid checks (`tests/live/run`, `tests/bench/*`, `claude plugin eval`) run only when the user asks for that run, after you state its estimated cost. After a change, run the free checks only.
- Fixtures are deterministic: change them in `tests/fixture/build` or `tests/fixture/public`, not in a case. An eval case is a `case.yaml` and a `fixture.sh` link to one of them, tagged `reads` or `edits`, and `public` if it uses the public fixture. Nothing else goes in `evals/`.

## Checks

```sh
sh tests/hooks/run                  # hook tests, with and without jq
shellcheck -x -s sh hooks/gate*.sh hooks/output-claude.sh hooks/nudge-claude.sh hooks/gate-core hooks/pause-guard.sh hooks/config tests/*/run tests/bench/copilot tests/fixture/build tests/fixture/public scripts/build-harnesses.sh
claude plugin validate .            # manifests, agents, skill
sh tests/live/run                   # paid, only when asked; outside Claude Code's sandbox
claude plugin eval . --scaffold --allow-tools Write Edit --no-publish --model opus   # paid, only when asked; outside the sandbox
```
