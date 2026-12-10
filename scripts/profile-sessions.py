#!/usr/bin/env python3
"""Profiler: where do agent sessions spend tokens, and how much of it is reading?

Reads Claude Code transcripts (~/.claude/projects) and GitHub Copilot CLI session logs
(~/.copilot/session-state). Prints totals only: never paths, prompts, commands or code.

usage: profile-sessions [--days N] [--claude DIR] [--copilot DIR] [--analytics [JSONL]] [--selftest]
"""
import json, os, sys, time, statistics, argparse, math
from datetime import datetime
from collections import defaultdict

# $ per MTok: input, 5-minute cache write, 1-hour cache write, cache read, output.
PRICES = {
    "claude-fable-5-2":  (8.00, 10.00, 16.00, 0.20, 40.00),
    "claude-opus-5-5":   (4.00,  5.00,  8.00, 0.20, 20.00),
    "claude-opus-5":     (5.00,  6.25, 10.00, 0.50, 25.00),
    "claude-sonnet-5-5": (2.00,  2.50,  4.00, 0.10, 10.00),
    "claude-sonnet-5":   (2.00,  2.50,  4.00, 0.20, 10.00),
    "claude-haiku-5-5":  (0.10, 0.125,  0.20, 0.01,  0.50),  # prompts <= 100k tokens
}
HAIKU_LONG = (0.50, 0.625, 1.00, 0.05, 2.50)                 # Haiku 5.5, prompts > 100k
CHARS_PER_TOKEN = 2.5  # measured on Opus 5.5 transcripts (range 1.7-2.9); calibrate() re-checks it each run
BUCKETS = [(0, 2_000), (2_000, 4_000), (4_000, 8_000), (8_000, 16_000), (16_000, 25_000), (25_000, 10**9)]
EDIT_TOOLS = {"Edit", "Write", "MultiEdit", "NotebookEdit"}
DENIAL = "shunt: that is about"  # start of the read gate's denial, in every version of its wording


def price(model, prompt_tokens):
    if model == "claude-haiku-5-5" and prompt_tokens > 100_000:
        return HAIKU_LONG
    return PRICES.get(model)


def tool_group(name):
    if name.startswith("mcp__"):
        return "MCP"
    return {"Task": "Agent"}.get(name, name)


def bucket(tok):
    for lo, hi in BUCKETS:
        if lo <= tok < hi:
            return f"{lo // 1000}-{hi // 1000}k" if hi < 10**9 else f">{lo // 1000}k"


def denial_outcome(tools):
    """What the main model did in the call after a read-gate denial, from that call's tool uses."""
    names = [n for n, _ in tools]
    if any(n in ("Agent", "Task") and "shunt:reader" in str(i.get("subagent_type")) for n, i in tools):
        return "asked the reader"
    if any(n == "Read" and (i.get("limit") or i.get("offset")) for n, i in tools):
        return "ranged Read"
    if any(n in ("Grep", "Glob", "Bash") for n in names):
        return "search or shell"
    return "other tool" if names else "no tool (answered or stopped)"


def text_len(content):
    """Characters of text in a tool_result's content; images are not counted."""
    if isinstance(content, str):
        return len(content)
    if isinstance(content, list):
        return sum(len(b.get("text", "")) for b in content if isinstance(b, dict) and b.get("type") == "text")
    return 0


def read_jsonl(path):
    with open(path, errors="replace") as f:
        for line in f:
            try:
                yield json.loads(line)
            except ValueError:
                pass


# ---------- Claude Code ----------

