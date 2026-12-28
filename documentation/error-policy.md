# 错误策略：条件、restart 与吞错边界

> 状态：current；最后核对：2026-12-21。与 [error-surface.md](error-surface.md) 的
> 「用户看到什么」配套：本文定义错误在哪一层被处理、哪一层可以选 restart、什么
> 错误可以吞。条件根在 [conditions.lisp](../code/conditions/conditions.lisp)，命令
> 结果的线格式在 [command-layer.md](command-layer.md) §4.1。

## 1. 条件分类

| 根条件 | 含义 | 默认流量 |
| :--- | :--- | :--- |
| `eikonal.conditions:eikonal-user-error` | 请求合法但当前不可接受（坏输入、错误上下文） | 显示一行摘要；不默认附 backtrace |
| `eikonal.conditions:eikonal-environment-error` | 外部拒绝（文件、权限、后端） | 显示；可重试时由生产者给 restart |
| `eikonal.conditions:eikonal-bug` | 编辑器内部不变量被破坏，调用方没做错 | 必须可见（debug report/strict）；不得静默降级 |
| 其它 `eikonal.error` | 项目有意 signal 的拒绝 | 按具体条件处理；仍不得在命令边界变成字符串 |

非 `eikonal.error` 的底层条件（文件系统、OS、第三方库）在最近的能解释它的位置转成
项目条件或由命令边界统一记进 `COMMAND-OUTCOME`；不让 raw condition 直接成为用户
可见的第一行。

## 2. 谁处理，谁选 restart

1. **生产者**（保存、页面读取、命令体）在失败点建立**有名字的** restart，并给出
   `:report`。restart 名字是关键字，供人机选择器和 agent 的 `:recovery` 识别。
2. **命令边界**（`execute-frame-command :around` / `execute-command`）把条件、
   `:code`、可用的关键字 restart 收进 `COMMAND-OUTCOME`；键盘/M-x 可经
   `*command-restart-chooser*` 问人，agent 传 `:recovery NAME`。
3. **错误表面**（[error-surface.md](error-surface.md)）只呈现摘要与恢复选择；
   它不重新定义事件语义，也不复制条件分类。
4. **最外层**（回合/会话）决定收尾；`eikonal-bug` 仍保持可见，不因 restart 成功
   而悄悄消失，除非恢复路径本身成功完成。

`find-restart` 对同名 restart 取最内层；`COMMAND-OUTCOME` 的恢复项按名字去重。

## 3. 吞错（`ignore-errors`）的边界

`ignore-errors` 只允许用于以下类别，并且每个点都要有理由：

- **尽力而为的清理**：删除临时文件、回滚半成品、关闭可选资源；失败不改变主结果。
- **可选元数据/探针**：文件 mtime/size、可选目录探测、缓存命中查询；读不到时有
  另一条正确路径。
- **展示/交互的降级**：迷你缓冲显示、日志/审计诊断；主体结果已经记录。
- **缓存失效**：清缓存失败不会使数据变旧（下次仍会重算）；若会旧就必须冒泡。

禁止吞掉：主保存/写盘失败、主页面解析失败、文档事务提交失败、边界/TCB 拒绝、
`eikonal-bug`、任何会被当作「成功」写进账本/证据的失败。

标注约定：在 `ignore-errors` 所在行或紧随其后的注释写
`; swallow-ok: <为什么可以吞>`。新代码没有理由的吞错不进入主线；旧代码逐点
triage，能换成带 `:report` 的 `handler-case` 或 restart 的就换，不能换的补理由。
未逐点标注的旧 `ignore-errors` 是已知维护债务，不是可以继续新增的先例。

对「不能继续吞、但本轮尚未改成 handler-case/restart」的点，用
`; swallow-debt: <原因和后续>` 标注。它不是批准吞错，而是明确记下该点仍需
带 report 的处理或作者决定；工具把 approved 与 debt 分开统计，避免把已知债务
混进「可吞」。

