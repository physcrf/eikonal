# 归档文档（archive）

> 2026-11-03（2026-11-06 补 UD1/WB1/EV1/Q1 批次）。归档文档**只读**：保留当时的计划、判断与验收，不再随代码更新。
> 需要当前状态时看 [../status.md](../status.md)、[../architecture.md](../architecture.md)；
> 要领任务看 [../tasks/README.md](../tasks/README.md)。
>
> 2026-11 起，旧计划优先打包在 [2026-11-archive-docs.tar.gz](2026-11-archive-docs.tar.gz)
> （解包后文件名不变，含 T8/0.2.0/post-T9、LF1/ED1/EC1、包迁移/富文本/smex 与
> `tasks/DM1`）；2026-11 的已完成任务（UD1/WB1/EV1/Q1、W1–W4/LP1、DS1/CL1、
> refoundation）单独保留为可读 `.md`，索引在本页。
> **2026-11-06**：`tasks/` 里已收口的 UD1 / WB1 / EV1 / Q1 与 Q1 的三份产出移入本目录，
> 文件名加 `2026-11-` 前缀；现行文档已同步改链。
> **2026-11-08**：W1–W4 与 LP1 移入本目录，文件名加 `2026-11-` 前缀。
> **2026-11-12**：DS1、CL1 与再奠基路线（refoundation）移入本目录，`tasks/` 当前队列清空。
> **2026-11-14**：EP1、RP1、LM1、GS1、ST1、LV1 移入本目录，文件名加 `2026-11-` 前缀；
> `tasks/` 只剩 F1（浸泡中），现行文档已同步改链。
> **2026-11-15**：归档整理——把此前漏索引的 `decisions.md`、G3s / G5 设计笔记与
> `ignore-errors` 保留理由补进本页；内容不改，只补索引与现行替代。

## 为什么归档

拆包阶段（P0–P7）与 document-first 迁移（T1–T9b）已走完；0.2.0（2026-10-31）删完旧栈
（T8/M0），0.3.0（2026-11-03）收掉聊天 document 外观与 xref。计划里的目标与验收已经
完成，留在主索引会被误读成待办，所以统一移到这里。

## 内容

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| --- | --- | --- | --- |
| `2026-10-plan-0.2.0.md` | 0.1.9 之后 0.2.0 的范围、波次与验收 | 0.2.0 已发布 | [../status.md](../status.md)、[../platform-roadmap.md](../platform-roadmap.md) |
| `2026-10-T8-remove-legacy.md` | T8/M0 旧栈删除任务：清单、验收与踩坑 | T8 完成 | [releases/0.2.0.md](releases/0.2.0.md)、[../status.md](../status.md) §3.1 |
| `2026-10-post-T9-backlog.md` | document-first 之后的缺口队列与建议顺序 | 大部分被 0.2.0 收掉；剩余以 status §3 为准 | [../status.md](../status.md) §3 |
| `2026-11-LF1-large-file-split.md` | 大文件拆分 LF1：8 个主目标、下一批 20 个文件、文件大小 ratchet | 全部完成，门禁绿 | [../status.md](../status.md)、[../architecture.md](../architecture.md) |
| `2026-11-ED1-editor-edit.md` | `editor-write` → `editor-edit`：revision CAS、快照 ops、单事务/回滚、对象边界 | ED0–ED2 完成并合入 | [../status.md](../status.md)、[../tasks/README.md](../tasks/README.md) |
| `2026-11-EC1-package-api-boundary.md` | 包 API 边界收口：37 处 `::` → 0、asd 依赖收口、API v12 | EC0–EC3 完成并合入 | [../status.md](../status.md)、[../package-index.md](../package-index.md) |
| `package-split-plan.md` | 六个包出树的总体计划、阶段与子规划索引 | 拆分完成 | [../architecture.md](../architecture.md)、[../status.md](../status.md) |
| `package-migration.md` | image/math/markdown/link 迁移与包系统收口 | P2.1–P2.5 完成 | [../architecture.md](../architecture.md) |
| `smex-packaging.md` | smex 抽包、M-x provider 与核心回落 | P2.4 完成 | [../status.md](../status.md) |
| `rich-text-core.md` | rich-text 入核与统一内容样式管线 | P2.0 完成 | [../rich-text.md](../rich-text.md) |
| `missing-object-placeholder.md` | 缺包 `foreign-object` 与逐字保存 | P2.5 完成 | [../document-model.md](../document-model.md) |
| `remaining-work.md` | 拆包后的任务队列、归属与估计 | 队列走完 | [../tasks/README.md](../tasks/README.md) |
| `DM1-document-boundary-bugs.md` | document 空编辑、tree 空 run、零长 annotation、annotation 事务边界 | 已修复（结果 §9） | [../status.md](../status.md) |