def claude_thread(path):
    """One transcript file = one context thread (the main session or one subagent)."""
    usage, order, uses, results, edits, bounds, cost_state, starts = {}, [], {}, [], defaultdict(list), [], None, {}
    index, tool_at, denials = {}, defaultdict(list), []  # call position by message id; tool uses per call
    for r in read_jsonl(path):
        t = r.get("type")
        if t == "assistant":
            m = r.get("message", {})
            mid = m.get("id")
            if not mid or m.get("model") == "<synthetic>" or "usage" not in m:
                continue
            if mid not in usage:
                index[mid] = len(order)
                order.append(mid)
                starts[mid] = r.get("timestamp")
            usage[mid] = (m["model"], m["usage"])  # streamed lines repeat the same usage; keep the last
            for b in m.get("content") or []:
                if b.get("type") == "tool_use":
                    inp = b.get("input") or {}
                    uses[b["id"]] = (b["name"], inp)
                    tool_at[index[mid]].append((b["name"], inp))
                    if b["name"] in EDIT_TOOLS and inp.get("file_path"):
                        edits[inp["file_path"]].append(len(order))
        elif t == "user" and isinstance(r.get("message", {}).get("content"), list):
            for b in r["message"]["content"]:
                if isinstance(b, dict) and b.get("type") == "tool_result":
                    results.append((b.get("tool_use_id"), text_len(b.get("content")), len(order)))
                    if b.get("is_error") and DENIAL in str(b.get("content")):
                        denials.append(len(order))  # the call at this position answers the denial
        elif t == "system" and r.get("subtype") == "compact_boundary":
            bounds.append(len(order))
        elif t == "cost-state":
            cost_state = r
    calls = []
    for mid in order:
        model, u = usage[mid]
        cc = u.get("cache_creation") or {}
        w1h = cc.get("ephemeral_1h_input_tokens", 0)
        cw = u.get("cache_creation_input_tokens", 0)
        prompt = u.get("input_tokens", 0) + cw + u.get("cache_read_input_tokens", 0)
        ts = starts.get(mid)
        calls.append(dict(model=model, inp=u.get("input_tokens", 0), w5=cw - w1h, w1=w1h,
                          t=datetime.fromisoformat(ts.replace("Z", "+00:00")).timestamp() if ts else None,
                          cr=u.get("cache_read_input_tokens", 0), out=u.get("output_tokens", 0),
                          think=(u.get("output_tokens_details") or {}).get("thinking_tokens", 0),
                          p=price(model, prompt)))
    return dict(calls=calls, uses=uses, results=results, edits=edits, bounds=bounds, cost_state=cost_state,
                tool_at=tool_at, denials=denials)


def call_cost(c):
    p = c["p"]
    return dict(input=c["inp"] * p[0] / 1e6, cache_write=(c["w5"] * p[1] + c["w1"] * p[2]) / 1e6,
                cache_read=c["cr"] * p[3] / 1e6, output=c["out"] * p[4] / 1e6)


def result_cost(th, pos, tok):
    """A result arriving before call `pos` is written once by that call, then read by every
    later call until the next compaction, or written again by a call after a cache expiry."""
    calls = th["calls"]
    end = min([b for b in th["bounds"] if b > pos] + [len(calls)])
    cost = 0.0
    for i in range(pos, end):
        p = calls[i]["p"]
        if i == pos or rewrite(th, i):
            cost += tok * (p[2] if calls[i]["w1"] else p[1]) / 1e6
        else:
            cost += tok * p[3] / 1e6
    return cost


def rewrite(th, k):
    """Tokens call k wrote again because the previous call's cached prompt was not read back
    (cache expired, or the prefix changed). Compactions are excluded."""
    calls = th["calls"]
    if k == 0 or k in th["bounds"]:
        return 0
    p = calls[k - 1]
    lost = p["inp"] + p["w5"] + p["w1"] + p["cr"] - calls[k]["cr"]
    return lost if lost > 2_000 else 0


def calibrate(threads):
    """Median chars per token, from calls whose new content is mostly one big tool result."""
    ratios = []
    for th in threads:
        per_call = defaultdict(list)
        for _, chars, pos in th["results"]:
            per_call[pos].append(chars)
        for pos, chars in per_call.items():
            if len(chars) == 1 and chars[0] >= 20_000 and 0 < pos < len(th["calls"]) and not rewrite(th, pos):
                c, prev = th["calls"][pos], th["calls"][pos - 1]
                new = c["w5"] + c["w1"] + c["inp"] - prev["out"]
                if new > 0:
                    ratios.append(chars[0] / new)
    return statistics.median(ratios) if ratios else None, len(ratios)


