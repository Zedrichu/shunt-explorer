# Costs

Where shunt saves money, and the measurements behind its defaults. The metric is cost per completed task at equal quality. The samples are not a guarantee.

## Why reading costs

A tool result of `F` tokens that stays in the context for `R` more turns costs roughly `F × (cache-write price + R × cache-read price)`. A short cited answer from a cheap reader costs a fraction of that. A double read (the main model reads the file anyway, to edit it), an unneeded hand-off, or a main model as cheap as the reader can erase the saving.

## Cheaper levers first

These need no plugin. The shares are from the session profile below.

- **Compact or clear before a long break.** The prompt cache lasts an hour. After that, your next prompt writes the whole context to the cache again: 22% of that bill. Run `/compact` before you leave, or `/clear` when you come back to a new task. Shunt's pause guard reminds you.
- **Use Sonnet for routine work.** Sonnet 5.5 costs half of Opus 5.5 on every token.
- **Lower the effort** when a task doesn't need deep thinking. Thinking is billed as output.
- **Ask for quiet commands.** Command output stays in the context for every later turn, and most of it is short. Add this to your `CLAUDE.md`; shunt doesn't edit it for you.

  ```markdown
  ## Command output
  Run commands in their quiet form, and filter output you need only part of:
  tests that report only failures (`pytest -q`, `npm test --silent`), quiet builds
  (`mvn -q`, `gradle -q`, `cargo build -q`, `dotnet build -v q`), `git log --oneline -n 20`,
  `git status --short` and `git diff --stat` before a full diff.
  ```
- **Run Explore on Haiku.** Claude Code's built-in Explore agent runs on your main model. To opt in to a Haiku override in every project, run `sh scripts/install-explore-haiku.sh`. It will not overwrite an existing `~/.claude/agents/Explore.md`.

## Session profile

`scripts/profile-sessions.py` priced 33 Claude Code sessions with 1,782 model calls from one developer, 2026-10-28 to 2026-11-27; 97% of the cost was on Opus 5.5. Its total matched the harness's own cost record within 0.2%. This was human-paced work, not an autonomous large-repository workload.

| Cost line | Share of the bill |
| --- | --- |
| Output | 19%, including 6% thinking |
| Cache writes | 49%, including 22% rewriting context after long pauses |
| Cache reads | 32% |

Tool results were about 32% of the cost. Gating file reads could shift about 2% of the bill. Claude Code already caps most command output: it moves successful output over about 30,000 characters to a file, and cuts a failing command's output to about 10,000 ([tools reference](https://code.claude.com/docs/en/tools-reference#output-limits)). The output hook covers successful output of 6k to 12k tokens, about another 2%, and build and test logs from 3k ([why](#command-output-logs-and-reads)).

## Benchmark

Opus 5.5 as the main model, ten runs per arm, on 2026-12-02. Seven tasks run on the synthetic fixture, four on pinned public code (`tests/fixture/public`). A judge model graded the answers. Costs are means per task.

The arm without shunt and the first arm with it ran together (`SHUNT_BENCH_RUNS=10 tests/bench/run opus`, $38.65). The second arm with shunt ran after the skill and reader descriptions named code questions and the nudge hook was added (`claude plugin eval . --tag reads --ablation none --runs 10`, $14.02).

| Task | Without | With, first | With, now | Saving now | Hand-offs, first → now |
| --- | ---: | ---: | ---: | ---: | --- |
| Summarize a 24k-token document | $0.28 | $0.09 | $0.10 | 66% | 10 → 10 |
| Trace a command across the Changesets monorepo | $0.42 | $0.42 | $0.20 | 54% | 0 → 10 |
| Explain every source file | $0.28 | $0.15 | $0.14 | 50% | 3 → 9 |
| Overview of a 22k-token module | $0.26 | $0.16 | $0.16 | 41% | 9 → 8 |
| Overview of Django's `query.py`, 42k tokens | $0.26 | $0.24 | $0.17 | 33% | 3 → 10 |
| Find WAL checkpointing in SQLite's 9 MB `sqlite3.c` | $0.16 | $0.17 | $0.15 | 8% | 0 → 0 |
| Diagnose a 38k-token failing test log | $0.08 | $0.08 | $0.08 | 0% | 0 → 0 |
| Explain redirects in requests' `sessions.py`, 12k tokens | $0.17 | $0.17 | $0.17 | -1% | 0 → 0 |
| Debug failing tests | $0.13 | $0.13 | $0.13 | -4% | 0 → 0, as intended |
| Small-file lookup | $0.05 | $0.05 | $0.05 | -4% | 0 → 0, as intended |
| Lookup across three small files | $0.06 | $0.06 | $0.06 | -5% | 0 → 0, as intended |
| **Seven synthetic** | **$1.14** | **$0.72** | **$0.72** | **37%** | |
| **Four public** | **$1.01** | **$1.00** | **$0.69** | **32%** | |
| **All eleven** | **$2.15** | **$1.72** | **$1.40** | **35%** | |

