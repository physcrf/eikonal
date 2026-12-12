# 收敛路线图：一步到位（2026-12）

> 状态：**completed**（A–I 全部收口；D 于 2026-12-08 由作者接受）。最后核对：2026-12-12（§7 追加 PA1 旁路记录）。
> 本文是当前唯一的收敛路线图；完成后移入 [archive/](archive/README.md)。
> 定位：不是新功能计划，是把已有能力收成一个「每天敢用」的 release。
> 验证口径见 [no-gates.md](no-gates.md)：**不设门禁；检查是探针，不是关卡。**
> 范围冻结：**2026-12-06 已解除**。本文仍是收敛 release 的范围与验收口径；新功能/
> 新包不再被本文阻塞，按 [tasks/README.md](tasks/README.md) 队列开窗。
> 任务清单已按工作线拆到 [tasks/](tasks/README.md)：A–I 已全部收口；D 于 2026-12-08 接受，其余已完成并归档；
> 本文只保留唯一验收场景、原则、波次与依赖，不复制条目。

## 0. 一句话与唯一验收场景

**先让真实页面不坏、让 agent 停得住/退得回、让错误看得见；再把 harness 数据层
Lisp 化、把 API/版本/系统说真话；最后用干净机器、真实语料和一次红队证明。**

唯一验收场景（必须一次跑通）：

1. 干净 checkout，`./run.sh` 开窗，无手工修补。
2. 打开 `eikonal.knowledge` 的随机 `.eikon` 页面，**没有 placeholder**。
3. 分窗编辑同一 document，A/B 窗各自 `C-_`，撤销归属正确。
4. 让 agent 改一个顶层 form；看到 diff 与 checkpoint。
5. 起一个挂起 HTTP 或 `(loop)`，按 Stop 数秒内停住。
6. 错误进 error inbox；HUD 显示延迟/内存/fd。
7. `revert-last-turn` 恢复源码。
8. 重启，autosave 恢复。
9. 全程不跑门禁；`make test` 可选，只当证据。

这个场景跑通，比 25,000 条断言更能说明「一步到位」。

## 1. 原则

- **先修破的，再修慢的，再修丑的**：A/B 先于 D8/F，D8/F 先于 C/E/G。
- **完成判据是场景，不是检查数**：每条线末尾写「怎么知道它好了」。
- **消费者扫描**：格式/API 变更后，先 `grep` 所有同级仓的旧名字，再谈测试。
- **共享文件不并行**：page codec、service mixin、eval、layout、API manifest
  各自单窗口；构建共用一个 fasl 目录。
- **不新增门禁**；不把探针升级成门禁；不设覆盖率/检查数目标。
- **删除优先**：能删的模块/系统/文档，不保留。

## 2. 工作线

| 线 | 优先级 | 目标 | 任务文件 |
| :--- | :--- | :--- | :--- |
| A 页面格式与真实语料 | P0 | 页面方言只剩一种；旧页面不再静默变 placeholder | [归档](archive/2026-12-archive-batch3.tar.gz) |
| B 运行时安全与控制 | P0 | 停得住、退得回、看得见、炸得小 | [归档](archive/2026-12-archive-batch2.tar.gz) |
| C harness 收口 | P1 | 从「能跑的 TS 移植」变成「有 Lisp 骨架、停得住」的系统 | [归档](archive/2026-12-archive-batch2.tar.gz) |
| D 编辑器正确性债 | P1 | 分窗、块文档、布局、焦点不再「按下葫芦浮起瓢」 | [归档](archive/2026-12-archive-batch4.tar.gz) |
| E API / 版本 / 系统 / 包边界 | P1 | 一个版本号、一个 API 面、一个系统图 | [归档](archive/2026-12-archive-batch2.tar.gz) |
| F 构建 / 复现 / 部署 | P2 | 换台机器按脚本能起；启动/内存/恢复有数字 | [归档](archive/2026-12-archive-batch2.tar.gz) |
| G 验证方式与文档 | P2，贯穿 | 两套哲学说清楚；验证靠使用、扫描、红队，而不是关卡 | [归档](archive/2026-12-archive-batch2.tar.gz) |
| H 范围与产品决策 | P0，贯穿 | 定范围、1.0 口径、harness 形态、安全模型与重建 runbook | [归档](archive/2026-12-archive-batch2.tar.gz) |
| I 去重与单一事实源 | P1 | 同类工具只有一个可执行来源，或只剩带同步检查的明确边界 | [归档](archive/2026-12-archive-batch2.tar.gz) |