def profile_claude(root, since):
    files = []
    for d, _, fs in os.walk(root):
        files += [os.path.join(d, f) for f in fs if f.endswith(".jsonl") and os.path.getmtime(os.path.join(d, f)) >= since]
    if not files:
        print(f"No Claude Code transcripts under {root}.\n")
        return
    lines = defaultdict(float)
    by_model = defaultdict(lambda: defaultdict(float))
    sessions = defaultdict(lambda: defaultdict(float))
    tools = defaultdict(lambda: defaultdict(float))
    sizes = defaultdict(lambda: defaultdict(int))
    reads = defaultdict(lambda: [0, 0])          # bucket -> [full reads, later edited]
    shunt = defaultdict(float)                   # threshold -> movable cost
    unknown, threads, recorded = set(), [], {}
    rewrites = defaultdict(float)
    denied, denied_cost = defaultdict(int), 0.0  # read-gate denials: outcome -> count; cost of the answering calls
    n_calls = think_cost = 0
    for path in files:
        th = claude_thread(path)
        threads.append(th)
        sub = "/subagents/" in path
        rel = os.path.relpath(path, root).split(os.sep)
        sid = rel[1] if sub else rel[-1][:-6]
        if th["cost_state"]:
            recorded[path] = th["cost_state"].get("totalCostUSD", 0)
        th_total = 0.0
        for c in th["calls"]:
            if not c["p"]:
                unknown.add(c["model"])
                continue
            n_calls += 1
            for k, v in call_cost(c).items():
                lines[k] += v
                by_model[c["model"]][k] += v
                th_total += v
            think_cost += c["think"] * c["p"][4] / 1e6
        for k, c in enumerate(th["calls"]):
            lost = rewrite(th, k) if c["p"] else 0
            if lost:
                cost = lost * (c["p"][2] if c["w1"] else c["p"][1]) / 1e6
                idle = c["t"] and th["calls"][k - 1]["t"] and c["t"] - th["calls"][k - 1]["t"] > 3300
                rewrites["after a pause over 55 min" if idle else "other (prefix changed)"] += cost
        for pos in th["denials"] if not sub else []:
            if pos < len(th["calls"]):
                denied[denial_outcome(th["tool_at"].get(pos, []))] += 1
                if th["calls"][pos]["p"]:
                    denied_cost += sum(call_cost(th["calls"][pos]).values())
        sessions[sid]["total"] += th_total
        sessions[sid]["sub"] += th_total if sub else 0
        for tid, chars, pos in th["results"]:
            name, inp = th["uses"].get(tid, ("?", {}))
            if pos >= len(th["calls"]) or not th["calls"][pos]["p"]:
                continue
            g, tok = tool_group(name), chars / CHARS_PER_TOKEN
            cost = result_cost(th, pos, tok)
            tools[g]["n"] += 1
            tools[g]["tok"] += tok
            tools[g]["cost"] += cost
            tools[g]["sub_cost"] += cost if sub else 0
            sizes[g][bucket(tok)] += 1
            sessions[sid]["results"] += cost
            later_edit = name == "Read" and any(e > pos for e in th["edits"].get(inp.get("file_path"), []))
            if name == "Read" and not (inp.get("offset") or inp.get("limit")):
                reads[bucket(tok)][0] += 1
                reads[bucket(tok)][1] += later_edit
            # What a size gate could move off this thread: big Read/Bash/Grep/MCP/WebFetch results,
            # in the main thread, not counting reads of files edited later (those need exact text).
            if not sub and g in ("Read", "Bash", "Grep", "MCP", "WebFetch") and not later_edit:
                for thr in (2_000, 4_000, 8_000):
                    if tok >= thr:
                        shunt[thr, g if g in ("Read", "Bash") else "other"] += cost
    total = sum(lines.values())
    pct = lambda x: f"{100 * x / total:5.1f}%" if total else "  -"

    print("== Claude Code ==")
    print(f"{len(sessions)} sessions, {len(files)} transcript files "
          f"({sum('/subagents/' in f for f in files)} subagent), {n_calls} API calls.")
    if unknown:
        print(f"No price for: {', '.join(sorted(unknown))}. Those calls are left out.")
    print(f"\nCost at API list prices: ${total:,.2f}")
    if recorded:
        print(f"  check: Claude Code's own cost record says ${sum(recorded.values()):,.2f}"
              f" ({len(recorded)} of {len(sessions)} sessions keep one)")
    print("\nBy cost line:")
    for k in ("output", "cache_write", "cache_read", "input"):
        print(f"  {k:<12} ${lines[k]:>8,.2f} {pct(lines[k])}")
    print(f"  (thinking   ${think_cost:>8,.2f} {pct(think_cost)}, part of output)")
    print("\nBy model:")
    for m, v in sorted(by_model.items(), key=lambda kv: -sum(kv[1].values())):
        print(f"  {m:<18} ${sum(v.values()):>8,.2f} {pct(sum(v.values()))}")
    print("\nCache re-writes (context written again at the write price; part of cache_write above,\n"
          "and the tool results below include their share of it):")
    for k, v in sorted(rewrites.items()):
        print(f"  {k:<26} ${v:>7,.2f} {pct(v)}")
    sub_total = sum(s["sub"] for s in sessions.values())
    print(f"  subagent threads ${sub_total:,.2f} {pct(sub_total)} of the total")

    rate, n = calibrate(threads)
    if rate:
        print(f"\nTool results (tokens = chars / {CHARS_PER_TOKEN}; measured {rate:.2f} chars per written token"
              f" on {n} large results):")
    else:
        print(f"\nTool results (tokens = chars / {CHARS_PER_TOKEN}):")
    print(f"  {'tool':<12}{'results':>8}{'tokens':>11}{'cost':>10}{'share':>8}  (in subagents)")
    tr_total = 0.0
    for g, v in sorted(tools.items(), key=lambda kv: -kv[1]["cost"]):
        tr_total += v["cost"]
        if v["cost"] >= 0.005 * total:
            print(f"  {g:<12}{int(v['n']):>8}{int(v['tok']):>11,}{'$%.2f' % v['cost']:>10}{pct(v['cost']):>8}  ${v['sub_cost']:.2f}")
    print(f"  {'all tools':<12}{'':>19}{'$%.2f' % tr_total:>10}{pct(tr_total):>8}")

    print("\nResult sizes (tokens):")
    cols = [bucket(lo) for lo, _ in BUCKETS]
    print("  " + f"{'tool':<10}" + "".join(f"{c:>9}" for c in cols))
    for g in ("Read", "Bash", "Grep", "MCP", "Agent", "WebFetch"):
        if g in sizes:
            print("  " + f"{g:<10}" + "".join(f"{sizes[g].get(c, 0):>9}" for c in cols))

    print("\nFull-file Reads later edited in the same thread (double-read risk):")
    for c in cols:
        full, ed = reads.get(c, (0, 0))
        if full:
            print(f"  {c:<8} {ed:>4} of {full:<4} {100 * ed / full:4.0f}%")

    print("\nMain-thread reading a size gate could move to a cheap model (upper bound, before worker cost):")
    for thr in (2_000, 4_000, 8_000):
        t = sum(shunt[thr, g] for g in ("Read", "Bash", "other"))
        print(f"  results >= {thr // 1000}k tokens: ${t:>6,.2f} {pct(t)}  (Read ${shunt[thr, 'Read']:.2f},"
              f" Bash ${shunt[thr, 'Bash']:.2f}, other ${shunt[thr, 'other']:.2f})")

    if denied:
        n = sum(denied.values())
        print(f"\nRead-gate denials in the main thread ({n}), by what the next call did:")
        for k, v in sorted(denied.items(), key=lambda kv: -kv[1]):
            print(f"  {k:<30} {v:>5} {100 * v / n:4.0f}%")
        print(f"  The calls that answered a denial cost ${denied_cost:,.2f} {pct(denied_cost)}: the extra round trip"
              f" that a hand-off before reading avoids.")

    shares = sorted(s["results"] / s["total"] for s in sessions.values() if s["total"] >= 0.5)
    if shares:
        q = lambda f: shares[min(len(shares) - 1, int(f * len(shares)))]
        print(f"\nPer session (sessions over $0.50, n={len(shares)}): tool results are"
              f" {100 * q(0.5):.0f}% of cost at the median, {100 * q(0.75):.0f}% at p75, {100 * shares[-1]:.0f}% at most.")
    print()