## 旧版本说明

0.1.0 / 0.1.1 / 0.1.9 / 0.2.0 / 0.2.1 的发布说明已移到这里：
[0.1.0](releases/0.1.0.md)、[0.1.1](releases/0.1.1.md)、[0.1.9](releases/0.1.9.md)、
[0.2.0](releases/0.2.0.md)、[0.2.1](releases/0.2.1.md)。当前版本的发布说明在
[../releases/README.md](../releases/README.md)（0.3.1、0.3.0）。

## 单独归档的 2026-11 任务

| 文档 | 当时是什么 | 归档原因 | 现行替代 |
| --- | --- | --- | --- |
| [2026-11-EP1-eval-protocol.md](2026-11-EP1-eval-protocol.md) | eval 协议：结构化 `eval-result`、child 默认、live 审批、eval log；API v15 | 完成（2026-11-13），2026-11-14 归档 | [../status.md](../status.md) §3、[../chat.md](../chat.md) |
| [2026-11-RP1-repl-image.md](2026-11-RP1-repl-image.md) | agent 的 eval/test 闭环 + image：child/core、`run-test`/`run-audit`、inspect/backtrace、socket | 完成（2026-11-13），2026-11-14 归档 | [../status.md](../status.md) §3、[../chat.md](../chat.md) |
| [2026-11-LM1-lisp-mode.md](2026-11-LM1-lisp-mode.md) | 宿主 Lisp 模式：核心自带 `eikonal.lisp-mode`，package/reader/eval-defun、xref、font-lock | 完成（2026-11-13），2026-11-14 归档 | [../status.md](../status.md)、[../architecture.md](../architecture.md) §1.3 |
| [2026-11-GS1-gate-speed.md](2026-11-GS1-gate-speed.md) | 门禁速度与全量回归：56 分钟 → 3.5–4 分钟、分组/并行、失败与环境账 | 完成（2026-11-13），2026-11-14 归档 | [../status.md](../status.md) §1、[../../dev/README.md](../../dev/README.md) |
| [2026-11-ST1-startup-fast.md](2026-11-ST1-startup-fast.md) | 交互启动速度：warm 源码 vs core、`--core` 预检 + 回退、Quicklisp 单次加载 | 完成（2026-11-13），2026-11-14 归档 | [../status.md](../status.md) §1、[../../dev/README.md](../../dev/README.md) |
| [2026-11-LV1-live-session.md](2026-11-LV1-live-session.md) | live 会话式连续写：会话级审批 grant、`eval-batch`、`:approval :session`、撤销/状态栏 | 完成（2026-11-14），同日归档 | [../status.md](../status.md) §3、[../chat.md](../chat.md) §5 |
| [2026-11-DS1-single-storage.md](2026-11-DS1-single-storage.md) | 单一存储（目标 D）：去掉 Cluffer，document 节点树成为唯一存储；P0–P4、基准与验收 | 完成（2026-11-10），2026-11-12 归档 | [../status.md](../status.md) §3、[../document-model.md](../document-model.md) |
| [2026-11-CL1-remove-cluffer-from-clim.md](2026-11-CL1-remove-cluffer-from-clim.md) | 从 eikonal.clim 摘掉 Cluffer：Edward input editor 换树内 line-buffer，删同级 `../cluffer` | 完成（2026-11-10，0.4.1），2026-11-12 归档 | [../status.md](../status.md) §3.4、[../COMPATIBILITY.md](../COMPATIBILITY.md) |
| [2026-11-refoundation-roadmap.md](2026-11-refoundation-roadmap.md) | 再奠基：eikonal 语义主干 + harness Lisp 化；Cut 0–4、3b/3c、P0/P1/P2 与剩余顺序 | 2026-11-07 收口、2026-11-08 P1 三项落地；2026-11-12 归档 | [../status.md](../status.md)、[../engineering-roadmap.md](../engineering-roadmap.md) |
| [LM1-foundation-last-mile.md](LM1-foundation-last-mile.md) | 地基最后一公里：命令元数据唯一源、自省同源、document 写路径边界、API 稳定/实验分层 | 2026-11-03 完成（§7），已归档 | [../status.md](../status.md)、[../tasks/README.md](../tasks/README.md) |
| [CH1-chat-ui-foundation.md](CH1-chat-ui-foundation.md) | 聊天输入框/焦点地基：focus-target、统一编辑命令、重绘契约、稳定 session、浮层层 | 2026-11-03 完成（A–E，§7），已归档 | [../status.md](../status.md)、[../tasks/README.md](../tasks/README.md) |
| [chat-ui-audit.md](chat-ui-audit.md) | CH1 之前的聊天输入框框架性检查：五套模型、问题与证据 | CH1 已完成，问题已收敛；作为历史检查报告归档 | [CH1-chat-ui-foundation.md](CH1-chat-ui-foundation.md)、[../status.md](../status.md) |
| [2026-11-eikon-mode-plan.md](2026-11-eikon-mode-plan.md) | eikon 模式 P2.6 规划：`.eikon` 页面、格式/模式/迁移与阶段 | 已落地；2026-11-14 旧 `.eik` 退役后现行文档重写，规划归档 | [../eikon-mode.md](../eikon-mode.md) |
| [2026-11-UD1-unified-document.md](2026-11-UD1-unified-document.md) | 统一 document 与可编辑块：路径位置、Markdown 源保真树、块/单元格渲染与编辑、旧路清理 | Stage 0–5 完成（2026-11-05），交付见 §10 | [../status.md](../status.md)、[../roadmap.md](../roadmap.md) |
| [2026-11-WB1-word-boundary.md](2026-11-WB1-word-boundary.md) | 词边界统一：`next-word-boundary`、buffer/document 适配器、Stage 3/4 的 core 机制 | 完成（core，2026-11-05）；分词器包外置 | [../status.md](../status.md) §3.1 |
| [2026-11-EV1-eval-harder.md](2026-11-EV1-eval-harder.md) | Tier B 评测加难：12 任务 × 3 = 36/36 仍饱和 | 已收口，判据未满足 | [../status.md](../status.md) §4、[../platform-roadmap.md](../platform-roadmap.md) P2 |
| [2026-11-Q1-engineering-health.md](2026-11-Q1-engineering-health.md) | 工程健康度：变异自检、属性测试/fuzz、冷启动、两条架构缝、文档漂移 | 完成（2026-11-05） | [../status.md](../status.md) §4 |
| [2026-11-Q1-A1-audit-inventory.md](2026-11-Q1-A1-audit-inventory.md) | Q1-A1 产出：20 个审计盘点 + 12 个升级候选 | Q1 产出，只读 | [2026-11-Q1-engineering-health.md](2026-11-Q1-engineering-health.md) |
| [2026-11-Q1-B6-inventory.md](2026-11-Q1-B6-inventory.md) | Q1-B6 产出：16 个删除/保留候选与风险 | Q1 产出，只读 | [2026-11-Q1-engineering-health.md](2026-11-Q1-engineering-health.md) |
| [2026-11-Q1-B7-drill.md](2026-11-Q1-B7-drill.md) | Q1-B7 产出：只读文档写最小包的冷启动演练与卡点 | Q1 产出，只读 | [2026-11-Q1-engineering-health.md](2026-11-Q1-engineering-health.md) |
| [2026-11-W1-cut3a-gate-report.md](2026-11-W1-cut3a-gate-report.md) | Cut 3a 第一片：`gate-report.sexp`、`manifest.sexp`、`--changed` | 完成（2026-11-06），2026-11-08 归档 | [../dev/README.md](../dev/README.md)、[../status.md](../status.md) |
| [2026-11-W2-cut1d-tree-surface.md](2026-11-W2-cut1d-tree-surface.md) | Cut 1d：树 surface 的 IME / 搜索回归 | 完成（2026-11-06），2026-11-08 归档 | [../status.md](../status.md) §3.1 |
| [2026-11-W3-cut2-command-outcome.md](2026-11-W3-cut2-command-outcome.md) | Cut 2：`command-outcome`、恢复选择器、5 条 restart | 完成（2026-11-06，tag `cut-2`），2026-11-08 归档 | [../status.md](../status.md) §3.1、[../command-layer.md](../command-layer.md) |
| [2026-11-W4-command-handoff.md](2026-11-W4-command-handoff.md) | 命令交接：frame accessor 与 minibuffer 重绘断言 | 完成（2026-11-08），同日归档 | [../status.md](../status.md) |
| [2026-11-LP1-deep-lispification.md](2026-11-LP1-deep-lispification.md) | harness 深层 Lisp 化：object-first、restart、event-message、拆 god files | 完成（2026-11-08），同日归档；2026-11-16 决策收口 | [../../../eikonal.harness/docs/lispification-status.md](../../../eikonal.harness/docs/lispification-status.md) §9–§10 |