各线的现状/证据、条目与完成判据只在任务文件里维护；开窗口、改状态时同时更新
[tasks/README.md](tasks/README.md) 的队列。B/C/E/F/G/H/I 已于 2026-12-04 归档
（[batch2](archive/2026-12-archive-batch2.tar.gz)）；A/K/L/N/O/Q/R/S/T/U 已于
2026-12-07 归档（[batch3](archive/2026-12-archive-batch3.tar.gz)）。本目录已无未完成线；D 于
2026-12-08 由作者接受，V 是另开的评审落地线且已完成（V0–V5），见
[V](archive/2026-12-archive-batch4.tar.gz)。

## 3. 波次与依赖

| 波次 | 内容 | 出口 |
| :--- | :--- | :--- |
| **Wave 0（今天，小时级）** | A1–A7 页面迁移 + docstring；B6 checkpoint；G2 扫描脚本；H1 冻结 | 真实页面不坏，能撤回 |
| **Wave 1（1–3 天）** | B1–B5、B7–B9；D1–D3、D10；G1 | 停得住、退得回、错误可见；数学输入不丢字符 |
| **Wave 2（1–2 周）** | C1–C7；D4–D9；E1–E7 | 数据层 Lisp 化、系统/API 收口 |
| **Wave 3（2–3 周）** | F1–F7；G3–G8；H2–H6 | 干净机器、真实语料、红队 |

**并行分片：**

- 可并行：A（语料迁移）、A4（docstring）、G7（文档瘦身）、C5（系统合并）、
  D6/D9（小修）。
- 不可并行：page codec + 语料（同文件）；eval/kill/timeout（同子系统）；
  layout/focus（同一状态机）；API manifest/version（全局）。
- 所有构建共用一个 `_eikonal-fasl` / `_harness-fasl`；同一时间只跑一个批量构建。

**量级：** 一个人 + agent 并行，约 **2–4 周**；这不是一次提交，是一个收敛 release。

## 4. 不做

- 本收敛 release 不加新功能、新包、新系统、新语言；不追 DSH 上游。（2026-12-06
  冻结解除后，新功能走 tasks 队列，不受本条限制。）
- 不为了兼容保留长期 shim；`.eikon` 的 `make-…` 最多保留一个 release。
- 不新增门禁；不设覆盖率/检查数目标；不把全量套件当提交关卡。
- 不重写 harness；不把 CLIM fork 换掉；不接 CI。
- 不用「先留着等评审」代替决定；不接受就改或 `git revert`。

## 5. 进度

| 线 | 状态 | 证据/入口 |
| :--- | :--- | :--- |
| A 页面/语料 | done（A1–A8；2026-12-07 归档） | [A](archive/2026-12-archive-batch3.tar.gz)；`eikonal.knowledge` 888 页已迁移，旧方言 0 处（当时的扫描器已删） |
| B 安全/控制 | done（B1–B10；2026-12-04 归档） | [B](archive/2026-12-archive-batch2.tar.gz)；流式 HTTP 可取消（关流+回收 reader）、全局 Stop、默认 10min、不可信标记、error inbox、仪表盘 |
| C harness 收口 | done（C1–C7；C1/C5 决策收口；2026-12-04 归档） | [C](archive/2026-12-archive-batch2.tar.gz)；166/166、25,643 项、6,620 `getf` |
| D 编辑器债 | done（D1–D10；窗口项 2026-12-08 由作者接受） | [D](archive/2026-12-archive-batch4.tar.gz)；200k 行 3.90ms/字符基准、最优断行 32.9s→15ms、模型错误统一 |
| E API/版本/系统 | done（E1–E7；E4 决策不做整体合并；2026-12-04 归档） | [E](archive/2026-12-archive-batch2.tar.gz)；两条已知红清零（include 49/0、ebib page 40/0）；0 处 `eikonal.api:`、344 `editor.api` |
| F 构建/复现 | done（F1–F7；2026-12-04 归档） | [F](archive/2026-12-archive-batch2.tar.gz)；30min soak fd/线程稳定、RSS 曲线+归因、启动预算可重复、core 只给 headless |
| G 验证/文档 | done（G1–G8；2026-12-04 归档） | [G](archive/2026-12-archive-batch2.tar.gz)；[no-gates.md](no-gates.md)；harness 全量套件改称证据 |
| H 范围/产品 | done（H1–H6；H2–H4 已决定，H5 runbook 完成；2026-12-04 归档） | [H](archive/2026-12-archive-batch2.tar.gz)；冻结写进 AGENTS §0.2，唯一验收场景在 roadmap §0 |
| I 去重 | done（I1–I12；2026-12-04 归档） | [I](archive/2026-12-archive-batch2.tar.gz)；util/fnv/atx、7 仓 docs、9 个 Makefile、8 个 harness 模块 |

