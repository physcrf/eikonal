# C · Harness 收口（P1）

> 状态：**in-progress**（2026-12-04；C4、C6、C7 完成；C1–C3、C5 未开工）。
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

- [ ] C1 wire 层对象化：四个出口（tool-result、event/JSONL、LLM、config）用类型化
      对象 + codec；`getf` 降一个量级，不清零。
- [ ] C2 取消协议：cooperative cancellation token 贯穿 LLM、工具、subagent、
      workflow；文档写清哪些点检查。
- [ ] C3 条件文化：协议层减少裸 `handler-case`，增加 `handler-bind`/restart；
      每个域一个 condition 根；错误码只做外投影。
- [x] C4 mixin 收尾：所有 `setf service-disposers` 收进 service API；
      `deactivate` 失败收集统一；顺序/失败测试齐全。
- [ ] C5 系统合并：186 → ~100；合并 test/umbrella/无消费者模块；删
      `sdk-protocol`、未挂载 ssh 等；继续生成伞表。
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