# ---------- GitHub Copilot CLI ----------

def profile_copilot(root, since):
    files = [os.path.join(root, d, "events.jsonl") for d in os.listdir(root)
             if os.path.isfile(os.path.join(root, d, "events.jsonl"))
             and os.path.getmtime(os.path.join(root, d, "events.jsonl")) >= since]
    if not files:
        print(f"== Copilot CLI ==\nNo sessions under {root}.\n")
        return
    models = defaultdict(lambda: defaultdict(float))
    tools = defaultdict(lambda: defaultdict(float))
    prem = aiu = prompt_total = 0.0
    def flush(names, results, end):
        for tid, chars, pos in results:
            g, tok = tool_group(names.get(tid, "?")), chars / CHARS_PER_TOKEN
            tools[g]["n"] += 1
            tools[g]["prompt_tok"] += tok * (end - pos)  # resent with every later call until compaction

    for path in files:
        names, results, calls, last_ckpt = {}, [], 0, None
        for r in read_jsonl(path):
            t, d = r.get("type"), r.get("data") or {}
            if t == "tool.execution_start":
                names[d.get("toolCallId")] = d.get("toolName") or "?"
            elif t == "tool.execution_complete":
                res = d.get("result") or {}
                results.append((d.get("toolCallId"), len(str(res.get("content", ""))), calls))
            elif t == "session.usage_record":
                u = d.get("usage") or {}
                m = models[u.get("model", "?")]
                m["calls"] += 1
                m["user_calls"] += u.get("initiator") == "user"
                for k in ("inputTokens", "cacheReadTokens", "cacheWriteTokens", "outputTokens", "reasoningTokens"):
                    m[k] += u.get(k) or 0
                prompt_total += u.get("inputTokens") or 0
                calls += 1
            elif t == "session.usage_checkpoint":
                last_ckpt = d
            elif t == "session.compaction_complete":
                flush(names, results, calls)
                results = []
        flush(names, results, calls)
        if last_ckpt:
            prem += last_ckpt.get("totalPremiumRequests") or 0
            aiu += (last_ckpt.get("totalNanoAiu") or 0) / 1e9
    print("== Copilot CLI ==")
    print(f"{len(files)} sessions. Premium requests {prem:.2f}, AI units {aiu:,.1f}.")
    print(f"  {'model':<20}{'calls':>7}{'by user':>9}{'prompt tok':>12}{'cache read':>12}{'output':>9}")
    for name, m in sorted(models.items(), key=lambda kv: -kv[1]["inputTokens"]):
        print(f"  {name:<20}{int(m['calls']):>7}{int(m['user_calls']):>9}{int(m['inputTokens']):>12,}"
              f"{int(m['cacheReadTokens']):>12,}{int(m['outputTokens']):>9,}")
    tr = sum(v["prompt_tok"] for v in tools.values())
    if prompt_total:
        print(f"Tool results make up about {100 * tr / prompt_total:.0f}% of all prompt tokens. By tool:")
        for g, v in sorted(tools.items(), key=lambda kv: -kv[1]["prompt_tok"])[:6]:
            print(f"  {g:<20}{int(v['n']):>6} results {100 * v['prompt_tok'] / prompt_total:5.1f}%")
    print("Premium requests count only user-initiated calls, so on that billing reading costs nothing extra;\n"
          "on usage-based billing (AI units) prompt tokens are what you pay for.\n")


