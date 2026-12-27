# 2026-12-27 数学公式里 Tab 装出的符号字形（beth/mathd 等）按 Backspace 仍逐字符删名

- 状态：closed（ticket `20261227-155408-9767`）
- 用户报告：用户 2026-12-26：「数学环境里面还会出现按BS，删除前一个字符的情况。感觉肯定有更低层的设计问题」。Tab 变体装出的符号表字形若不在 *SYMBOLS*（如 beth、daleth、mathd、mathcatalan、backepsilon，来自 *EXTRA-SYMBOLS*/*COMPOSITE-SYMBOLS*/*SYMBOLS-UNICODE*），Backspace 只删名字最后一个字符（beth→bet），只有 *SYMBOLS* 里的 varepsilon 被上次修成整颗删。
- 种类：data
## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 |  |  |  |  |
## 验收

- probe：（未登记）
- 父提交：（未登记）
- 证据：（未登记）
- commits：8f2b34be

## 备注

根因：删除侧判定「字形名」用 FORMULA-SYMBOL-FOR-NAME（只查 *SYMBOLS*），而 Tab 变体与符号补全安装的名字来自 +FORMULA-COMPLETION-NAMES+（*SYMBOLS* ∪ *EXTRA-SYMBOLS* ∪ *COMPOSITE-SYMBOLS* ∪ *SYMBOLS-UNICODE*）；beth/mathd/mathcatalan/daleth 等因此被当文本叶逐字符截名。修复：FORMULA-NAMED-SYMBOL-LEAF-P 改用 +FORMULA-COMPLETION-NAMES+（string-equal），与安装侧同源。probe 新增第 4 项：遍历 a–z × Tab 1–5，所有多字符字形一次 Backspace 整格摘掉。证据：repair-verify VERIFY: PASS（HEAD 5/5，父提交 a93e9aad 红，image 回归绿）；editor finish ACCEPTED (L1 pure)。