document-first 迁移的索引与压缩包仍单独保留：

| 文档 | 内容 | 现行替代 |
| --- | --- | --- |
| [2026-10-document-migration.md](2026-10-document-migration.md) | T1–T9b / D1 的任务与总规划索引 | [../architecture.md](../architecture.md)、[../status.md](../status.md) |

## 决定、设计笔记与保留理由

| 文档 | 当时是什么 | 归档原因 | 现行替代 |
| --- | --- | --- | --- |
| [decisions.md](decisions.md) | 删除 / 停止 / 暂缓的决定记录（C4）：日期、为什么、在哪取回或复查 | 只读决定记录；能力事实不在这里 | [../engineering-roadmap.md](../engineering-roadmap.md) C1/C4、[../status.md](../status.md) |
| [2026-11-G3s-incremental-spike.md](2026-11-G3s-incremental-spike.md) | Q2-A2：CLIM 增量重画的调用点、耗时对比与「CLIM 省不了什么」的实测 | G3 于 2026-11-11 暂停，spike 作为当时的判断依据归档 | [../editing-roadmap.md](../editing-roadmap.md) G3s / G3 |
| [2026-11-G5-agent-presentation-notes.md](2026-11-G5-agent-presentation-notes.md) | G5 剩余部分：agent 结果里可点 presentation 的三个方向与代价 | 只做到设计笔记，未实施；G5 仍按 editing-roadmap 排期 | [../editing-roadmap.md](../editing-roadmap.md) G5 |
| [2026-11-swallow-rationale.md](2026-11-swallow-rationale.md) | B1 停点：剩下 `ignore-errors` 的分类保留理由与新增代码规则 | 数值已随清理变化，保留理由仍作为当时的分类依据 | [../../dev/README.md](../../dev/README.md)、[../../tools/check-error-swallowing.py](../../tools/check-error-swallowing.py) |

## 使用约定

- 不要在归档文档里改内容；要修正事实，请改当前文档，并在提交信息里说明。
- 需要引用 tarball 里的结论时，先解包（文档名与归档时一致）；本目录的 `.md` 直接可读。
- 新归档文件名加 `YYYY-MM-` 前缀，并在上表补一行；较大的批次直接追加到 tarball。
