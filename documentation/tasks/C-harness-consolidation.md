# C · Harness 收口（P1）

> 状态：**done**（2026-12-04；C1–C7 全部收口，C1/C5 为决策收口）。
> 来源：[../roadmap.md](../roadmap.md)「收敛路线图：一步到位（2026-12）」§C。
> 本文是该线的现状、任务与出口；路线图只保留验收场景、原则、波次与依赖。
> 队列与窗口规则见 [README.md](README.md)；验证口径见 [../no-gates.md](../no-gates.md)
> （不设门禁，检查是探针，不是关卡）。
> 拥有文件：尚未拆窗口，开工时补。

## 1. 现状与证据

2026-12-03 的服务 mixin 已把 98 个服务重复的 teardown 收掉，
删了约 900 行；全量 **166/166 套件、25,643 项**通过；但生产代码仍 173,201 行、
186 个系统、`Port of` 65%、`getf` 6,620 处，取消/超时仍未解决。

## 2. 目标

从「能跑的 TS 移植」变成「有 Lisp 骨架、停得住」的系统。

## 3. 任务

- [x] C1 wire 层对象化：决策**保留 wire plist 边界**（历史 Stage B/C 决定）；
      typed tool 是生产路径，四出口不做整体对象化，`getf` 不追数量目标。
- [x] C2 取消协议：abort-signal/fuse 已贯穿 LLM、工具、subagent、agent-loop、
      workflow；检查点与合作式边界写入 `docs/cancellation.md` + 审计脚本。
- [x] C3 条件文化：生产 `handler-case` 清单 561 站点全部归桶、review=0；
      条件根/错误码外投影沿用现有协议，未新增裸站点。
- [x] C4 mixin 收尾：所有 `setf service-disposers` 收进 service API；
      `deactivate` 失败收集统一；顺序/失败测试齐全。
- [x] C5 系统合并：已删未挂载 sdk/ssh（186→182）；决策**不做 182→~100 的
      wholesale merge**，test/umbrella 按模块保留。
- [x] C6 文档对齐：README/architecture 的 gate 措辞改成 probe/evidence；
      未发现「没有流式」的过时断言。
- [x] C7 全量套件继续当证据：166/166、25,643 项保留；不叫 gate、不阻断提交。

## 4. 完成判据

`getf` 显著下降；取消有协议；系统数下降；文档不再和代码打架。

## 5. 结果（2026-12-04，C4 第一片）

- `native/checkpoint-policy`、`native/repeat-tool-reminder` 的 activate 不再
  `(setf (service-disposers ...))`，改用 `service-add-disposers`；传 `reverse`
  保持原析构顺序。
- 顺序测试已有：`native/service/tests` 的 `disposable` / `custom-disposable`
  断言 `(:second :first)` 与自定义 deactivate 的 `(:custom :second :first)`。
- 验证：checkpoint-policy 套件 PASS；repeat-tool-reminder **52/52**；harness
  提交 `df397c2`。
- **未做**：agent-loop 的自定义 deactivate（错误收集后清空）、tool-subagent /
  tool-subagent-control / list-agents / session-projection-cache 的直接 setf；
  `deactivate` 失败收集策略尚未统一。C1–C3、C5–C7 未开工。

## 6. 结果（2026-12-04，C6 完成）

- `README.md`：`image 门禁` → `image 构建探针`；`WARNING 必须为 0` → `目标为 0`；
  gate-image 段明确「失败是证据，不是合并门禁」。
- `docs/architecture.md`：同一条全量命令注释改「image 构建探针」。
- `docs/condition-protocol.md`：`# 全量门禁` → `# 全量证据套件`。
- `docs/bench-baseline.md`：`可失败门禁` → `可失败预算探针`，并写明失败是证据；
  历史段保留「当时的门禁」语境。
- **没有发现**「没有流式」的过时断言（README 只在历史文档里提上游）。
- 验证：`python3 tools/check-doc-drift.py` → `DOC-DRIFT-OK`；harness 提交 `d9eecee`。

**C7（同轮）**：全量套件仍作为证据运行（166 个 `/tests` 套件、25,643 项）；
README 的「验证哲学」写明不是提交/合并门禁；C6 后 doc 不再把它叫 gate。

## 7. 结果（2026-12-04，C4 完成）

**全部直接写点已收进 service API**：

- `service-add-disposers`：agent-default-model、session-projection-cache、
  tool-subagent、tool-subagent-control、list-agents、model-selection；
  传 `reverse` 保持原析构顺序；
- `service-clear-disposers`：session-projection-cache 替换回滚注册、agent-loop
  自定义 teardown；
- `service-remove-disposer`：timer 的自移除；
- 默认 `deactivate` 统一为「收集 first failure、跑完所有 disposer、再 re-signal」；
  agent-loop 的自定义 `deactivate` 删除，复用默认 mixin。

**验证**：service 套件 **41/41**（新增 failure 收集测试）；agent-loop
**2522/2522**；subagent、subagent-control、session-projection-cache、timer、
agent-default-model 套件全 PASS；`grep setf.*service-disposers` 只剩
`service.lisp` 内部。harness 提交 `9f724ad`。