def analytics_summary(events):
    contexts, tools, hooks, seen_calls = [], defaultdict(lambda: {"n": 0, "chars": 0, "images": 0}), defaultdict(int), set()
    estimated_cost = 0.0
    unknown = set()
    compactions = 0
    for event in events:
        kind = event.get("kind")
        if kind == "context":
            context_tokens = event.get("context_tokens", 0)
            contexts.append(context_tokens)
            key = (event.get("session"), event.get("call"))
            if key in seen_calls:
                continue
            seen_calls.add(key)
            model = event.get("model", "?")
            inp = event.get("input_tokens", 0)
            write = event.get("cache_write_tokens", 0)
            write_1h = event.get("cache_write_1h_tokens", 0)
            read = event.get("cache_read_tokens", 0)
            output = event.get("output_tokens", 0)
            p = price(model, inp + write + read)
            if p is None:
                unknown.add(model)
                continue
            estimated_cost += (inp * p[0] + (write - write_1h) * p[1] + write_1h * p[2]
                               + read * p[3] + output * p[4]) / 1e6
        elif kind == "tool_result":
            tool = tools[event.get("tool", "Other")]
            tool["n"] += 1
            tool["chars"] += event.get("text_chars", 0)
            tool["images"] += event.get("images", 0)
        elif kind == "hook":
            hooks[event.get("outcome", "unknown")] += 1
        elif kind == "compact":
            compactions += 1
    return dict(contexts=contexts, tools=tools, hooks=hooks, compactions=compactions,
                estimated_cost=estimated_cost, unknown=unknown)