## 4. 第一批面的恢复点

| 面 | 失败点条件 | 生产者提供的 restart |
| :--- | :--- | :--- |
| 文件保存（buffer / tree document） | 写盘失败、磁盘冲突 | `:retry`（重写）、`:abort`（放弃并保留磁盘版本）；冲突另有 `save-anyway` / `reload-from-disk`（buffer 命令层另有 `:overwrite` / `:save-as` / `:cancel`） |
| tree 文档加载 | reader 失败或返回非 tree document、元素/尺寸检查失败 | `:retry`（重读）；打开命令另提供 `:open-source`（以只读源码打开） |
| 页面形式解释 | provider 缺失/未声明、构造器运行时报错 | `:load-provider`、`:open-with-foreign`、`:retry`（重新求值该形式）；失败形式保留为占位对象 |
| 命令执行边界 | 命令体抛出条件 | 边界自身提供 `:retry`、`:continue`、`:use-value`、`:skip`、`:abort`；命令体/生产者更内层的同名项优先 |

恢复后不放大错误记录：命令边界先按失败记录现场，再在恢复成功时把 `COMMAND-OUTCOME`
重置为成功；`noted-error` 的去重和 error inbox 仍是唯一错误账本。GUI/agent 的选择
不得把一次成功恢复写成两次失败。

## 5. 相关

- 用户可见错误字段与已知面：[error-surface.md](error-surface.md)
- 命令结果与恢复项：[command-layer.md](command-layer.md) §4.1
- 内部不变量与开发期条件：`eikonal.conditions` / [debugging.md](debugging.md)

## 6. CR1 吞错审计口径（已完成）

`dev/tools/count-swallows.py` 现在把路径中含 `test`/`tests` 的部件单独归入测试范围，
同时输出两组数字。2026-12-28 修改前（旧脚本、未分测试）为
`total=953 approved=832 debt=51 unannotated=70`；CR1 收口后为：

```text
SWALLOWS total=849 approved=849 debt=0 unannotated=0
TESTS total=35 approved=35 debt=0 unannotated=0
```

测试范围的 5 个未标注点都是测试自身临时目录/文件清理，已补 `swallow-ok` 理由；
生产债务没有靠过滤规则减少。精确位置用 `python3 dev/tools/count-swallows.py
--debt-list` / `--list`（生产）与 `--test-debt-list` / `--test-list`（测试）列出。

CR1 四组与未标注点全部有明确归属：

- **A 自修改/安全/证据**：权限收敛 fail-closed，保护路径识别上抛，修复的定义快照/
  pending-restart/loop-log/finish 证据失败不再静默，`eval-child` provenance 与 worker
  timeout 失败报告。
- **B 包与会话回滚**：package checkpoint、包目录恢复、buffer 恢复、`revert-last-turn`
  的失败收集到结果 `:failed`，`%revert-rollback-status` 相应降为 `:partial`；
  `package-change` hook 失败阻止变更，promote rename 失败明确报错。
- **C 编辑与公式主路径**：session/document 探测改为直接查询，失败由命令边界或调用方
  处理；`editor-edit-apply` 的 goal 映射失败使事务回滚。
- **D 派生显示数据**：生成块/绘图刷新失败用 `with-noted-errors` 报告，绘图数据失败时
  清除文件缓存让下一轮 sweep 重试。
- **未标注点**：可选 UI/主题/焦点/清理/回退补 `swallow-ok` 理由；关键生命周期和
  键绑定失败改 `with-noted-errors` 或上抛；测试范围的临时清理单独标注。

CR1 探针：`check-error-policy` 8/0、`check-source-checkpoint` 10/0、
`check-package-checkpoint` 2/0、`check-repair-attempt` 21/0、
`check-registry-state` 24/0、`check-self-modification` 42/0；`make test` 388/0。
详细逐点记录见
[tasks/CR1-condition-restart-debt.md](tasks/CR1-condition-restart-debt.md) §5。
