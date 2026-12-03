# C · Harness 收口（P1）

> 状态：**design**（2026-12-03；未开工）。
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
- [ ] C4 mixin 收尾：`checkpoint-policy`、`repeat-tool-reminder` 等直接
      `setf service-disposers` 的地方统一成 `service-add-disposers`；补顺序测试；
      `deactivate` 失败收集策略统一。
- [ ] C5 系统合并：186 → ~100；合并 test/umbrella/无消费者模块；删
      `sdk-protocol`、未挂载 ssh 等；继续生成伞表。
- [ ] C6 文档对齐：README/architecture 的「没有流式」「gate」与代码一致；
      把 gate 改成 probe/evidence。
- [ ] C7 全量套件继续当证据：166/166、25,643 项保留；不叫 gate、不阻断提交。

## 4. 完成判据

`getf` 显著下降；取消有协议；系统数下降；文档不再和代码打架。