def profile_analytics(path):
    summary = analytics_summary(read_jsonl(path))
    contexts = sorted(summary["contexts"])
    print(f"== Local Shunt analytics ==\n{len(contexts)} context snapshots; no prompts or tool contents are stored.")
    if contexts:
        p90 = contexts[math.ceil(0.9 * len(contexts)) - 1]
        print(f"Context tokens: p50 {statistics.median(contexts):,.0f}, p90 {p90:,}, max {contexts[-1]:,}")
    print(f"Estimated API cost for sampled usage records (not full session cost): ${summary['estimated_cost']:.4f}")
    for model in sorted(summary["unknown"]):
        print(f"No price for model: {model}")
    if summary["tools"]:
        print("\nTool results (text size only; no payload stored):")
        for name, tool in sorted(summary["tools"].items(), key=lambda item: -item[1]["chars"]):
            print(f"  {name:<12} {tool['n']:>6} results {tool['chars']:>12,} chars {tool['images']:>6} images")
    if summary["hooks"]:
        print("\nHook outcomes:")
        for name, count in sorted(summary["hooks"].items()):
            print(f"  {name:<20} {count:>6}")
    print(f"\nCompactions recorded: {summary['compactions']}")
    print("Hook execution latency is not included; Claude Code does not provide it to these hooks.\n")