## 6. 相关文档

- 不设门禁：[no-gates.md](no-gates.md)
- 架构与取舍：[architecture.md](architecture.md)
- 当前能力与缺口：[status.md](status.md)
- 调试/打磨协议：[debugging.md](debugging.md)
- 任务窗口规则：[tasks/README.md](tasks/README.md)
- 跨仓版本/探针：[../COMPATIBILITY.md](../COMPATIBILITY.md)

## 7. 后续：模式线（2026-12-11 起）

本节收敛路线图已关闭，不重开；后续的 agent 模式工作按
[tasks/README.md](tasks/README.md) 队列走。这里只记这几条线的位置，不复制任务细节：

| 线 | 任务 | 状态 | 范围 |
| :--- | :--- | :--- | :--- |
| EM1 自开发标准/repair 模式 | [2026-12-11-EM1-own-standard-mode.md](tasks/2026-12-11-EM1-own-standard-mode.md) | 完成（带偏差；一次真 bug pass，repair 未默认） | 身份、工具路由、验收契约、自托管安全；先量后改，服务于「agent 修 eikonal」 |
| EM2 产品标准模式（document-first） | [2026-12-11-EM2-product-standard-mode.md](tasks/2026-12-11-EM2-product-standard-mode.md) | design 占位（2026-12-11） | 面向用户的文档/写作/公式默认对话；默认不把 bash/git 当第一选择；依赖 EM1 的 mode 机制 |
| EM3 live-first repair | [2026-12-11-EM3-live-first-repair.md](tasks/2026-12-11-EM3-live-first-repair.md) | design（2026-12-11） | 回合快照、一键验证、live-first 门、探针缓存、live-state fixture；把预算从探索/验证移到活 image |

两条线共用 `eikonal.harness` 的 engine 与 EM1 的 mode prompt/preset 机制，但
prompt、工具面、完成定义不同：EM1 修「agent 修 eikonal」，EM2 修「用户用 eikonal
干活」。EM2 不在 EM1 范围内，也不先于 EM1 开工。

### 7.1 AI 写 Lisp 的括号闸门（2026-12-12 追加）

PA1（2026-12-10，[batch8](archive/2026-12-archive-batch8.tar.gz)）已经把 paredit
做成 **AI 写入时的事务闸门**，不是交互式 electric paredit：
`editor-act edit` / `editor-edit` / `lisp-source` 的
`replace-form|patch-form|write-file` 在提交前扫描最终文本，不平衡报
`PAREDIT_UNBALANCED`，整批回滚、revision 不变；Lisp 缓冲区的 `call-command`
只放行 save/write/undo/redo。`check-paredit-ai` 38/0。

**它挡住的**：编辑器事务路径上不再留下半坏的 Lisp 文件——从「改坏后越修越远」
变成「一次干净的拒绝 + 重试」。

**它没挡住的**（2026-12-12 核对）：

- harness 原生的 `edit` / `write` / `apply_patch` / `bash` 直接写盘，不经过
  `editor-apply-edit`；`lisp-load` 只读盘。EM4 S2.4 的负结果里 8 次 `edit`、
  0 次 `lisp-source`，括号就是从旁路坏掉的。
- 闸门只拒绝、不修复：模型仍可能生成不平衡编辑并多花一次调用。
- 平衡 ≠ 语义正确：参数顺序、作用域、重复定义的错误照样通过。

**下一步（候选窗口，未开）**：把 `.lisp`/`.asd` 的原生 `edit` / `write` /
`apply_patch` 路由到编辑器事务，或在 pre-execute 对最终文件做同样的
delimiter 扫描；把 `patch-form` / `replace-form` 设为默认，prompt 明确禁止对
Lisp 源码用原生文本编辑。不新增门禁，探针仍按需。
