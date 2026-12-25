# 2026-12-25 M-backspace 在块尾（标题/段落末尾）无效

- 状态：closed（ticket `20261225-084330-6460`）
- 用户报告：光标在标题块文字末尾按 M-backspace 无任何反应（文字不变、不报错）。
- 种类：layer
## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 命令没绑定 / 焦点吞键 | `editor-act {op:"input", keys:"M-backspace"}` 前后 `focus EDITOR -> EDITOR`；`document-surface-edit-at-caret-p` 为 T | 排除 | 看命令体内层 |
| 2 | 词范围的计算错（`%document-editor-word-range` 的 `edit:word` 单位） | 直接调用返回的是 DOCUMENT-RANGE，不是 NIL；直接传 `WORD` 符号才会 `document-cursor-unsupported-unit`（读法不对，不是路径） | 排除 | 看范围两端点 |
| 3 | `%document-editor-kill-range` 里的 `document-fragment` 抛边界错被静默吞掉 | 范围两端 `#(148 1)@0`（块尾 gap）与 `1966:69`，起点路径深 2、终点深 1 → `document-node-at-path #(148 1)` = NIL，`document-fragment` 抛 `DOCUMENT-BOUNDARY-ERROR` | 确认 | 找 flat 偏移为何落到篇末 |
| 4 | `tree-document-flat-offset` 对块尾 gap 的写法回落整篇长度 | `flat=32171=total`，而 `#(148 0)@32`（同一 gap 的另一写法）= 2608；`tree-document-flat-offset` 在 `node` 为 NIL 时直接返回 total | 根因 | 修 flat-offset（最深祖先末尾） |
## 验收

- probe：check-word-kill-block-end.lisp
- 父提交：3e4fec0a（红：块尾 gap flat=44=整篇长度，词范围不是块内末词）
- HEAD：f47e741a（绿：3 检查 0 失败）
- 活窗口（boot-4007148511-EA42C2，drift 0）：M-backspace 删掉标题块末词 “fi”（rev 35→36，文本 32→30 字符），撤销后恢复（rev 37）；截图 `/tmp/eikonal/m-backspace-block-end-live.png`；`run-test mode=image` 388 检查 0 失败
- commits：f47e741a（fix + probe）