def selftest():
    import tempfile
    d = tempfile.mkdtemp()
    lines = [
        {"type": "assistant", "message": {"id": "m1", "model": "claude-opus-5-5", "usage": {
            "input_tokens": 0, "cache_creation_input_tokens": 1000, "cache_read_input_tokens": 0, "output_tokens": 100,
            "cache_creation": {"ephemeral_1h_input_tokens": 1000}},
            "content": [{"type": "tool_use", "id": "t1", "name": "Read", "input": {"file_path": "a"}}]}},
        {"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": "t1", "content": "x" * 3500}]}},
        {"type": "assistant", "message": {"id": "m2", "model": "claude-opus-5-5", "usage": {
            "input_tokens": 0, "cache_creation_input_tokens": 1100, "cache_read_input_tokens": 1000, "output_tokens": 10,
            "cache_creation": {"ephemeral_1h_input_tokens": 1100}}, "content": []}},
        {"type": "assistant", "message": {"id": "m3", "model": "claude-opus-5-5", "usage": {
            "input_tokens": 0, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 2100, "output_tokens": 10},
            "content": []}},
    ]
    p = os.path.join(d, "s.jsonl")
    with open(p, "w") as f:
        f.write("\n".join(json.dumps(x) for x in lines))
    th = claude_thread(p)
    assert len(th["calls"]) == 3 and th["results"] == [("t1", 3500, 1)]
    # 1000 tokens: written once at the 1-hour price ($8/MTok), then read once ($0.20/MTok).
    assert abs(result_cost(th, 1, 1000) - (1000 * 8 + 1000 * 0.2) / 1e6) < 1e-12
    c = call_cost(th["calls"][0])
    assert abs(c["cache_write"] - 1000 * 8 / 1e6) < 1e-12 and abs(c["output"] - 100 * 20 / 1e6) < 1e-12
    assert price("claude-haiku-5-5", 200_000) == HAIKU_LONG
    # A read-gate denial, answered in the next call by a hand-off to the reader.
    u = {"input_tokens": 0, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0, "output_tokens": 1}
    lines = [
        {"type": "assistant", "message": {"id": "d1", "model": "claude-opus-5-5", "usage": u,
            "content": [{"type": "tool_use", "id": "t1", "name": "Read", "input": {"file_path": "a"}}]}},
        {"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": "t1", "is_error": True,
            "content": "PreToolUse:Read hook error: shunt: that is about 20k tokens, 900 lines."}]}},
        {"type": "assistant", "message": {"id": "d2", "model": "claude-opus-5-5", "usage": u,
            "content": [{"type": "tool_use", "id": "t2", "name": "Agent", "input": {"subagent_type": "shunt:reader"}}]}},
    ]
    with open(p, "w") as f:
        f.write("\n".join(json.dumps(x) for x in lines))
    th = claude_thread(p)
    assert th["denials"] == [1] and denial_outcome(th["tool_at"][1]) == "asked the reader"
    assert denial_outcome([("Read", {"file_path": "a", "limit": 50})]) == "ranged Read"
    assert denial_outcome([("Bash", {"command": "grep x a"})]) == "search or shell"
    assert denial_outcome([]) == "no tool (answered or stopped)"
    summary = analytics_summary([
        {"kind": "context", "session": "s", "call": "c", "model": "claude-opus-5-5",
         "context_tokens": 4000, "cache_write_tokens": 1000, "cache_write_1h_tokens": 1000,
         "input_tokens": 0, "cache_read_tokens": 0, "output_tokens": 100},
        {"kind": "context", "session": "s", "call": "c", "model": "claude-opus-5-5",
         "context_tokens": 4000, "cache_write_tokens": 1000, "cache_write_1h_tokens": 1000,
         "input_tokens": 0, "cache_read_tokens": 0, "output_tokens": 100},
        {"kind": "tool_result", "tool": "MCP", "text_chars": 100, "images": 1},
        {"kind": "hook", "outcome": "gate_denied"},
        {"kind": "compact"},
    ])
    assert len(summary["contexts"]) == 2 and abs(summary["estimated_cost"] - 0.010) < 1e-12
    assert summary["tools"]["MCP"] == {"n": 1, "chars": 100, "images": 1}
    assert summary["hooks"]["gate_denied"] == 1 and summary["compactions"] == 1
    print("selftest ok")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--days", type=float, default=30)
    ap.add_argument("--claude", default=os.path.expanduser("~/.claude/projects"))
    ap.add_argument("--copilot", default=os.path.expanduser("~/.copilot/session-state"))
    ap.add_argument("--selftest", action="store_true")
    ap.add_argument("--analytics", nargs="?", const="auto", metavar="JSONL",
                    help="summarize the opt-in local analytics log")
    a = ap.parse_args()
    if a.selftest:
        selftest()
        sys.exit()
    if a.analytics is not None:
        path = a.analytics
        if path == "auto":
            data_dir = os.environ.get("CLAUDE_PLUGIN_DATA")
            if not data_dir:
                ap.error("--analytics needs CLAUDE_PLUGIN_DATA or an explicit JSONL path")
            path = os.path.join(data_dir, "shunt-analytics.jsonl")
        if not os.path.isfile(path):
            ap.error(f"analytics log not found: {path}")
        profile_analytics(path)
        sys.exit()
    since = time.time() - a.days * 86400
    if os.path.isdir(a.claude):
        profile_claude(a.claude, since)
    if os.path.isdir(a.copilot):
        profile_copilot(a.copilot, since)
