#!/usr/bin/env python3
"""承重提交的判定规则（Q2-C3），供两处共用：

  * tools/check-commit-trailers.py   历史窗口统计（门禁里只告警）
  * tools/check-commit-msg.py        commit-msg 钩子（写提交时强制）

两处必须用同一张路径表和同一组正则，否则「门禁说干净、钩子说脏」。
"""

import re

# 承重路径：改到这些地方的提交要写 Invariant/Verified。判据见
# dev/review-invariants.md 与 engineering-roadmap.md §2（C3）。
HEAVY_PREFIXES = (
    "code/document/",
    "code/typesetting/",
    "code/gui/clim-esa/",
    "code/api/",
    "code/base/",
    "code/chat/",
    "code/package/",
    "dev/audits/",
    "dev/check-all.sh",
    "dev/review-invariants.md",
    "esclados/",
)

INVARIANT_RE = re.compile(r"(?im)^\s*(invariant|不变量)\s*[:：]")
VERIFIED_RE = re.compile(r"(?im)^\s*(verified|验证)\s*[:：]")
REMOVED_RE = re.compile(r"(?im)^\s*(removed|删除)\s*[:：]")


def is_heavy(paths):
    return any(any(path == prefix or path.startswith(prefix)
                   for prefix in HEAVY_PREFIXES)
               for path in paths)
