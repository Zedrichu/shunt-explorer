# Costs

Where shunt saves money, and the measurements behind its defaults. The metric is cost per completed task at equal quality. The samples are not a guarantee.

## Why reading costs

A tool result of `F` tokens that stays in the context for `R` more turns costs roughly `F × (cache-write price + R × cache-read price)`. A short cited answer from a cheap reader costs a fraction of that. A double read (the main model reads the file anyway, to edit it), an unneeded hand-off, or a main model as cheap as the reader can erase the saving.

## Cheaper levers first

These need no plugin. The shares are from the session profile below.

- **Compact or clear before a long break.** The prompt cache lasts an hour. After that, your next prompt writes the whole context to the cache again: 22% of that bill. Run `/compact` before you leave, or `/clear` when you come back to a new task. Shunt's pause guard reminds you.
- **Use Sonnet for routine work.** Sonnet 5.5 costs half of Opus 5.5 on every token.
- **Lower the effort** when a task doesn't need deep thinking. Thinking is billed as output.
- **Run Explore on Haiku.** Claude Code's built-in Explore agent runs on your main model. To run it on Haiku in every project, save this as `~/.claude/agents/Explore.md`; shunt doesn't change your setup for you.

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

## Session profile

`scripts/profile-sessions.py` priced 33 Claude Code sessions with 1,782 model calls from one developer, 2026-10-28 to 2026-11-27; 97% of the cost was on Opus 5.5. Its total matched the harness's own cost record within 0.2%. This was human-paced work, not an autonomous large-repository workload.

| Cost line | Share of the bill |
| --- | --- |
| Output | 19%, including 6% thinking |
| Cache writes | 49%, including 22% rewriting context after long pauses |
| Cache reads | 32% |

Tool results were about 32% of the cost. Gating file reads could shift about 2% of the bill. Claude Code already caps most command output: it moves successful output over about 30,000 characters to a file, and cuts a failing command's output to about 10,000 ([tools reference](https://code.claude.com/docs/en/tools-reference#output-limits)). The output hook covers successful output of 6k to 12k tokens, about another 2%.

## Benchmark

Opus 5.5 as the main model, three runs per arm, with and without shunt, on the fixture repository; `tests/bench/run opus` on 2026-12-01. A judge model graded the answers; the run cost $7.08.

| Task | Without | With | Saving | Reader hand-offs |
| --- | ---: | ---: | ---: | --- |
| Summarize a 24k-token document | $0.28 | $0.09 | 66% | 3/3 |
| Explain every source file | $0.28 | $0.15 | 45% | 1/3 |
| Overview of a 22k-token module | $0.26 | $0.15 | 41% | 3/3 |
| Diagnose a 38k-token failing test log | $0.08 | $0.08 | 0% | 0/3 |
| Debug failing tests | $0.13 | $0.14 | -3% | 0/3, as intended |
| Small-file lookup | $0.05 | $0.05 | -4% | 0/3, as intended |
| Lookup across three small files | $0.06 | $0.06 | -4% | 0/3, as intended |
| **All seven** | **$1.13** | **$0.72** | **36%** | |

Every answer passed the judge in both arms. The source-file tour saved 45% with one hand-off in three: the gate made the main model read selectively. The small and debugging tasks cost a few percent more, for the skill's description in the context. A run before the 6k threshold and the output hook gave 34%, within the noise of three runs. With Haiku as the main model, an earlier run saw no saving.

Not measured:

- **The 6k threshold.** The fixture has no files between 6k and 16k tokens.
- **The output hook.** Eval cases get Bash only with `--allow-tools Bash`, where the eval's Bash sandbox can start. The hook has hook tests only.
- **Long sessions.** A fixture task is one prompt; in a long session, every later turn pays again for what a read added.

## Why 6k tokens

A hand-off pays from about 2k tokens, so cost doesn't set the threshold; double reads do. In the session profile, 43–62% of the files read whole at 2k–8k tokens were edited afterwards. So the gate tells editing from exploring rather than avoiding both with a high threshold: a file with uncommitted changes passes, the skill has the main model decide before a large read, and the denial gives the line count so a whole read with a limit takes one more call.

6k tokens is about 300 to 375 lines of code (16 to 20 tokens a line, measured here and in the fixture), near Spotify's shunt's 350 lines; prose and logs are denser, at 200 to 250 lines. The estimate is `bytes × 2 / 5`, from about 2.5 characters per token in observed tool output. Raise `read_min_tokens` if denials cost more round trips than the reads they save.

## Prices

Anthropic API list prices as of 2026-11-03. The pause guard's cache-write prices are in `hooks/pause-guard.sh` and the profiler's in `scripts/profile-sessions.py`; update both when prices change.
