#!/usr/bin/env python3
"""Tier B 配对检验：读 results.jsonl，按 arm 比较同一 (task, repeat) 的通过与否。

用法：python3 dev/eval/pairwise.py <results.jsonl>
输出：每个 arm 的 pass@1；b/c 不一致对；McNemar 精确二项检验的双侧 p。
"""
import json, sys
from collections import OrderedDict
from math import comb

rows = [json.loads(line) for line in open(sys.argv[1]) if line.strip()]
# 缺 arm 的旧行视为 tools；同一 (arm, task, repeat) 只取第一条
seen, pairs = set(), OrderedDict()
for r in rows:
    arm = r.get("arm", "tools")
    key = (arm, r["task"], r["repeat"])
    if key in seen:
        continue
    seen.add(key)
    pairs[key] = bool(r["passed"])

arms = sorted({k[0] for k in pairs})
for arm in arms:
    vals = [v for k, v in pairs.items() if k[0] == arm]
    print(f"{arm}: {sum(vals)}/{len(vals)} pass")

if len(arms) == 2:
    a, b = arms
    discordant_b = discordant_c = 0
    for task in sorted({k[1] for k in pairs}):
        for rep in sorted({k[2] for k in pairs}):
            ka, kb = (a, task, rep), (b, task, rep)
            if ka not in pairs or kb not in pairs:
                continue
            if pairs[ka] and not pairs[kb]:
                discordant_b += 1
            elif pairs[kb] and not pairs[ka]:
                discordant_c += 1
    n = discordant_b + discordant_c
    if n == 0:
        p = 1.0
    else:
        k = min(discordant_b, discordant_c)
        p = min(1.0, 2 * sum(comb(n, i) for i in range(k + 1)) / (2 ** n))
    print(f"discordant: {a}+/{b}- = {discordant_b}, {a}-/{b}+ = {discordant_c}")
    print(f"McNemar exact two-sided p = {p:.3g}  (n={n})")
