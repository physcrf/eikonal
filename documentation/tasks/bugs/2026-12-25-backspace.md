# 2026-12-25 非空标题块最前按 Backspace 无反应（应等同左键左移光标）

- 状态：closed（ticket `20261225-090559-5238`）
- 用户报告：光标在 derivations.eikon 章节名「How to use these notes」最前（块首偏移 0）按退格键无反应（光标不动、无删除、无报错）；期望光标左移一格，等同左键；不可写对象上的退格都应这样。
- 种类：ui
## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 命令没绑定 / 焦点吞键 | 活窗口 focus EDITOR，`backspace` 后 `EDITOR caret 81 -> 81`、rev 44 -> 44，`moved: no`；同一位置 `left` 走 81 -> 80 | 排除 | 看命令体 |
| 2 | `document-surface-edit-at-caret-p` 为假，命令直接返回 | 标题块首 `edit-at-caret-p = T`、`backspace-range = NIL`、`backspace-block-range = NIL` | 排除 | 只剩 else 分支 |
| 3 | else 分支只报警不改光标 | `com-document-editor-backspace` 走到「没有可删字符也没有可删空标题块」，只 `display-message` | 根因 | else 走移动层左移 |

## 修复

- `code/gui/clim-esa/document-editor-commands.lisp`：`com-document-editor-backspace` 的 else 分支由提示语改为 `(document-surface-move-caret-with-object pane :left)`，与左键命令同一条路（文档位置 + 行首生成前缀）。Delete 分支不动。
## 验收

- probe：check-backspace-heading-start.lisp（6 检查：块首光标就位、左键基线、退格与左键结果完全相同（位置 + 前缀）、不删除字符、正文中间对照仍删一个字符）
- 父提交：f47e741a（红：左键 `4.0:0/前缀0`，退格 `4.0:0/前缀NIL`——退格没走移动层）
- 证据：HEAD 0993cedb 绿（6 检查 0 失败）；`run-test mode=image` 388 检查 0 失败；图像 boot-4007149541-3DCCB7 冷启动（loads=3、drift 0）已含修复
- 截图：`/tmp/eikonal/backspace-heading-start-live-before.png`（写账时用户正在同一页连续输入 rev 47→63，未插入真实按键打断，活窗口按键验证待空闲）
- commits：0993cedb
