# Bug ledger

> 状态：current；最后核对：2026-12-30。

一个 bug 一个文件：`<YYYY-MM-DD>-<短名>.md`。它是**工作记忆**，不是发布文档。
本目录不维护索引：一个目录就是清单，目录里的文件就是全部条目，不再复制一份会过期的
第二真相。

## 收口与清理

收口（状态 `closed`）后从本目录删除，历史查 git 提交历史。ticket 工具在 `CLOSE`
时会渲染一份 ledger 骨架（状态为 `closed`）写到这里，供当次复盘
（假设表、排除过程等叙事由人补），
之后按本规则清理；不要因为生成器在 `CLOSE` 时写文件就把 closed ledger 长期保留。
仍在 `open` / `reproducing` / `patching` / `verified` 的 ledger 留在本目录，直到
收口或转为 closed。

## 何时建

- 用户报的症状需要超过一次「假设—验证」才能收敛；
- 探针绿但用户仍能看到问题；
- 同一个症状换过两个以上修法。

只修一次就过的纯层小 bug 不必建。

## 状态与证据

状态闭集与 `code/chat/bug-ticket.lisp` 的 `+BUG-TICKET-STATUSES+` 一致：

`open | reproducing | patching | verified | closed`

`bug-ticket-set-status` 只允许沿这条链往后推进，另外允许任意状态直接 `closed`。
旧词汇 `fixed`、`instrumenting`、`cancelled` 不在闭集里：`fixed` 按证据映射为
`verified`（证据已过、只待用户确认）或 `patching`（证据未齐）；`instrumenting`
按内容映射为 `reproducing` 或 `patching`；取消不算单独状态，按“用户说算了也是
收口”直接记 `closed`（不修，也不要记成 `verified`）。

**证据约定（人工约定，生成器不强制）**：把 ledger 状态写成 `verified` 前，应留有
可复核证据，例如探针红→绿，或 `editor {op:"finish"}` 返回 ACCEPTED 且
`editor {op:"verify"}` 给出 `VERDICT: PASS`（不能检查的项明确写 `CANNOT_CHECK`）。
状态机 `bug-ticket-set-status` 只检查状态闭集与推进顺序，不检查这些证据、测试或
提交；本仓也没有提交门禁。只有改动、证据未齐时写 `patching`，并在验收/备注里写明
缺口。状态后的括号说明（如 `verified（待用户确认）`）是工作笔记，不是 ticket 字段。

## 模板

生成器 `bug-ticket-render-markdown` 渲染的字段是：`状态`、`用户报告`、`种类`
（有值时）、`现场`（含 editor state / records / paint-trace / error-inbox / crash log
等有内容的子节）、`假设`（固定表格）、`验收`（probe / 父提交 / 证据 / commits）、
`备注`（有值时）。空字段/空节不写。

```markdown
# <日期> <短名>

- 状态：<open | reproducing | patching | verified | closed>（ticket `<id>`）
- 用户报告：<原话/截图路径>
- 种类：<ui | layer | startup | data | perf | other>

## 现场

## 现场：editor state

## 现场：records

## 现场：paint-trace

## 现场：error-inbox

## 现场：crash log

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 |  |  |  |  |

## 验收

- probe：
- 父提交：
- 证据：
- commits：

## 备注
```

`目标运行态`、`目标身份`、`结论` 等是旧模板/人工补充内容，生成器不写，不是 ticket
字段；需要时仍可作为补充记录保留。

## 规则

- **两次假设不中就停手**：不要再提交第三个猜测，先找最后落笔者或加 `paint-trace`。
- **每次更新表**：把排除掉的假设写进去，下一次会话不必重来。
- **取消**：用户要求取消时按收口处理，写清日期与“不修”，不记成 `verified`；收口后
  按上面的清理规则删除，历史查 git。收口前保留现场、探针与已抓证据。
- **复盘**：修完后用 postmortem 记录时间线与 guardrail，尤其是用户报了多次的；
  postmortem 不是生成器字段，写在 `备注` 或任务页里。
