# Bug ledger

一个 bug 一个文件：`<YYYY-MM-DD>-<短名>.md`。它是**工作记忆**，不是发布文档；修完可以
归档或留在本目录，但不要在每个会话里从零重猜。

2026-12-14：按用户要求，本目录当时已有的 7 份历史 ledger（含 3 张 live 截图）与
LP1、GE1 一起打包进
[../../archive/2026-12-archive-batch16.tar.gz](../../archive/2026-12-archive-batch16.tar.gz)；
本文件（规则）留下，之后新收口的 ledger 仍写这里。

## 何时建

- 用户报的症状需要超过一次「假设—验证」才能收敛；
- 探针绿但用户仍能看到问题；
- 同一个症状换过两个以上修法。

只修一次就过的纯层小 bug 不必建。

## 模板

```markdown
# <日期> <短名>

- 状态：open | instrumenting | fixed | closed（票已收口） | cancelled（用户取消，不修） | archived
- 用户报告：<原话/截图路径>
- 目标运行态：冷启动 / 热装载 / 焦点 / 任务条 / 滚动 …
- 目标身份：`editor {op:"scene"}` -> image id / mode / hot / window

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | … | 探针/命令 | 红/绿/复现不到 | … |

## 现场

- 首次捕获的截图：
- `editor {op:"records"}` / `state` 摘要：
- 复现步骤：
- 父提交红 / HEAD 绿 的探针输出：

## 结论

- 根因：
- 改法：
- `editor {op:"finish"}` 返回：
- 证据：`<git-common-dir>/eikonal-evidence/<id>.json`
- `editor {op:"verify"}` 的 verifier 结果：
```

## 规则

- **两次假设不中就停手**：不要再提交第三个猜测，先找最后落笔者或加 `paint-trace`。
- **每次更新表**：把排除掉的假设写进去，下一次会话不必重来。
- **证据门**：只有 `editor {op:"finish"}` 返回 ACCEPTED、且 `editor {op:"verify"}`
  给了 `VERDICT: PASS`（或明确写 `CANNOT_CHECK` 的项）才把状态改成 fixed。
- **取消**：用户要求取消时记 `cancelled`，写清日期与「不修」；现场、探针与已抓证据
  保留，不删文件，也不要记成 fixed。
- 修完后用 [postmortem](../../postmortem/) 记录时间线与 guardrail，尤其是用户报了多次的。