Shunt saves when the main model hands off, and it hands off when it expects a long read. With the first descriptions, which spoke of bulk reading, Opus treated questions about code as its own search work: on real code it searched and read ranges, which the gate lets through, and rarely loaded the skill. Once the descriptions named how code works and flows across files, it handed off the monorepo trace and the Django overview every time, and the source-file tour nine times in ten. Questions that point at one place in a large file, such as a function in SQLite or redirects in `sessions.py`, stay with the main model, which finds them in a few searches; little reading reaches its context, so there is little to save. The small and debugging tasks cost a few percent more, for the skill's description in the context, and never handed off.

All 110 answers with the new descriptions passed the judge; in the first comparison, 3 in 220 failed, each a borderline call. Runs of three misled: the failing log saved 62% in one such run and 0% in the next. The two arms with shunt ran apart, so the "now" column compares across runs; the arm without shunt varied little within its ten runs. With Haiku as the main model, an earlier run saw no saving.


- **The nudge on its own.** The second arm changed the descriptions and added the nudge together. The nudge fires after four searches and reads in a row, so it can only change the tail of a task.
- **The output hook.** `tests/bench/run --output` runs two verbose build/test cases with `--allow-tools Bash --verbose`. Its synthetic logs put the useful result at the end and, for tests, failures earlier in the file.
- **Long sessions.** `tests/bench/run --multi-turn` compares one initial large read followed by ten separate prompts in a resumed session. It reports session costs using the local profiler; one run per arm by default.
- **Nudge ablation.** `tests/bench/run --nudge-ablation` pairs `nudge_after = 0` with `4` on the same read cases, reporting per-case cost and score plus total elapsed time. Wall time includes model and runner variability, so it is only a rough check of hook overhead.

## Why 6k tokens

A hand-off pays from about 2k tokens, so cost doesn't set the threshold; double reads do. In the session profile, 43–62% of the files read whole at 2k–8k tokens were edited afterwards. So the gate tells editing from exploring rather than avoiding both with a high threshold: a file with uncommitted changes passes, the skill has the main model decide before a large read, and the denial routes exploration to the reader or editing to a narrow search-and-read.

6k tokens is about 300 to 375 lines of code (16 to 20 tokens a line, measured here and in the fixture), near Spotify's shunt's 350 lines; prose and logs are denser, at 200 to 250 lines. The estimate is `bytes × 2 / 5`, from about 2.5 characters per token in observed tool output. A denial directs exploration to the reader and editing to Grep plus a narrow Read slice; it no longer suggests bypassing the gate with a whole-file limit.

## Command output: logs and reads

The output hook shows the last 30 lines, which suits logs whose result is at the end: builds, test runs, installs. Most output is not like that. In a profile of 90 days to 2026-12-08 (eval runs included), 95 successful main-thread commands printed 2.5k to 6k tokens, and 4 were builds or test runs; the rest were file prints (`sed -n`, `cat`, `head`), searches and `git show`, `diff` and `log`, where the output is the answer. Of the 20 that printed 6k to 12k, 13 were file prints. Cutting those to their tail makes the model read the saved file back, an extra call on top of the output.

So the hook judges the command by its last part after `cd … &&`, any `VAR=value` prefix, its path and `python -m`. A build or test (`pytest`, `mvn`, `gradle`, `make`, `npm test`, `cargo build`, `dotnet test` and the like) is cut from `log_min_tokens`, 3k: its last lines and a note are about 1k tokens. A read (`cat`, `sed`, `grep`, `rg`, `find`, `jq`, `gh`, `git diff`, `show`, `log`) is never cut. A command it doesn't know, or one piped into a filter, is cut from `output_min_tokens`, 6k; a final pass-through `| tee …` keeps the upstream classification. It leaves output alone when its last 30 lines would be half of it or more. In that profile the log threshold would have changed 4 outputs, so the saving depends on how much your sessions build and test.

## Prices

Anthropic API list prices as of 2026-11-03. The pause guard's cache-write prices are in `hooks/pause-guard.sh` and the profiler's in `scripts/profile-sessions.py`; update both when prices change.