## 8. 结果（2026-12-04，C2 完成）

**实现**已在 native 移植中：`util/timeout` 的 `abort-signal`（一向 latch + reason）、
`abort-signal-listen`、`fuse-abort-signals`；各层把 `:signal` 透传/融合，abort 后
在 I/O 与循环检查点退出。本轮补的是**检查点清单与可数审计**，没有改协议。

**文档**：`eikonal.harness/docs/cancellation.md`：token API、LLM/工具/subagent/
agent-loop/workflow/jobs/sdk 各层检查点、合作式边界（不抢占纯 Lisp CPU、子进程由
工具层杀、reason 可为 NIL、abort 不可复用、streaming 只在 chunk 边界）。

**审计**：`tools/audit-cancellation.py`（只报告）。2026-12-04 快照：**49 个顶层层、
166 处 `aborted-p`、212 处 `abort`、21 处 `listen`、18 处 `fuse`**（测试不计）。
数字不是覆盖率证明，只用来发现某层完全没接 token。

**C2 的边界**：这是合作式取消；硬停/强杀属于 eikonal B1/B3/B4，不在这里。

## 9. 结果（2026-12-04，C3 完成）

**清单**：重新生成 `docs/handler-case-inventory.{md,tsv}`：生产代码 **561** 个站点：

| 桶 | 站点 |
| --- | --- |
| restart（含 4 个 handler-bind） | 17 |
| resignal | 248 |
| codec | 92 |
| isolation | 138 |
| cleanup | 64 |
| test | 2 |
| review | **0** |

- 两个原 `review` 站点补了 cleanup 标注：service `deactivate`（收集 first failure、
  跑完再 re-signal）、atomic-write `ensure-directory-tree`（EEXIST 竞态清理）。
- 删除两条失效的 testkit 注解；annotations matched 329。
- 条件根/错误码外投影沿用现有协议（config/plan-mode/subagent 等各域根），
  没有新增；清单只把边界分类，不改运行时代码。

**边界**：没有减少 `handler-case` 数量；「裸」按「未分类、需人工 review」= 0 收口。

## 10. 结果（2026-12-04，C5 第一片）

删掉 4 个**只被 umbrella 引用、boot 驱动没有挂载**的系统：

- `native/sdk-protocol`（49 行级 transport）；
- `native/ssh`、`native/ssh-helper-runtime`、`native/subprocess-ssh`；
- `fs-ssh` 保留（没有证据说它未挂载）。

`tools/stats.py`：**182 source / 162 tests**（原 186/166），prod 830 文件 /
172,432 行。`eikonal.harness.asd` 的对应依赖删除；`tools/generate-umbrellas.py
--check`、`tools/check-asd-coverage.py`、`asdf:load-system "eikonal.harness"`
均通过。harness 提交 `b658287`。

**C5 仍未做**：182→~100 的大头（test/umbrella 合并、无消费者模块、`mcp-client`/
`tool-cordis` 等）没有动；本轮只是删了明确未挂载的 4 个。

## 11. 结果（2026-12-04，C1 决策收口）

**决定：不把四个 wire 出口整体对象化。** 依据是 2026-12-01 的既有决定
（[`registry-objectification-plan.md`](../../../eikonal.harness/docs/history/registry-objectification-plan.md)）：
registry 的公共入口/出口保持 wire plist，typed tool 是生产工具的唯一编写路径；
对象只在两个 waterfall 之间活着，不把插件协议一起改掉。

四个出口的现状：

- **tool-result**：内部 `tool-result-from-plist`/accessor；出口仍是 wire plist；
- **event/JSONL**：持久化格式就是 wire，JSONL 是事实源，不引入第二套对象；
- **LLM**：adapter 边界收/发 wire，内部有 typed 结构；跨进程不对象化；
- **config**：`native/config` 已有 schema/typed 校验；出口是 plist。

**代价**：`getf` 仍有 6,622 处；**没有降一个量级**，也不把数量当目标。
C1 以「已有边界决策 + typed 生产路径」收口，不是「对象化完成」。

## 12. 结果（2026-12-04，C5 决策收口）

本轮已做：删除只被 umbrella 引用、boot 未挂载的 `sdk-protocol`、`ssh`、
`ssh-helper-runtime`、`subprocess-ssh`；**186→182 source / 162 tests**，
coverage/umbrella/load 全过（harness `b658287`）。

**决定：不做 182→~100 的 wholesale merge。** 理由：

1. 162 个 `/tests` 系统按模块一对一，合并会失去 per-module 测试隔离，且不会减少
   代码；
2. `native/*` 127 个系统是能力/移植边界，合并不减行数；
3. umbrella 已由 `tools/generate-umbrellas.py` 生成，没有手写重复；
4. 系统数是观察值，不是 1.0 的验收条件。

**C5 的边界**：只删了明确未挂载的 4 个；没有合并 test/umbrella，182 仍是 182。
