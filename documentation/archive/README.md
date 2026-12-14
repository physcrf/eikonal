# 归档文档（archive）

> 2026-11-03（2026-11-06 补 UD1/WB1/EV1/Q1 批次；2026-11-21 归档 DL1 并打包 batch2；
> 2026-11-30 打包 batch3/batch4 与 0.1–0.2 发布说明；2026-12-03 打包 batch5 与
> 2026-12 批次；2026-12-13 打包 batch11：CG6/FM4/UC1，batch12：UC2（同日整理：包索引表 + 归档时间线）；
> 2026-12-14 打包 batch13：BL1，batch14：2026-12 收敛路线图，batch15：EM4（dropped 留档），
> batch16：LP1、GE1 与 7 份 bug ledger（全量留档））。归档文档**只读**：保留当时的
> 计划、判断与验收，不再随代码更新。
> 需要当前状态时看 [../status.md](../status.md)、[../architecture.md](../architecture.md)；
> 要领任务看 [../tasks/README.md](../tasks/README.md)。
> 
## 包索引

按打包时间排；每包的逐项「当时是什么 / 归档原因 / 现行替代」见下文同名批次节。
包内文件名一般带 `2026-11-` / `2026-12-` 前缀，解包后按原名。

| 包 | 内容 |
| :--- | :--- |
| [2026-10-document-migration.tar.gz](2026-10-document-migration.tar.gz) | T1–T9b document-first 迁移与 second-climacs-book |
| [2026-11-archive-docs.tar.gz](2026-11-archive-docs.tar.gz) | T8/0.2.0/post-T9、LF1/ED1/EC1、包迁移/富文本/smex、`tasks/DM1` |
| [2026-11-archive-batch2.tar.gz](2026-11-archive-batch2.tar.gz) | 2026-11-21 打包 18 份：CL1/DS1/EV1/LP1/Q1、W1–W4、CH1、LM1-foundation、chat-ui-audit、eikon-mode-plan、三份设计笔记 |
| [2026-11-archive-batch3.tar.gz](2026-11-archive-batch3.tar.gz) | 2026-11-30 打包 11 份：EP1/RP1/GS1/ST1/LV1/Q1、DI1/TD1/ER1、GB1/PB1 |
| [2026-11-archive-batch4.tar.gz](2026-11-archive-batch4.tar.gz) | 2026-11-30 打包 23 份：LR2–LR18、BF1、GF1、CP3、DL1、EX2、GC1 |
| [2026-11-archive-batch5.tar.gz](2026-11-archive-batch5.tar.gz) | 2026-12-03 打包 33 份：2026-11 其余任务与四份已清空路线图 |
| [2026-11-archive-releases-0.1-0.2.tar.gz](2026-11-archive-releases-0.1-0.2.tar.gz) | 0.1.0–0.2.1 五份发布说明 |
| [2026-11-archive-releases-0.3-0.4.tar.gz](2026-11-archive-releases-0.3-0.4.tar.gz) | 0.3.0–0.4.1 四份发布说明 |
| [2026-11-archive-reviews.tar.gz](2026-11-archive-reviews.tar.gz) | 2026-11-21 打包 5 份代码审查（11-15 至 11-21） |
| [2026-11-HX1-eikonal-link-repo.tar.gz](2026-11-HX1-eikonal-link-repo.tar.gz) | eikonal.link 仓库快照（HX1 并入 core 前） |
| [2026-12-archive-batch.tar.gz](2026-12-archive-batch.tar.gz) | 2026-12-03 打包 9 份：PJ1/AT1/AS1/SF1/SP1/IM2/AE1/SM1/MG1 |
| [2026-12-archive-batch2.tar.gz](2026-12-archive-batch2.tar.gz) | 2026-12-04 打包 B/C/E/F/G/H/I 与 B5 审计 |
| [2026-12-archive-batch3.tar.gz](2026-12-archive-batch3.tar.gz) | 2026-12-07 打包 10 份：A/K/L/N/O/Q/R/S/T/U |
| [2026-12-archive-batch4.tar.gz](2026-12-archive-batch4.tar.gz) | 2026-12-08 打包 28 份：CK1/CM1/D/…/V 与 GP2/CM2/IS1/NL1/TF1/SM2 |
| [2026-12-archive-reviews.tar.gz](2026-12-archive-reviews.tar.gz) | 2026-12-08 打包 2 份审查：自开发评估、大文档 + knowledge 链接审查 |
| [2026-12-archive-decisions.tar.gz](2026-12-archive-decisions.tar.gz) | E4 系统合并审计、H2–H4 决策 |
| [2026-12-archive-batch5.tar.gz](2026-12-archive-batch5.tar.gz) | 2026-12-09 打包 2 份：CG1/EX5 |
| [2026-12-archive-batch6.tar.gz](2026-12-archive-batch6.tar.gz) | 2026-12-09 打包 1 份：CG2 |
| [2026-12-archive-batch7.tar.gz](2026-12-archive-batch7.tar.gz) | 2026-12-10 打包 3 份：SK1/CM3/PF1.7 |
| [2026-12-archive-batch8.tar.gz](2026-12-archive-batch8.tar.gz) | 2026-12-10 打包 2 份：PA1/CG4 |
| [2026-12-archive-batch9.tar.gz](2026-12-archive-batch9.tar.gz) | 2026-12-12 打包 3 份：EM1/EM2/EM3 |
| [2026-12-archive-batch10.tar.gz](2026-12-archive-batch10.tar.gz) | 2026-12-12 打包 15 份：FM1/FM2/FM3/DC1/…，含 5 张 live 截图 |
| [2026-12-archive-batch11.tar.gz](2026-12-archive-batch11.tar.gz) | 2026-12-13 打包 3 份：CG6/FM4/UC1 |
| [2026-12-archive-batch12.tar.gz](2026-12-archive-batch12.tar.gz) | 2026-12-13 打包 1 份：UC2 |
| [2026-12-archive-batch13.tar.gz](2026-12-archive-batch13.tar.gz) | 2026-12-14 打包 1 份：BL1 自开发闭环脊梁 |
| [2026-12-archive-batch14.tar.gz](2026-12-archive-batch14.tar.gz) | 2026-12-14 打包 1 份：2026-12 收敛路线图（completed） |
| [2026-12-archive-batch15.tar.gz](2026-12-archive-batch15.tar.gz) | 2026-12-14 打包 1 份：EM4（dropped，留档） |
| [2026-12-archive-batch16.tar.gz](2026-12-archive-batch16.tar.gz) | 2026-12-14 打包 9 份：LP1、GE1 与 7 份 bug ledger（含 3 张 live 截图） |
| [2026-12-MG1-eikonal-image-repo.tar.gz](2026-12-MG1-eikonal-image-repo.tar.gz) | eikonal.image 仓库快照（MG1 并入 core 前） |
| [2026-12-SM1-eikonal-smex-repo.tar.gz](2026-12-SM1-eikonal-smex-repo.tar.gz) | eikonal.smex 仓库快照（SM1 并入 core 前） |

单独保留为可读 `.md` 的：`2026-10-document-migration.md`、
`2026-11-LM1-lisp-mode.md`、`2026-11-MI1-math-input.md`、
`2026-11-UD1-unified-document.md`、`2026-11-refoundation-roadmap.md`、
`decisions.md`。UD1 / refoundation / MI1 被 AGENTS、代码注释或现行文档直接引用。

## 归档时间线（2026-11 至 2026-12）

**2026-11-06**：`tasks/` 里已收口的 UD1 / WB1 / EV1 / Q1 与 Q1 的三份产出移入本目录，
文件名加 `2026-11-` 前缀；现行文档已同步改链。

**2026-11-08**：W1–W4 与 LP1 移入本目录，文件名加 `2026-11-` 前缀。

**2026-11-12**：DS1、CL1 与再奠基路线（refoundation）移入本目录，`tasks/` 当前队列清空。

**2026-11-14**：EP1、RP1、LM1、GS1、ST1、LV1 移入本目录，文件名加 `2026-11-` 前缀；
`tasks/` 当前没有进行中的窗口，现行文档已同步改链。

**2026-11-15**：归档整理——把此前漏索引的 `decisions.md`、G3s / G5 设计笔记与
`ignore-errors` 保留理由补进本页；内容不改，只补索引与现行替代。

**2026-11-21**：DL1 归档（D0–D5 完成，原 §5 四个现象回放判据已无法原样执行）；
同时把 11-14 之前的旧任务文档打包进 `2026-11-archive-batch2.tar.gz`，本页只保留索引。

**2026-11-22**：GC1（GUI/公式批次收口）与 UD2（buffer/tree 存储对偶）归档。

**2026-11-24**：EF1（`.eikon` v1）、ER1、TD1、DI1 与 PB1（API 80 导出、
editor.api、base 拆成 core/buffer/mode/page/file-io/存储域、前缀清零、`::`
预算）归档；同日还归档 CP3、MI2 与 MR1。

**2026-11-25**：GB1（feature 系统、focus CLOS、GUI 坐标模块、全仓文件大小
ratchet）与 G6（Markdown canonical writer、source/document 双模式、raw span
删除、一次性归一化）归档；同日 MC1（公式构造器/语义节点、legacy 显式迁移、
eikonal-use 页面包）归档，§7 六条出口判据全部满足，MC1c 引擎内部迁移留作
非验收后续项。`tasks/` 队列清空。

**2026-11-25（补）**：MI3（typed-run 输入层收口，含 MC1c 引擎节点迁移）归档；
MI3.0–MI3.5 与 MC1c 全部落地，`eikonal.math make test` 27 个脚本全绿。
2026-11-23 还归档了 MI1（数学输入层）、CP1（CLIM presentation P0/P1）、CP2（结构化
文本 P0–P2）与 CP2b（heading/list-item 折叠）。

**2026-11-26**：CB1（`.eikon` ↔ ebib citation）、BK1（eikon style 分层与书籍规模）、
EL1（`.eikon` 单文件大文档 20MB+）、LR1（Lisp 评价还债队列）与 MC2（数学格模型
收口：命名算符格 / cell-ink / 复合格盒）归档；CB1/BK1 的 P3–P5 后续项、EL1 与
MC2 的边界以各归档文的「结果/遗留」为准，不回流到当前队列。

**2026-11-27**：XR1（文档对象与文献引用：identity、编号单一来源、引用索引、
reference/figure、citation/`:bibliography`、LaTeX/PDF 投影）归档；它吸收了
CB1 的 P4（numeric/`:bibliography`/导出），边界见归档文 §11.5。同日完成 XR1
第一轮代码审查修复（identity 共享、include 编号、生成块时序、numeric 显示、
XeLaTeX/caption 导出），见 [2026-11-XR1-review-fixes.md](2026-11-archive-batch5.tar.gz)。
同日把已清空的四份路线图（platform / roadmap / engineering Q2 / editing Q3）
移入本目录；当前状态归 status/architecture/document-model，任务归 tasks。

**2026-11-27（EX1）**：`eikonal.export` 输出层（PNG/SVG/LaTeX）落地。EX1.1 把
metrics/painter/行内对象/块框下沉到 `eikonal.typesetting.clim`，GUI 与导出共用
一份遍历；EX1.2/EX1.3 在独立仓库做页面模型、离屏 raster PNG 与 SVG 矢量 painter；
EX1.4 的 LaTeX 走薄封装（语义投影仍在 eikonal.eikon，§8 风险 3）。quick/full
`CHECK-ALL-OK`、presentation 48/48、export 53+10 项、eikon 9 脚本全绿；边界与
遗留见归档文 §10.4/§10.5。

**2026-11-27（HX1）**：link 并入 core（`eikonal.hyperlink`，旧仓库/清单/类/构造器/
命令全删）与 `document-reference` 全链改名 `cross-reference` 完成；旧页面按缺
provider 落占位，结果与证据见 [2026-11-HX1-hyperlink.md](2026-11-archive-batch5.tar.gz)。

**2026-11-27（CD1）**：CLIM 2D 设备能力一次补齐（设备协议/离屏 raster、文字仿射、
dash/cap/join、裁剪缓存、字体回退链），分支合并 `ca6f264`；core 2101、raster 79、
sdl2 137、能力审计 20 全绿，eikonal quick/full 均 CHECK-ALL-OK。结果见
[2026-11-CD1-clim-device-capabilities.md](2026-11-archive-batch5.tar.gz)。

**2026-11-30**：LR2–LR18（核心/后端/API/布局/存储/绘制/lisp-mode 收口）、BF1（代码审计四个复现 bug）、CR1（光标/选区局部重画）、GF1（数学字形回退）、GT1（拆批处理门禁、4 条核心检查下沉为 in-process `make test`）、RD1（渲染/重画：刷新合并 + retained scene）、IMG1（图片/绘图：provider facade、SVG/PDF/DSL、LaTeX assets）与 LD1（Lisp 原生调试/打磨：debug-report、scenario DSL、自省工具、strict、live restart、metrics）归档；`tasks/` 队列清空。同日把 11-14～11-25 的 11 份旧归档打包进 `2026-11-archive-batch3.tar.gz`，把 LR2–LR18/BF1/GF1/CP3/DL1/EX2/GC1 打包进 `2026-11-archive-batch4.tar.gz`，把 0.1.0–0.4.1 发布说明打包进 `2026-11-archive-releases-0.1-0.2.tar.gz` 与 `2026-11-archive-releases-0.3-0.4.tar.gz`（解包后文件名不变，索引改指包）。CR1.1/1.6 的后续规划由 [2026-11-RD1-rendering-repaint.md](2026-11-archive-batch5.tar.gz) 完成。

**2026-12-01（PJ1）**：`eikonal.project` 项目索引查询面完成并归档：ASDF 图 + 文件头/包/顶层定义的按需查询（`project-systems` / `project-file` / `project-find-definition` / `project-dependents` / `project-check` 等）、`documentation/project-index.sexp` 快照、`make index|project-test`、平台 `:project`、harness `lisp-project` 与 `M-x project-describe-file`。结果与证据见 [2026-12-PJ1-project-index.md](2026-12-archive-batch.tar.gz) §8。

**2026-12-01（AT1）**：数学阵列格式与文档表格收口完成并归档：`array*` 的
`:rules`/`:colsep`/`:rowsep`/`:cell-style`、`layout-grid` 排版内核、`array`/`aligned`
键入模板与阵列行列命令、`grid-cell` 列跨度（行跨度明确降级）；文档表格 `:aligns`
收成唯一真源、`:rules`/`:header` 进 block attributes、`tabular` 按列对齐导出。
AT1.6 `math-align`（行号/行级断页）出了设计并拆独立窗口。结果与证据见
[2026-12-AT1-array-and-table.md](2026-12-archive-batch.tar.gz) §8。

**2026-12-01（AS1）**：镜像内 agent 的 eval session + 只读 transcript 完成并归档：
`lisp-eval` / `eval-batch` 按对话（`chat:<chat-session-id>`）持久 package，
`(in-package ...)` 保留到同对话的下一次调用；`lisp-session` / `lisp-transcript`
只读，`lisp-session-reset` 清 package/history（transcript 保留 reset 标记；不是
image 回滚）。工具数 runtime-read 34 / runtime-dev 49；探针 16/16、`make test`
380/0 + 28/197、`make smoke` 5/5。结果与证据见
[2026-12-AS1-agent-session.md](2026-12-archive-batch.tar.gz) §7。

**2026-12-01（SF1/SP1/IM2/AE1）**：agent 开发面的四个窗口完成并归档：
SF1 顶层 form 的 source index 与整块替换（`lisp-source-outline` /
`lisp-source-form` / `lisp-source-replace-form`，revision CAS + dry-run）；
SP1 package/transcript 每会话快照（0600，重启懒读回）与显式
`lisp-session-replay`；IM2 `lisp-checkpoint` 重建配方 + child
`:replay-session`；AE1 tool-level suite（21 项，`make agent-eval`，不进
`make test`，model-level 未做）。工具数最终 37/54；四份证据各见归档文 §7。

**2026-12-03（MG1）**：`eikonal.image` 并入 `eikonal.eikon` 完成并归档：源码移到
包内 `image/`、顶层保留 `eikonal.image.asd`，系统名与 Lisp 包名不变；image 清单的
14 条命令与 teardown 并进 `eikon` 运行时包，包索引七→六。仓库快照见
[2026-12-MG1-eikonal-image-repo.tar.gz](2026-12-MG1-eikonal-image-repo.tar.gz)，
结果与回滚见 [2026-12-MG1-image-merge.md](2026-12-archive-batch.tar.gz)。

**2026-12-03（压缩归档）**：33 份 2026-11 归档（AQ1…roadmap，含四份已清空路线图）
打进 `2026-11-archive-batch5.tar.gz`，9 份 2026-12 任务打进
`2026-12-archive-batch.tar.gz`（包内与 HEAD 逐字节一致，解包后文件名不变）；
本页、主索引、CHANGELOG、status、tasks 与同级仓文档的链接改指包；
LM1/MI1/UD1/refoundation/decisions/document-migration 继续可读。

**2026-12-04（大规模归档 batch2）**：B/C/E/F/G/H/I 七份已完成任务文件与
B5 supervisor 审计打进 `2026-12-archive-batch2.tar.gz`；E4 系统合并审计与
H2–H4 决策记录打进 `2026-12-archive-decisions.tar.gz`；`tasks/` 队列只剩 A/D，主索引、
roadmap、tasks/README、CHANGELOG 与跨仓链接同步。

**2026-12-07（大规模归档 batch3）**：A/K/L/N/O/Q/R/S/T/U 十份已完成任务文件打进
`2026-12-archive-batch3.tar.gz`（包内文件名加 `2026-12-` 前缀）；D（human-acceptance）
与 V（design）当时留在 `tasks/`；主索引、roadmap、status、tasks/README、
hidpi/error-surface 的链接改指包。V 是同日新登记的三方评审落地线，已完成并于
2026-12-08 随 batch4 归档（[2026-12-archive-batch4.tar.gz](2026-12-archive-batch4.tar.gz)）。

**2026-12-14（大规模归档 batch16）**：LP1、GE1 两份任务文件与 7 份 bug ledger
（含 3 张 live 截图）打进 `2026-12-archive-batch16.tar.gz`；`tasks/` 只剩 README 与
`bugs/README.md`；主索引、status、tasks/README、caret/interaction-state/clim-fork/
model-and-interaction、dev/probes/README 的链接改指包。


## 为什么归档

拆包阶段（P0–P7）与 document-first 迁移（T1–T9b）已走完；0.2.0（2026-10-31）删完旧栈
（T8/M0），0.3.0（2026-11-03）收掉聊天 document 外观与 xref。计划里的目标与验收已经
完成，留在主索引会被误读成待办，所以统一移到这里。

## 内容

> 下表中链接指向 `2026-11-archive-batch2.tar.gz`～`2026-11-archive-batch5.tar.gz` /
> `2026-12-archive-batch.tar.gz` 的行，原文在对应包内（解包后文件名不变）；
> 指向单个 `.md` 的是本目录仍保留的可读文档。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| `2026-10-plan-0.2.0.md` | 0.1.9 之后 0.2.0 的范围、波次与验收 | 0.2.0 已发布 | [../status.md](../status.md)、[2026-11-platform-roadmap.md](2026-11-archive-batch5.tar.gz) |
| `2026-10-T8-remove-legacy.md` | T8/M0 旧栈删除任务：清单、验收与踩坑 | T8 完成 | [0.2.0](2026-11-archive-releases-0.1-0.2.tar.gz)、[../status.md](../status.md) §3.1 |
| `2026-10-post-T9-backlog.md` | document-first 之后的缺口队列与建议顺序 | 大部分被 0.2.0 收掉；剩余以 status §3 为准 | [../status.md](../status.md) §3 |
| [2026-11-EX1-export-layer.md](2026-11-archive-batch5.tar.gz) | 输出层：页面模型/分页、共享 CLIM 绘制层下沉（`eikonal.typesetting.clim`）、PNG 离屏 raster、SVG 矢量 painter、LaTeX 薄封装 | EX1.0–EX1.5 完成（2026-11-27；quick/full 绿、presentation 48/48、export 53+10、eikon 9 脚本）；LaTeX 实现仍在 eikonal.eikon（§8 风险 3），公式 SVG 等见 §10.5 | [../../code/export/README.md](../../code/export/README.md)、[../status.md](../status.md)、[../architecture.md](../architecture.md) |
| [2026-11-CD1-clim-device-capabilities.md](2026-11-archive-batch5.tar.gz) | CLIM 2D 设备能力：设备协议与离屏 raster、文字仿射（缓存 mask）、dash/cap/join、medium 裁剪合成、字体回退链、能力矩阵与审计 | WP1–WP8 完成并合并（`ca6f264`）；core 2101、raster 79、sdl2 137（软/硬窗口 104 点 mean 0.00）、审计 20、eikonal quick/full 绿 | [../../../eikonal.clim/documentation/clim-capabilities.md](../../../eikonal.clim/documentation/clim-capabilities.md)、[../status.md](../status.md) |
| [2026-11-HX1-hyperlink.md](2026-11-archive-batch5.tar.gz) | `eikonal.link` 并入 core 的 `eikonal.hyperlink` + `document-reference` 全链改名 `cross-reference` | HX1.0–HX1.5 完成；eikonal.link 仓库归档删除；quick 绿、eikon 9 脚本、hyperlink 审计 53 项 | [../hyperlink-system.md](../hyperlink-system.md)、[../package-index.md](../package-index.md)、[../status.md](../status.md) |
| [2026-12-SM1-smex-merge.md](2026-12-archive-batch.tar.gz) | `eikonal.smex` 从同级可安装包并入 core（`code/smex/`），随 `eikonal.editor` 默认加载；仓库快照归档 | SM1 完成；`make test`、`make smoke`、`make docs`、smex core 32/0 + provider 21/0；包索引八→七 | [../package-index.md](../package-index.md)、[../status.md](../status.md)、[../command-layer.md](../command-layer.md)、[../../CHANGELOG.md](../../CHANGELOG.md) |
| [2026-11-XR1-document-references.md](2026-11-archive-batch5.tar.gz) | 文档对象与文献引用：对象 identity、document-numbering 单一来源、引用索引、reference/figure、citation 与 :bibliography、LaTeX/PDF 字面号投影 | X1–X5 完成；eikonal.eikon 9 脚本、math 39 脚本全绿；object identity 21、numbering 16、reference index 26（0.20ms）、render 11、citation 16、export refs 10、PDF 5 | [eikonal.eikon/README.md](../../../eikonal.eikon/README.md)、[../status.md](../status.md)、[../eikon-mode.md](../eikon-mode.md)、[../typesetting.md](../typesetting.md) |
| [2026-11-XR1-review-fixes.md](2026-11-archive-batch5.tar.gz) | XR1 落地后的第一轮审查与修复：identity 共享、include 编号、figure 不计公式号、bibliography 时序、numeric 显示、XeLaTeX/caption/生成块导出 | 完成（2026-11-27；四仓提交 02a3c2a / 217f3fbb+eeb2ea1a / 341ea0f+8b5bfc9+3c72a16 / ff46271）；quick/full 绿，eikon 9 脚本、ebib 65+40+23、math 665 全绿 | [../status.md](../status.md)、[../eikon-mode.md](../eikon-mode.md)、[../typesetting.md](../typesetting.md)、[../../CHANGELOG.md](../../CHANGELOG.md) |
| [2026-11-MC2-math-cell-model.md](2026-11-archive-batch5.tar.gz) | 数学格模型收口：命名算符格（`∏/∑/sin/lim`）、统一 cell index、cell/ink API、复合格合成盒 | P0–P3 完成；`eikonal.math make test` 39 脚本全绿，typesetting 665/665，cell 不变量 1889 项 | [eikonal.math/README.md](../../../eikonal.math/README.md)、[../status.md](../status.md)、[../eikon-mode.md](../eikon-mode.md) |
| [2026-11-MC1-math-constructors.md](2026-11-archive-batch5.tar.gz) | 公式从 quoted-list AST 改为构造器 + `math-*` 语义节点；`big` 无 body；页面 `eikonal-use` 受控 import | §7 六条出口判据满足（MC1a/b/d/e 落地；MC1c 已由 MI3 归档完成） | [../formula-nodes.md](../formula-nodes.md)、[../eikon-mode.md](../eikon-mode.md)、[../status.md](../status.md) |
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

## 2026-12-07 归档批次（batch3）

A/K/L/N/O/Q/R/S/T/U 十份已完成任务文件打包在
[2026-12-archive-batch3.tar.gz](2026-12-archive-batch3.tar.gz)；包内文件名加
`2026-12-` 前缀。D（human-acceptance）与 V（design）仍留在
[../tasks/](../tasks/README.md)。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-A-page-dialect.md](2026-12-archive-batch3.tar.gz) | 页面格式与真实语料：A1–A8 迁移、888 页语料、placeholder 判据 | A 完成（2026-12-04）；tasks 队列只留 D/V | [../status.md](../status.md)、[2026-12-archive-batch14.tar.gz](2026-12-archive-batch14.tar.gz) |
| [2026-12-K-wiki-backlinks.md](2026-12-archive-batch3.tar.gz) | knowledge 双向链接：forward hyperlink + derived backlinks、B0–B7/B9/B10 | K 完成；B8 生成块与 183k 页是条件阶段，明确未做 | [../../../eikonal.knowledge/eikonal.wiki/README.md](../../../eikonal.knowledge/eikonal.wiki/README.md)、[../status.md](../status.md) |
| [2026-12-L-large-40mb-cjk.md](2026-12-archive-batch3.tar.gz) | 40MB 中文大文档承重：L0–L9、打开/保存/快照、单段只读与首排 5.3s | L 完成；中段键入另开 O，不把 L 读成“中段可编辑” | [../status.md](../status.md)、[2026-12-O-large-edit-latency.md](2026-12-archive-batch3.tar.gz) |
| [2026-12-N-knowledge-foundation.md](2026-12-archive-batch3.tar.gz) | knowledge 根基加固：N0–N6/N8、888 页语料基线、183k 条件项 | N 完成；183k 页与 1,296 页常驻未做 | [../../../eikonal.knowledge/README.md](../../../eikonal.knowledge/README.md)、[../status.md](../status.md) |
| [2026-12-O-large-edit-latency.md](2026-12-archive-batch3.tar.gz) | 40MB flat 页中段编辑：O0/O1、p50 99–114ms、p95 175–242ms | O 完成；O2/O3/O4 条件项未做，热路径转 V4 | [../status.md](../status.md)、[V](2026-12-archive-batch4.tar.gz) |
| [2026-12-Q-wiki-markdown-split.md](2026-12-archive-batch3.tar.gz) | wiki 依赖 markdown+math、OCR 职责外移：Q0–Q4 | Q 完成；408 本重转 1296 页/0 unresolved | [../../../eikonal.markdown/README.md](../../../eikonal.markdown/README.md)、[../status.md](../status.md) |
| [2026-12-R-font-scopes.md](2026-12-archive-batch3.tar.gz) | 字体作用域：分区/模式/文段三条粒度、font profile、P0–P5 | R 完成；`make font-scopes` 12/0 | [../../code/gui/clim-esa/base/ui-scale.lisp](../../code/gui/clim-esa/base/ui-scale.lisp)、[../status.md](../status.md) |
| [2026-12-S-review-plan.md](2026-12-archive-batch3.tar.gz) | 评审落地：S0 可重放现场、S1 吞错分类、S2 结构拆分、S3 事实源、S4/S5 | S0–S5 完成；跟踪项转 V2/V3 | [V](2026-12-archive-batch4.tar.gz)、[../../dev/traces/](../../dev/traces/) |
| [2026-12-T-gui-quality.md](2026-12-archive-batch3.tar.gz) | GUI 质量：T0 视觉基线、T1 token、T2 字体层级、T3 HiDPI、T4 错误面、T5 安全带 | T 已由作者接受（2026-12-07）；T3b 原生渲染 deferred | [V](2026-12-archive-batch4.tar.gz)、[../../dev/visual-belt.sh](../../dev/visual-belt.sh) |
| [2026-12-U-image-chain-closure.md](2026-12-archive-batch3.tar.gz) | image 链路：U0–U8 身份/变更入账/撤销/写锁/权限/stale/replay | U 完成（2026-12-06） | [../debugging.md](../debugging.md)、[../status.md](../status.md) |

## 2026-12-08 归档批次（batch4）

CK1/CM1/D/DO1/DP1/DT1/ER2/GM1/GP1/IN1/KN1/PF1/PF2/PK1/PS1/RF1/RH1/RH2/TM1/TR1/
TX1/V 二十二份已完成任务文件，加上随后完成的 GP2、CM2、IS1、NL1、TF1、SM2
（`2026-12-GP2-package-export-cleanup.md` 等六份），共二十八份打包在
[2026-12-archive-batch4.tar.gz](2026-12-archive-batch4.tar.gz)；包内文件名加
`2026-12-` 前缀。`tasks/` 只剩 IS1（in-progress）与 README。同日把两份审查报告
打包为 [2026-12-archive-reviews.tar.gz](2026-12-archive-reviews.tar.gz)，见
「代码审查报告（打包）」。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-CK1-checker-cleanup.md](2026-12-archive-batch4.tar.gz) | 检查器清理：删掉全部文本扫描器、门禁目标与提交钩子，规则回到人工核对 | CK1 完成（2026-12-07）；只留 `make test` / `test-fast` / `smoke` | [../no-gates.md](../no-gates.md) §7、[../tasks/README.md](../tasks/README.md) |
| [2026-12-CM1-caret-motion.md](2026-12-archive-batch4.tar.gz) | 光标移动/删除语义收敛：位置表示、移动单位、删除范围三层统一 | CM1.1–CM1.6 落地（2026-12-07） | [../document-model.md](../document-model.md)、[../interaction-state.md](../interaction-state.md) |
| [2026-12-CM2-caret-model-continuation.md](2026-12-archive-batch4.tar.gz) | 光标模型续：position/point 投影收口 + 公式 C-k/段落协议 | CM2.0–2.2 完成（2026-12-08）；surface 直写 11→0，公式模型 24/0、真实 surface 33/0 | [../interaction-state.md](../interaction-state.md)、[../extension-protocol.md](../extension-protocol.md)、[../../dev/probes/check-caret-point.lisp](../../dev/probes/check-caret-point.lisp) |
| [2026-12-D-editor-correctness.md](2026-12-archive-batch4.tar.gz) | 编辑器正确性债：分窗、块文档、布局、焦点；D1–D10 与自动证据 | D 于 2026-12-08 由作者接受关闭，窗口用眼验收退役 | [../status.md](../status.md) §1、[../document-model.md](../document-model.md) |
| [2026-12-DO1-document-cards.md](2026-12-archive-batch4.tar.gz) | 卡片/表格/代码框：从字符拼框改为文档对象 + 绘制协议 | DO1.1–DO1.5 落地（2026-12-07） | [../document-model.md](../document-model.md)、[../typesetting.md](../typesetting.md) |
| [2026-12-DP1-document-path-edit.md](2026-12-archive-batch4.tar.gz) | document 写路径：嵌套注解与跨块 fragment；DP1.3 判定不开 | DP1.0/1.1/1.2/1.4 完成（2026-12-08） | [../document-model.md](../document-model.md) §2.7 |
| [2026-12-DT1-document-property-tests.md](2026-12-archive-batch4.tar.gz) | document 代数 property tests：生成器 + 13 条定律 L1–L13 | 100 seed 进 `make test`，32.5 万例探针（2026-12-08） | [../document-model.md](../document-model.md) |
| [2026-12-ER2-error-restarts.md](2026-12-archive-batch4.tar.gz) | 模型层条件与 restart：错误按类型可恢复 | ER2.1–ER2.5 落地（2026-12-08） | [../error-surface.md](../error-surface.md) |
| [2026-12-GM1-gui-modernization.md](2026-12-archive-batch4.tar.gz) | 阅读版式、聊天选择框与界面细节；GM1.4 侧栏按决定不做 | GM1.1a/1.1b/1.2/1.3/1.3b 落地（2026-12-08） | [../theme.md](../theme.md)、[../gui-packages.md](../gui-packages.md) |
| [2026-12-GP1-gui-packages.md](2026-12-archive-batch4.tar.gz) | GUI 包切分：platform / chat / surface 三包 | GP1.0/1.1 完成（base 213→99）；GP1.2/1.3 决定不做（2026-12-08） | [../gui-packages.md](../gui-packages.md)、[../package-index.md](../package-index.md) |
| [2026-12-GP2-package-export-cleanup.md](2026-12-archive-batch4.tar.gz) | BASE 包导出壳清理：三态绑定审计后删 103 个空壳、保留 26 个设计符 | GP2.0–2.3 完成（2026-12-08）；BASE missing 123→0，`check-package-bindings` 严格模式 0 | [../gui-packages.md](../gui-packages.md) §5、[../tasks/README.md](../tasks/README.md)、[../../dev/probes/check-package-bindings.lisp](../../dev/probes/check-package-bindings.lisp) |
| [2026-12-IN1-derived-caches.md](2026-12-archive-batch4.tar.gz) | 派生缓存与坐标收敛：把「记得失效」变成结构 | IN1.0–1.2 + IN1.3 第一片；剩余调用点记为债务（2026-12-08） | [../architecture.md](../architecture.md)、[../document-model.md](../document-model.md) |
| [2026-12-IS1-image-selfdev-loop.md](2026-12-archive-batch4.tar.gz) | image 自开发闭环：一个写入口、一个读入口、一个已验证代 | IS1.0–1.6 全部落地（2026-12-08）；真实窗口工具回合 43/0 | [../status.md](../status.md) §1、[../debugging.md](../debugging.md) |
| [2026-12-KN1-gesture-names.md](2026-12-archive-batch4.tar.gz) | 按键表收敛：一个规范事件 / 一张名字表 / 一个描述函数 | K0–K4 落地（2026-12-07） | [../interaction-state.md](../interaction-state.md)、[../../../eikonal.clim/silex/windowing/standard-keys.lisp](../../../eikonal.clim/silex/windowing/standard-keys.lisp) |
| [2026-12-NL1-native-library.md](2026-12-archive-batch4.tar.gz) | 原生文献库：自写 `.ebib` 数据库（eikonal.ebib v2） | NL1.0–1.7 落地（2026-12-08）；2.0.0/API 14；latex `.ebib`→`.bbl`、eikon 页头通过 | [../../../eikonal.ebib/docs/native-library-plan.md](../../../eikonal.ebib/docs/native-library-plan.md)、[../status.md](../status.md) |
| [2026-12-PF1-page-preamble.md](2026-12-archive-batch4.tar.gz) | `.eikon` 页格式：导言 + definitions + pagedata，命名空间 = 操作符白名单 | PF1.0–PF1.6 落地（2026-12-07） | [../eikon-mode.md](../eikon-mode.md)、[../../../eikonal.eikon/README.md](../../../eikonal.eikon/README.md) |
| [2026-12-PF2-page-run-styles.md](2026-12-archive-batch4.tar.gz) | `.eikon` 页面 run 级样式与注解序列化 | G1–G3 落地（2026-12-08） | [../eikon-mode.md](../eikon-mode.md)、[../document-model.md](../document-model.md) |
| [2026-12-PK1-packaging-release.md](2026-12-archive-batch4.tar.gz) | 打包与发布演练：让 1.0.0 真的能装 | PK1.0 归档脚本、PK1.1 演练、PK1.2 tag/pin（2026-12-08） | [../releases/1.0.0.md](../releases/1.0.0.md)、[../../dev/build-package-archive.sh](../../dev/build-package-archive.sh) |
| [2026-12-PS1-persistence-smoke.md](2026-12-archive-batch4.tar.gz) | 持久化与冒烟探针：chat store / autosave / smoke | PS1.0 24/24、PS1.1 9/0、PS1.2 22/22（2026-12-08） | [../status.md](../status.md) §1、[../../dev/README.md](../../dev/README.md) |
| [2026-12-RF1-regression-fixes.md](2026-12-archive-batch4.tar.gz) | 2026-12-07 复核修复：回归、证据与元数据 | RF1.0–RF1.7 落地；RF1.7 输入交 RH2.1/RH2.4（2026-12-08） | [../status.md](../status.md)、[../../../eikonal.harness/docs/rf1-7-boundaries.md](../../../eikonal.harness/docs/rf1-7-boundaries.md) |
| [2026-12-RH1-harness-replan.md](2026-12-archive-batch4.tar.gz) | harness 重规划：从移植到产品内核 | RH1.0–RH1.4 完成（2026-12-07） | [../../../eikonal.harness/docs/native-architecture.md](../../../eikonal.harness/docs/native-architecture.md) |
| [2026-12-RH2-lisp-native.md](2026-12-archive-batch4.tar.gz) | harness 的 Lisp 原生加固：回合恢复、场景评测与 image 事实源 | RH2.0–RH2.6 完成；v0 codec 与超 800 行文件记为可数债务（2026-12-08） | [../../../eikonal.harness/docs/debt.sexp](../../../eikonal.harness/docs/debt.sexp) |
| [2026-12-SM2-mx-latency.md](2026-12-archive-batch4.tar.gz) | M-x 选择器延迟：一次重画、便宜背景、输入合帧 | P0–P3 落地（2026-12-08）；show p95 4 ms、16 字符连打 21 ms 一次重画；`check-smex-latency` 12/0 | [../interaction-state.md](../interaction-state.md)、[../../dev/probes/check-smex-latency.lisp](../../dev/probes/check-smex-latency.lisp) |
| [2026-12-TM1-theme-settings.md](2026-12-archive-batch4.tar.gz) | 界面设置收进 theme：分层设计（v2） | TM1.1–TM1.5 落地（2026-12-07） | [../theme.md](../theme.md) |
| [2026-12-TF1-theme-fonts.md](2026-12-archive-batch4.tar.gz) | 字体接进主题：设置、派生样式与运行时应用 | TF1.0–1.3 落地 + 1.4 文档（2026-12-08）；`check-theme-fonts` 26/0；A/B 选 B | [../theme.md](../theme.md)、[../theme-settings-plan.md](../theme-settings-plan.md) |
| [2026-12-TR1-workbench-traces.md](2026-12-archive-batch4.tar.gz) | 工作台端到端轨迹：三条最危险写路径 | 轨迹一 12/0、轨迹二 5/0、轨迹三 11/0（2026-12-08） | [../../dev/traces/](../../dev/traces/) |
| [2026-12-TX1-transaction-context.md](2026-12-archive-batch4.tar.gz) | 事务上下文：一个值 + 线程归属 | TX1.1–TX1.5 落地（2026-12-08） | [../document-model.md](../document-model.md) §2.7 |
| [2026-12-V-review-followup.md](2026-12-archive-batch4.tar.gz) | 三方评审落地：证据、错误与发布；不建门禁 | V0–V5 落地（2026-12-07） | [../status.md](../status.md)、[../no-gates.md](../no-gates.md) |

## 2026-12-09 归档批次（batch5）

CG1/EX5 两份已完成任务文件打包在
[2026-12-archive-batch5.tar.gz](2026-12-archive-batch5.tar.gz)；包内文件名加
`2026-12-` 前缀。`tasks/` 队列清空，只剩 README。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-CG1-clim-foundation.md](2026-12-archive-batch5.tar.gz) | CLIM 根基回归：accept/对话框/document record/聊天增量/input context/布局 gadget/ESA 收编，CG1.0–1.7 | CG1 完成（2026-12-09，带偏差）；拖拽 translator、surface CLIM accept、焦点 input context 未独立验证，`presentation-accept`/`%place-windows` 保留 | [../clim-foundation.md](../clim-foundation.md)、[../clim-fork.md](../clim-fork.md)、[../../dev/probes/](../../dev/probes/) |
| [2026-12-EX5-export-into-core.md](2026-12-archive-batch5.tar.gz) | `eikonal.export` 按 core 内部输出层收进 `code/export/`，四个系统名与 API 不变 | EX5.0–5.4 完成（2026-12-09）；旧同级 checkout 已 tag/bundle 退役，EX5.5 另开 | [../../code/export/README.md](../../code/export/README.md)、[../package-index.md](../package-index.md)、[../architecture.md](../architecture.md) |

## 2026-12-09 归档批次（batch6）

CG2 一份已完成任务文件打包在
[2026-12-archive-batch6.tar.gz](2026-12-archive-batch6.tar.gz)；包内文件名加
`2026-12-` 前缀。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-CG2-clim-completion.md](2026-12-archive-batch6.tar.gz) | CG1 补完：CG1.5 surface accept/焦点、CG1.4 聊天刷新、CG1.3 大文档 record、CG1.6 布局收尾 | CG2 完成（2026-12-09，带偏差）：CG2.1 完成；CG2.2 消息级 cache 以实测判为无收益；CG2.3 保留 scene；CG2.4 `%place-windows` 保留 | [../clim-foundation.md](../clim-foundation.md)、[../../dev/probes/](../../dev/probes/)、[../tasks/README.md](../tasks/README.md) |

## 2026-12-10 归档批次（batch7）

SK1（sketch 演示动画）、CM3（光标缝隙模型）与 PF1.7（`.eikon` pagedata zlib）
三份已完成任务文件打包在
[2026-12-archive-batch7.tar.gz](2026-12-archive-batch7.tar.gz)；包内文件名保持
`2026-12-` 前缀。`tasks/` 队列清空。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-SK1-sketch-animation.md](2026-12-archive-batch7.tar.gz) | sketch 演示动画对象：`eikonal.sketch`（只依赖 CLIM）+ `.eikon` 的 `sketch-object`，显式 run、惰性动画、行内对象鼠标协议/指针捕获、会话命令表键盘焦点 | 完成（2026-12-10，SK1.1–1.5；SK1.6 可选未做）。核心 `make test` 383/0，sketch 套件 48/0，eikon `check-sketch` 30/0 | [../eikon-mode.md](../eikon-mode.md) §13、[../systems.md](../systems.md)、[../package-index.md](../package-index.md) |
| [2026-12-CM3-caret-gap-model.md](2026-12-archive-batch7.tar.gz) | 光标缝隙模型一次归一：缝隙代数、行携带位置/内容行索引、caret-stop 移动、同容器嵌套 `DOCUMENT-REPLACE`、plain/rendered 文本投影 | 完成（2026-12-10，T1–T5 + T2 尾巴）。旧 `LAYOUT-CARET` 家族已删；`make test` 383/0、`make smoke` 22/0，探针 10/0+8/0+7/0 | [../document-model.md](../document-model.md) §2.4、[../typesetting.md](../typesetting.md) §4–5、[../status.md](../status.md) §3.1 |
| [2026-12-PF1.7-pagedata-zlib.md](2026-12-archive-batch7.tar.gz) | `.eikon` pagedata 的 zlib 压缩：条目可按 `:compression :zlib` 声明，写端 `:auto`（≥1 KiB 且省 ≥2%），读端只认声明、坏数据报 `page-data-corrupt` | 完成（2026-12-10）。`check-page-pagedata` 26/0、`check-eikon-format` 42/0、`make test` 383/0 | [../eikon-mode.md](../eikon-mode.md) §3、[../../CHANGELOG.md](../../CHANGELOG.md) |

## 2026-12-10 归档批次（batch8）

PA1（Lisp AI 写入的 paredit 闸门）与 CG4（CLIM 根基夯实）两份已完成任务文件打包在
[2026-12-archive-batch8.tar.gz](2026-12-archive-batch8.tar.gz)；包内文件名保持
`2026-12-` 前缀。`tasks/` 队列清空。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-PA1-lisp-paredit-ai.md](2026-12-archive-batch8.tar.gz) | AI 写 Lisp 的括号平衡闸门：`paredit-mode`、`|...|`/`\` 扫描、`PAREDIT_UNBALANCED` 事务回滚、`call-command` 白名单、`:paredit` 状态 | 完成（2026-12-10，PA1.0–PA1.5；PA1.6 不扩展，PA1.7 暂缓）。`check-paredit-ai` 38/0；`make test` 383/0 | [../status.md](../status.md) §1、[../status.md](../status.md)、[../../dev/probes/](../../dev/probes/) |
| [2026-12-CG4-clim-foundation-consolidation.md](2026-12-archive-batch8.tar.gz) | CLIM 根基夯实：retained content、跨帧增量、overlay、布局协议、设备/字体与收口 | 完成（2026-12-10，带偏差）：页窗口 retained content、光标/选区记录独立、overlay adapter、manual rack 例外、字体多级链；50 字 ≤2 块、独立 overlay pane、图片仿射/device recording/拖拽未做 | [../clim-foundation.md](../clim-foundation.md)、[../status.md](../status.md) §1/§3、[../../dev/probes/](../../dev/probes/) |

## 2026-12-12 归档批次（batch9）

EM1（自开发标准/repair 模式）、EM2（产品 document-first 模式）与 EM3（live-first
repair，负结果）三份已完成任务文件打包在
[2026-12-archive-batch9.tar.gz](2026-12-archive-batch9.tar.gz)；包内文件名保持
`2026-12-` 前缀。这三份已从 `tasks/` 移出（EM4 标记取消，2026-12-14 归档 batch15）。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-11-EM1-own-standard-mode.md](2026-12-archive-batch9.tar.gz) | eikonal 自己的标准模式：身份/路由/证据/自托管四段 prompt、`:repair` 工具面与预算、真 bug 对照 | 完成（带偏差，2026-12-11）；真 bug 一次通过、一次失败；模式 prompt/预算已进 harness | [2026-12-archive-batch14.tar.gz](2026-12-archive-batch14.tar.gz) §7、[../../code/chat/harness/harness-mode-prompt.lisp](../../code/chat/harness/harness-mode-prompt.lisp)、[../status.md](../status.md) §1 |
| [2026-12-11-EM2-product-standard-mode.md](2026-12-archive-batch9.tar.gz) | 产品 document-first 模式：P0 文档上下文、P1 三工具档、P2 编辑/撤销、P3 公式/写作、P4 任务集 | 完成（带偏差，2026-12-12）；默认仍 `:editor-act`，自动切档不做；`:document` 档与 context 已落地 | [../../code/chat/harness/harness-mode.lisp](../../code/chat/harness/harness-mode.lisp)、[../status.md](../status.md) §1 |
| [2026-12-11-EM3-live-first-repair.md](2026-12-archive-batch9.tar.gz) | live-first repair：回合快照、`repair-verify`、bash 门、worktree 缓存、隔离 clone 对照 | 完成（负结果，2026-12-11）；能修好但仍约 1.3× tokens / 1.7× steps；S3 门默认关 | [../../code/chat/harness/harness-tool-registration-platform.lisp](../../code/chat/harness/harness-tool-registration-platform.lisp)、[../status.md](../status.md) §1 |


## 2026-12-12 归档批次（batch10）

FM1、FM2 全局、FM2 S4bc、FM3、DC1、SD1、RK1、EA1、EV1、VR1、MM1、DR1、UP1、CG5、
CG3 十五份已完成任务文件与 5 张 live 截图打包在
[2026-12-archive-batch10.tar.gz](2026-12-archive-batch10.tar.gz)；包内文件名保持原名。
归档当时 `tasks/` 只留 FM4/UC1/CG6；三者已在 batch11（2026-12-13）归档。
包内截图：`fm1-live-{mx,chat-input,ask-pane}.png`、
`2026-12-12-FM3-ask-pane-live-{open,submitted}.png`；原文中的相对链接解包后可用。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-12-FM1-focus-pointer-model.md](2026-12-archive-batch10.tar.gz) | 焦点模型：navigable/cursor/binding/projection、L0–L3 合同、C1–C31、GUI 运行时合同 | 完成（带偏差，2026-12-12）；caret 直写 28、活窗 L3 未跑 | [../focus-model.md](../focus-model.md)、[FM4](2026-12-archive-batch11.tar.gz) |
| [2026-12-12-FM2-global-focus-manager.md](2026-12-archive-batch10.tar.gz) | 全局焦点管理器：context registry、modal LIFO、history、pane 切换 | 完成（带偏差，2026-12-12）；per-frame、restore-target、live L3 | [../focus-model.md](../focus-model.md)、[FM4](2026-12-archive-batch11.tar.gz) |
| [2026-12-12-FM2-S4bc-child-environment-focus.md](2026-12-archive-batch10.tar.gz) | 表格单元格/公式的 navigable 适配：位置派生 scope、Tab 退出、跨仓 formula | 完成（带偏差，2026-12-12）；hit-test、`:script`、GUI 方向键、live L3 | [../tables.md](../tables.md)、[../math-mode.md](../math-mode.md)、[FM4](2026-12-archive-batch11.tar.gz) |
| [2026-12-12-FM3-ask-pane-form.md](2026-12-archive-batch10.tar.gz) | ASK-PANE 自绘垂直表单：字段模型、焦点环、IME、提交/校验/超时 | 完成（带偏差，2026-12-12）；OS 键注入受阻，活窗未逐项跑 | [../../code/gui/clim-esa/ask-form.lisp](../../code/gui/clim-esa/ask-form.lisp)、[../focus-model.md](../focus-model.md) |
| [2026-12-12-DC1-document-cursor-pure-motion.md](2026-12-archive-batch10.tar.gz) | document cursor 纯层运动引擎：位置/单位/边界、edit/focus 同一运动语义 | 完成（2026-12-12）；line 列保留 vs focus 行首、paragraph 口径、tree line 去重未做 | [../../code/buffer/storage/document-motion.lisp](../../code/buffer/storage/document-motion.lisp)、[UC1](2026-12-archive-batch11.tar.gz) |
| [2026-12-11-SD1-self-dev-turn-safety.md](2026-12-archive-batch10.tar.gz) | 自开发回合安全：turn prompt 读租约/pins、不执行工作树脚本 | 完成（2026-12-11）；探针 10/0 | [../../AGENTS.md](../../AGENTS.md) §开发环路、[../../dev/README.md](../../dev/README.md) |
| [2026-12-11-RK1-record-reuse-placement-key.md](2026-12-archive-batch10.tar.gz) | 段落复用键补 placement 维度：内容键 + 每行 box-x 快照 | 完成（2026-12-11）；探针 9/0 | [../../code/gui/clim-esa/document-surface-layout.lisp](../../code/gui/clim-esa/document-surface-layout.lisp) |
| [2026-12-11-EA1-editor-act-reversibility.md](2026-12-archive-batch10.tar.gz) | editor-act 副作用：破坏性命令 checkpoint、settle、restore | 完成（2026-12-11）；探针 11/0 | [../../dev/README.md](../../dev/README.md)、[../../code/chat/harness/](../../code/chat/harness/) |
| [2026-12-11-EV1-finish-evidence-artifact.md](2026-12-archive-batch10.tar.gz) | finish 证据落盘：截图新鲜度、scene 身份、commit trailer | 完成（2026-12-11）；探针 9/0 | [../debugging.md](../debugging.md) §4.1、[../../dev/finish-check.sh](../../dev/finish-check.sh) |
| [2026-12-11-VR1-verifier-independent-recheck.md](2026-12-archive-batch10.tar.gz) | verifier 只读 git + 在父提交跑探针，得 VERDICT: PASS | 完成（S1/S2/S3） | [../debugging.md](../debugging.md) §4.1、[../../dev/README.md](../../dev/README.md) |
| [2026-12-11-MM1-multimodal-admission-and-ab.md](2026-12-archive-batch10.tar.gz) | 多模态准入与 A/B：IHDR、attachment 失败原因、PNG wire fixture | 完成（S1/S2/S3；2 条图像实跑） | [../../../eikonal.harness/docs/](../../../eikonal.harness/docs/)、[../focus-model.md](../focus-model.md) |
| [2026-12-11-DR1-docs-and-cross-repo-reconcile.md](2026-12-archive-batch10.tar.gz) | 文档与跨仓对账：工具数 22、action-space 断言、CG5/status/package-index | 完成（2026-12-11） | [../status.md](../status.md)、[../package-index.md](../package-index.md) |
| [2026-12-11-UP1-table-cell-up-down.md](2026-12-archive-batch10.tar.gz) | 表格单元格上/下循环：候选行按屏幕几何与方向判重 | 完成（2026-12-11）；合成表格未造出同一屏幕格，活窗 steps 未跑 | [../tables.md](../tables.md)、[../../code/base/document-focus-table.lisp](../../code/base/document-focus-table.lisp) |
| [2026-12-CG5-paragraph-incremental.md](2026-12-archive-batch10.tar.gz) | 段落级跨帧增量 record：key 不变复用，编辑只重录受影响段 | 完成（带偏差，2026-12-11）；presentation 活窗点击未做 | [../clim-foundation.md](../clim-foundation.md)、[../../code/gui/clim-esa/document-surface-layout.lisp](../../code/gui/clim-esa/document-surface-layout.lisp) |
| [2026-12-CG3-clim-single-truth.md](2026-12-archive-batch10.tar.gz) | CLIM 单一显示真相：document surface 全量走 output record，删 scene | 完成（带偏差，2026-12-10）；retained record 原型回退、跨帧增量/独立 overlay 未做 | [../clim-foundation.md](../clim-foundation.md) |

## 2026-12-13 归档批次（batch11）

CG6、FM4、UC1 三份已完成任务文件打包在
[2026-12-archive-batch11.tar.gz](2026-12-archive-batch11.tar.gz)；包内文件名保持原名。
`tasks/` 当时只留 EM4（取消留档）与 `bugs/`（独立 ledger）；UC2（UC1.8 的
binding 状态接入）已在 batch12 完成。三份任务页的显式偏差以包内
「结果」一节为准，当前实现状态以 [../status.md](../status.md)、[../focus-model.md](../focus-model.md)
与 [../model-and-interaction.md](../model-and-interaction.md) 为准。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-12-CG6-clim-projection-runtime.md](2026-12-archive-batch11.tar.gz) | CLIM 投影运行时：唯一 damage 队列、projection-pane、caret/selection decoration、interaction target、focus routing API | 完成（带偏差，2026-12-12）；CLIM test 2216/0、新探针 12/11/18/10/11/8 全绿；presentation 有效性与活窗 L3 未做 | [../clim-foundation.md](../clim-foundation.md)、[../focus-model.md](../focus-model.md)；`eikonal.clim` `8bce104` |
| [2026-12-12-FM4-focus-context-graph.md](2026-12-archive-batch11.tar.gz) | 焦点上下文图：context 树 + active path + modal layer、scope 代数、binding 叶子、path 事务/queue/deferred、port 迁移 | 完成（带偏差，2026-12-13）；F4.0–F4.7；binding-stack 作为叶子兼容缓存保留；port 写点 0、导出 428；活窗 L3 未跑 | [../focus-model.md](../focus-model.md)、[../interaction-state.md](../interaction-state.md)；`code/focus/manager.lisp`、`code/gui/clim-esa/focus-target.lisp` |
| [2026-12-12-UC1-document-cursor-projection.md](2026-12-archive-batch11.tar.gz) | document/cursor/selection/projection 根基统一：UC0–UC1.7，UC1.8 拆 UC2，UC1.9 收口 | 完成（带偏差，2026-12-12）；cursor/selection/goal 单真、document-focus-view、damage adapter；活窗 L3 未跑；`.md` 第二份文本跨仓遗留 | [../model-and-interaction.md](../model-and-interaction.md)、[../document-model.md](../document-model.md)、[../caret.md](../caret.md) |

## 2026-12-13 归档批次（batch12）

UC2 一份已完成任务文件打包在
[2026-12-archive-batch12.tar.gz](2026-12-archive-batch12.tar.gz)；包内文件名保持原名。
UC1.8 拆出的 L2 binding 状态接入：cursor/selection/goal 进 FM4 的 binding 叶子；
`tasks/` 当时只剩 EM4（取消留档）与 `bugs/`（独立 ledger）；LP1 在 2026-12-14
登记（design），BL1 见 batch13。任务页的显式偏差以包内「结果」一节为准。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-13-UC2-binding-state.md](2026-12-archive-batch12.tar.gz) | binding/binding-snapshot 带 cursor 的 anchor/selection-active-p/goal/marks；active path 叶子投影；主编辑 `current-binding`；A→B→A/OS 焦点不丢状态 | 完成（2026-12-13，带偏差）；`eikonal.focus/tests` 536/0、`check-focus-binding` 22/0、`make test-fast` 536/0、`make test` 383/0；port 写点 0、导出 441；活窗 L3/`make smoke` 未跑 | [../focus-model.md](../focus-model.md)、[../model-and-interaction.md](../model-and-interaction.md)、[../status.md](../status.md)；`code/focus/types.lisp`、`code/gui/clim-esa/focus-pane-manager.lisp`、[../../dev/probes/check-focus-binding.lisp](../../dev/probes/check-focus-binding.lisp) |

## 2026-12-14 归档批次（batch13）

BL1（自开发闭环的脊梁）一份已完成任务文件打包在
[2026-12-archive-batch13.tar.gz](2026-12-archive-batch13.tar.gz)；包内文件名保持原名。
四片 BL1.1–BL1.4 全部完成并活镜像验收；`tasks/` 之后只留 LP1、GE1（design）与
`bugs/`（独立 ledger）。任务页的显式偏差以包内
「结果」一节为准。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-13-BL1-bug-loop-spine.md](2026-12-archive-batch13.tar.gz) | 自开发闭环的脊梁：票对象 + `bug` 平台工具 + 症状入口（票/crash 进 case brief）+ `repair-verify close:true` 收口 | 完成（2026-12-14）；四片探针 31/0、`bug` 工具活镜像走通、症状入口 20/0（父红）、收口 13/0（父红）；`repair-verify` 已进 `runtime-dev` | [../../dev/README.md](../../dev/README.md) §开发环路、[../../dev/finish-check.sh](../../dev/finish-check.sh)、[../debugging.md](../debugging.md) §4.1 |

## 2026-12-14 归档批次（batch14）

2026-12 收敛路线图（A–I 九条线）一份已完成文档打包在
[2026-12-archive-batch14.tar.gz](2026-12-archive-batch14.tar.gz)；包内文件名为
`2026-12-roadmap-convergence.md`（原 `documentation/roadmap.md`）。A–I 全部收口、
D 于 2026-12-08 由作者接受；路线图关闭后不再回开。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-roadmap-convergence.md](2026-12-archive-batch14.tar.gz) | 2026-12 收敛路线图：唯一验收场景（9 步）、九条工作线 A–I、波次与依赖、不做清单、进度与后续模式线（EM1–EM3、PA1 括号闸门） | 完成（A–I 全部收口；D 于 2026-12-08 接受）；§7.1 的「原生 edit/write/apply_patch 路由到编辑器事务」仍是未开候选 | [../status.md](../status.md)、[../tasks/README.md](../tasks/README.md)、[../no-gates.md](../no-gates.md) |

## 2026-12-14 归档批次（batch15）

EM4（Runtime-native loop）一份**取消（dropped）**的任务文件打包在
[2026-12-archive-batch15.tar.gz](2026-12-archive-batch15.tar.gz)；包内文件名保持原名。
S1–S3 已交付并保留（`patch-form` / `repair-attempt` / case brief /
`repair-verify finish:true`），S4（预热 / 工具面）不再续。2026-12-14 复核当天 GUI
修复过程后，后续投入转 [GE1（已归档 batch16）](2026-12-archive-batch16.tar.gz)（证据环 +
冷启动守卫），不复活 EM4。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-12-EM4-runtime-native-loop.md](2026-12-archive-batch15.tar.gz) | 自开发回合成本：delta 编辑 + 原子尝试（S1）、case brief（S2）、repair-finish（S3）、预热与工具面（S4，未做） | 取消（2026-12-12）：真 bug 对照未更省（tokens 1.04× / steps 1.24×），S2.4 负结果（100 steps / 152.6k tokens）；2026-12-14 复核 GUI 修复过程后确认瓶颈在活镜像取证与冷启动 | [../../dev/probes/check-startup-frame.lisp](../../dev/probes/check-startup-frame.lisp)、[../../dev/README.md](../../dev/README.md) |

## 2026-12-14 归档批次（batch16）

LP1、GE1 两份任务文件与 7 份 bug ledger（含 3 张 live 截图 / 2 份 scene 侧车文件）
打包在 [2026-12-archive-batch16.tar.gz](2026-12-archive-batch16.tar.gz)；包内文件名保持原名。
2026-12-14 用户取消 tasks 里的任务：LP1.3 记为 dropped、GE1 不再跟进，状态目录里
未收口的 5 张票以 `:closed` + 取消备注收口；`tasks/` 只剩队列规则
[../tasks/README.md](../tasks/README.md) 与 ledger 规则
[../tasks/bugs/README.md](../tasks/bugs/README.md)。`bugs/` 是独立工作记忆 ledger，
按用户要求与任务页一起归档；之后新建的 ledger 仍写 `documentation/tasks/bugs/`。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-14-LP1-incremental-transcript-layout.md](2026-12-archive-batch16.tar.gz) | 转录区增量版面：LP1.0 四段计时、LP1.1 投影增量化（47→3ms）、LP1.2 重放增量与状态行指纹（跟底 29–34ms，排除 GC）；LP1.3 排版层首帧只到四段拆分基线（434ms = 投影 1 + 冷排版 78 + 擦除 137 + 录制 35 + 回放 161） | LP1.0–1.2 完成（2026-12-14）；LP1.3 开工后同日按用户要求取消（dropped），切片 A/B/C 不续 | [../../dev/probes/measure-first-paint-split.lisp](../../dev/probes/measure-first-paint-split.lisp)、[../status.md](../status.md) |
| [2026-12-14-GE1-gui-evidence-loop.md](2026-12-archive-batch16.tar.gz) | GUI 证据环与冷启动守卫：GE1.1 `paint-report`（notify/present/差集）、GE1.2 离屏冷启动守卫进 `repair-verify` 默认回归 | GE1.1/GE1.2 完成（2026-12-14）；同日按用户要求取消后续跟进 | [../../dev/probes/check-startup-frame.lisp](../../dev/probes/check-startup-frame.lisp)、[../../dev/README.md](../../dev/README.md)、[../debugging.md](../debugging.md) §4.1 |
| [2026-12-11-caret-cell-asymmetry.md](2026-12-archive-batch16.tar.gz) | 光标格左右/上下不对称（S1+S2 已提交，S3/S4 未做） | 取消（2026-12-14 用户要求）；不修，现场与探针保留 | [../caret.md](../caret.md)、[../interaction-state.md](../interaction-state.md) |
| [2026-12-11-caret-trap-in-blocks.md](2026-12-archive-batch16.tar.gz) | 光标困在块里循环 | fixed（2026-12-11；S3 细胞邻居落地，纵向/横向单调探针 3/0） | [../caret.md](../caret.md)、[../interaction-state.md](../interaction-state.md) |
| [2026-12-11-gui-frame-geometry.md](2026-12-archive-batch16.tar.gz) | GUI 帧几何 / 重绘所有权 | 取消（2026-12-14 用户要求）；离屏探针绿、真窗未确认 | [../clim-fork.md](../clim-fork.md)、[../model-and-interaction.md](../model-and-interaction.md) |
| [2026-12-11-user-bubble-far-left.md](2026-12-archive-batch16.tar.gz) | 用户气泡文字跑到最左 | fixed（用户确认 L3；L1 回归探针 7/0） | [../chat.md](../chat.md) |
| [2026-12-13-chat-turn-sheet-not-grafted.md](2026-12-archive-batch16.tar.gz) | 选择框弹出时卡顿，chat turn 线程报 sheet not grafted | closed（票 `20261213-223617-8650`） | [../../code/gui/clim-esa/chat](../../code/gui/clim-esa/chat)、[../chat.md](../chat.md) |
| [2026-12-13-cursor-stutter-status-modified.md](2026-12-archive-batch16.tar.gz) | 编辑区快速移动光标卡顿 | 取消（2026-12-14 用户要求）；L1 探针与数字保留 | [../interaction-state.md](../interaction-state.md)、[../../code/gui/clim-esa/document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp) |
| [2026-12-14-bug.md](2026-12-archive-batch16.tar.gz) | 滚轮滚动后对话区残影严重（票 `20261214-100923-5726`） | closed（票已收口） | [../clim-foundation.md](../clim-foundation.md)、[../caret.md](../caret.md)、[../../code/gui/clim-esa/document-surface-paint.lisp](../../code/gui/clim-esa/document-surface-paint.lisp) |

包内截图：`caret-wheel-after.png`、`ghost-l3-forced.png`、`ghost-l3-scrolled.png`、
`wheel-ghosting-after.png`（及两份 `.scene.sexp`）；原文中的相对链接解包后可用。

## 已清空的路线图（2026-11-27）

| 文档 | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-11-platform-roadmap.md](2026-11-archive-batch5.tar.gz) | 工作台分层（L0–L3）与 P0/P1/P3/P4 阶段；原平台路线，2026-11-07 降级为个人排序参考 | 无未完成阶段（2026-11-26）；P3 对外目标取消，P4 是现行工作方式 | [../architecture.md](../architecture.md)、[../status.md](../status.md)、[../tasks/README.md](../tasks/README.md) |
| [2026-11-roadmap.md](2026-11-archive-batch5.tar.gz) | document-first 编辑面骨架、四条不变量、数据真相表与 mode 能力模型 | 无未完成项（2026-11-26）；UD1 Stage 0–5 已完成 | [../architecture.md](../architecture.md)、[../document-model.md](../document-model.md)、[../status.md](../status.md) |
| [2026-11-engineering-roadmap.md](2026-11-archive-batch5.tar.gz) | 工程健康度 Q2：验证可信、失败可见、面积机制；A/B/C 排序与止损 | 十二项全部收口（2026-11-11），无未完成项（2026-11-26） | [../status.md](../status.md)、[dev/README.md](../../dev/README.md) |
| [2026-11-editing-roadmap.md](2026-11-archive-batch5.tar.gz) | 编辑面 Q3（Genera 线）：`accept`、块 presentation、增量重画、文档槽、agent handle | 无未完成项（2026-11-26）；G3 已取消，G6 已归档 | [../status.md](../status.md)、[../architecture.md](../architecture.md) |

## 旧版本说明

0.1.0–0.4.1 的发布说明都在这里：0.1.0–0.2.1 打包进
[2026-11-archive-releases-0.1-0.2.tar.gz](2026-11-archive-releases-0.1-0.2.tar.gz)，
0.3.0–0.4.1 打包进
[2026-11-archive-releases-0.3-0.4.tar.gz](2026-11-archive-releases-0.3-0.4.tar.gz)
（链接文本仍是原文件名）：
[0.1.0](2026-11-archive-releases-0.1-0.2.tar.gz)、
[0.1.1](2026-11-archive-releases-0.1-0.2.tar.gz)、
[0.1.9](2026-11-archive-releases-0.1-0.2.tar.gz)、
[0.2.0](2026-11-archive-releases-0.1-0.2.tar.gz)、
[0.2.1](2026-11-archive-releases-0.1-0.2.tar.gz)、
[0.3.0](2026-11-archive-releases-0.3-0.4.tar.gz)、
[0.3.1](2026-11-archive-releases-0.3-0.4.tar.gz)、
[0.4.0](2026-11-archive-releases-0.3-0.4.tar.gz)、
[0.4.1](2026-11-archive-releases-0.3-0.4.tar.gz)。当前版本（0.8.0）的发布说明在
[../releases/README.md](../releases/README.md)。

## 单独归档的 2026-11 任务

| 文档 | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-11-CB1-ebib-citation-object.md](2026-11-archive-batch5.tar.gz) | `.eikon` 文档与 ebib 的 citation 对象：插入/author-year 显示/打开/汇总，P1/P2 闭环；P3 只落查询基础，P4 转入 XR1 | 窗口判据完成（2026-11-26；`check-ebib-page` 40、`check-ebib-ui` 23、ebib core 65、eikonal quick、eikon `make test` 全绿）；P3/P4 后续项见归档文 §14 与 XR1 | [../status.md](../status.md)、[CB1 归档文](2026-11-archive-batch5.tar.gz) §14、[XR1](2026-11-archive-batch5.tar.gz) X4 |
| [2026-11-BK1-eikon-styles.md](2026-11-archive-batch5.tar.gz) | eikon style 分层与书籍规模：P0 守卫、P1 style 基础设施、P2 include/生成块/骨架；P3–P5 为后续 | 窗口判据 P0–P2 完成（2026-11-26；`check-eikon-scale/style/include` 等）；P3–P5 未开工，边界见归档文 §10 | [../eikon-mode.md](../eikon-mode.md)、[../status.md](../status.md)、[BK1 归档文](2026-11-archive-batch5.tar.gz) |
| [2026-11-EL1-eikon-large-files.md](2026-11-archive-batch5.tar.gz) | `.eikon` 单文件 20MB+：行索引/惰性盒、增量几何、流式写、只读分页；4–24MiB 可编辑、50MB 只读 | P0–P5 完成（2026-11-26；20MiB 打开 1.9s/滚动 3ms/改一段 36ms；`check-eikon-scale` 25、`check-source-pager` 12） | [../status.md](../status.md)、[EL1 归档文](2026-11-archive-batch5.tar.gz) |
| [2026-11-LR1-lisp-review-backlog.md](2026-11-archive-batch5.tar.gz) | Lisp 评价后的还债队列 ER1/PB1/GB1/DI1/TD1，含当时的顺序与判据 | 队列清空，五个子项均已完成并归档（2026-11-26） | [../status.md](../status.md)、[LR1 归档文](2026-11-archive-batch5.tar.gz) |
| [2026-11-G6-format-profile.md](2026-11-archive-batch5.tar.gz) | Markdown 格式 profile：canonical writer/0-80 语料 shape、source/document 双模式、source 纯文本缓冲区、raw span 表删除、一次性 normalize + blame ignore | 完成（2026-11-25；markdown 5 文件 50/50、canonical 13/13、modes 11/11、tree 67/67、full 门禁与 `make docs` 绿） | [../document-model.md](../document-model.md)、[../architecture.md](../architecture.md)、[../status.md](../status.md)、[2026-11-editing-roadmap.md](2026-11-archive-batch5.tar.gz)；`tasks/` 清空 |
| [2026-11-GB1-gui-split.md](2026-11-archive-batch3.tar.gz) | GUI 拆分 P3：七个 feature 系统、`focus-target` CLOS、GUI 坐标收进 `document-surface-location`、所有代码文件 ≤500 行/≤25 定义、长函数/长文件切开 | 完成（2026-11-25；full 门禁、eikon 39/85/24、focus 15/15、`check-file-size` OK、`make docs`/`make internals` 绿） | [../architecture.md](../architecture.md)、[../status.md](../status.md)、[../archive/2026-11-LR1-lisp-review-backlog.md](../archive/2026-11-archive-batch5.tar.gz)；LR1 队列清空 |
| [2026-11-PB1-package-boundary.md](2026-11-archive-batch3.tar.gz) | 包边界 P2：`eikonal.api` 收到 80 个协议/入口并去掉 GUI/chat、`eikonal.editor.api` 承接旧 383 面、base 拆成 core/buffer/storage/mode/page/file-io、GUI 前缀清零、`::` 预算 | 完成（2026-11-24；full 门禁、API 34/34、九个包测试、`make docs`/`make internals` 全绿） | [../architecture.md](../architecture.md)、[../status.md](../status.md)、[../archive/2026-11-LR1-lisp-review-backlog.md](../archive/2026-11-archive-batch5.tar.gz)；下一项 GB1 |
| [2026-11-DI1-document-invariants.md](2026-11-archive-batch3.tar.gz) | document 不变量 P4：strict 模式的结构/行索引检查、10k 步随机编辑 fuzz、undo 后 revision 单调 | 完成（2026-11-24；`check-document-invariants` 7/7、10k 步 0 违反、full 门禁与 `make docs` 绿；不是门禁） | [../document-model.md](../document-model.md)、[../status.md](../status.md)、[../archive/2026-11-LR1-lisp-review-backlog.md](../archive/2026-11-archive-batch5.tar.gz) |
| [2026-11-TD1-small-debts.md](2026-11-archive-batch3.tar.gz) | 小账 P5：`make style` 绿、伪常量用 `defparameter` 的结论、只支持 SBCL 的 `#-sbcl` 政策、Lisp 模式「够用」决定、`gui-commands` 已知限制 | 完成（2026-11-24；style 381 文件 0 问题、`make docs` 绿；每条都有结论或明确不做） | [STYLE.md](../../STYLE.md) §7、[COMPATIBILITY.md](../../COMPATIBILITY.md)、[../status.md](../status.md) |
| [2026-11-ER1-error-recovery.md](2026-11-archive-batch3.tar.gz) | 错误恢复 P1：命令边界 `:recoveries`、五个边界 restart、`with-noted-errors` 去手写行号、GUI `ignore-errors` 收口 | 完成（2026-11-24；`ignore-errors` 382→103、手写 `"函数:行"` 324→0、`check-command-recovery` 17/17、full 门禁与 `make docs` 绿） | [../status.md](../status.md)、[../archive/2026-11-LR1-lisp-review-backlog.md](../archive/2026-11-archive-batch5.tar.gz)；下一项 PB1 |
| [2026-11-EF1-eikon-format-v1.md](2026-11-archive-batch5.tar.gz) | `.eikon` v1：真 CL reader、`eikonal-version`/`requires` 页头、页面操作符白名单、缺 provider/运行时失败的 `placeholder-object`、写端从内容推导头部 | 完成（2026-11-24；eikon format/mode/surface 39+85+24、link 全套、image 44、math objects 70、latex 235、quick 门禁与 `make docs` 绿；9 条出口判据均有测试） | [../eikon-mode.md](../eikon-mode.md)、[../extension-protocol.md](../extension-protocol.md)、[../status.md](../status.md)；后续还债见 [../archive/2026-11-LR1-lisp-review-backlog.md](../archive/2026-11-archive-batch5.tar.gz) |
| [2026-11-CP3-formula-presentation.md](2026-11-archive-batch4.tar.gz) | 公式 presentation：source box → 子式/算子 handle、点击/键盘 accept、describe/copy、wrap/replace（含 undo）、算子字形投影 | 完成（2026-11-24；quick/full 绿、`check-formula-presentation` 25 项、真实窗口子式与算子点击/编辑/undo） | [../status.md](../status.md)、[../tasks/README.md](../tasks/README.md)；队列剩 MR1 |
| [2026-11-MR1-math-design-review.md](2026-11-archive-batch5.tar.gz) | 数学包设计审查：typesetting P0-A–E、输入/提交/状态/坐标/API 双实现收敛、P2 错误处理/全局状态/测试/文档/打包 | 完成（2026-11-24；math 18 个 check 脚本、typesetting 665/665、`make docs` 绿） | [../status.md](../status.md)、[../README.md](../README.md) |
| [2026-11-MI3-typed-run-input.md](2026-11-archive-batch5.tar.gz) | MI3：纯 token 分类器、单一 `commit-formula-token`、run 身份/undo、模板逃逸开关、随机键性质测试；MC1c：编辑引擎读写节点（叶子/模板/选区/fence/几何） | 完成（2026-11-25；math `make test` 27 个脚本 + typesetting；`check-token-*`/`check-commit-atomicity`/`check-node-paths` 全绿） | [../status.md](../status.md)、[../../CHANGELOG.md](../../CHANGELOG.md)、[../../../eikonal.math/docs/math-editing-roadmap.md](../../../eikonal.math/docs/math-editing-roadmap.md) |
| [2026-11-MI2-incremental-input.md](2026-11-archive-batch5.tar.gz) | 公式增量输入引擎：键入串只表示当前 token、运算符按优先级包左操作数、空槽是下一个键入位置、连续键入一条 undo、退格不写 TEXT；新增 `input-engine.lisp` | 完成（2026-11-24；`check-formula-typing-engine` 44 项、math `make test` 全绿；真实窗口试用未单独留记录） | [../status.md](../status.md)、[../../CHANGELOG.md](../../CHANGELOG.md)；后续设计债见 [2026-11-MR1-math-design-review.md](2026-11-archive-batch5.tar.gz) |
| [2026-11-CP2b-block-fold.md](2026-11-archive-batch5.tar.gz) | 结构化文本折叠：heading/list-item 的 view-state 状态、layout 隐藏节点、光标自动展开、`C-c TAB`/M-x 与 `…` 标记 | 完成（2026-11-23；quick/full 绿、`check-block-fold` 12 项、真实窗口折叠/展开） | [../status.md](../status.md)、[../tasks/README.md](../tasks/README.md)；公式 presentation 仍是 CP3 |
| [2026-11-CP2-structured-text.md](2026-11-archive-batch5.tar.gz) | 结构化文本 presentation：list-item/code-block/quote/link 类型，标题升降、列表缩进、块移动、代码语言、表格行列/排序、link-open 与 Markdown 属性编辑写回 | 完成（2026-11-23，P0–P2；quick/full 绿、真实窗口命令、两份 presentation 审计与 markdown 49 项写回测试） | [../status.md](../status.md)、[../tasks/README.md](../tasks/README.md)；P3 折叠拆到 CP2b |
| [2026-11-CP1-clim-presentation.md](2026-11-archive-batch5.tar.gz) | CLIM presentation 脊柱：节点 → presentation 的 handle/kind/可见盒 record，以及 P1 的 accept（点击/键盘路径/Esc/候选高亮） | 完成（2026-11-23，P0+P1；quick/full 绿、真实窗口 accept+undo、`check-presentation` 48 项） | [../status.md](../status.md)、[../tasks/README.md](../tasks/README.md)；P2 结构化文本 / P3 公式 / P4 文档收口见归档文 §9.3 |
| [2026-11-EP1-eval-protocol.md](2026-11-archive-batch3.tar.gz) | eval 协议：结构化 `eval-result`、child 默认、live 审批、eval log；API v15 | 完成（2026-11-13），2026-11-14 归档 | [../status.md](../status.md) §3、[../chat.md](../chat.md) |
| [2026-11-RP1-repl-image.md](2026-11-archive-batch3.tar.gz) | agent 的 eval/test 闭环 + image：child/core、`run-test`/`run-audit`、inspect/backtrace、socket | 完成（2026-11-13），2026-11-14 归档 | [../status.md](../status.md) §3、[../chat.md](../chat.md) |
| [2026-11-LM1-lisp-mode.md](2026-11-LM1-lisp-mode.md) | 宿主 Lisp 模式：核心自带 `eikonal.lisp-mode`，package/reader/eval-defun、xref、font-lock | 完成（2026-11-13），2026-11-14 归档 | [../status.md](../status.md)、[../architecture.md](../architecture.md) §1.3 |
| [2026-11-GS1-gate-speed.md](2026-11-archive-batch3.tar.gz) | 门禁速度与全量回归：56 分钟 → 3.5–4 分钟、分组/并行、失败与环境账 | 完成（2026-11-13），2026-11-14 归档 | [../status.md](../status.md) §1、[../../dev/README.md](../../dev/README.md) |
| [2026-11-ST1-startup-fast.md](2026-11-archive-batch3.tar.gz) | 交互启动速度：warm 源码 vs core、`--core` 预检 + 回退、Quicklisp 单次加载 | 完成（2026-11-13），2026-11-14 归档 | [../status.md](../status.md) §1、[../../dev/README.md](../../dev/README.md) |
| [2026-11-LV1-live-session.md](2026-11-archive-batch3.tar.gz) | live 会话式连续写：会话级审批 grant、`eval-batch`、`:approval :session`、撤销/状态栏 | 完成（2026-11-14），同日归档 | [../status.md](../status.md) §3、[../chat.md](../chat.md) §5 |
| [2026-11-MI1-math-input.md](2026-11-MI1-math-input.md) | 数学输入层：部分结构、自动配对、标识符、M-f/M-s、Delete/Shift/Esc、击键性能门槛 | 完成（2026-11-23，full 151/151 后归档） | [../status.md](../status.md)、[../../../eikonal.math/docs/math-editing-roadmap.md](../../../eikonal.math/docs/math-editing-roadmap.md) |
| [2026-11-UD2-buffer-tree-parity.md](2026-11-archive-batch5.tar.gz) | buffer/tree 存储对偶：页面元素 ↔ 节点一套映射、`DOCUMENT-SHAPE`、块的能力边界、命令层去后端分支、两条新审计 | 完成（2026-11-22，full 148/148 后归档） | [../document-model.md](../document-model.md) §2.1.1、[../architecture.md](../architecture.md) §3.1、[../../CHANGELOG.md](../../CHANGELOG.md) |
| [2026-11-GC1-gui-batch-closeout.md](2026-11-archive-batch4.tar.gz) | GUI/公式批次收口：三仓提交、file-size 棘轮恢复、full 跑过当前代码、GUI 修复带同源断言 | 完成（2026-11-22，quick 21/21 + 真实窗口冒烟后归档） | [../../CHANGELOG.md](../../CHANGELOG.md)、[../status.md](../status.md) §1、[../document-model.md](../document-model.md) |
| [2026-11-DL1-dev-loop.md](2026-11-archive-batch4.tar.gz) | 把 image/eval 接回开发环路：frame eval、截图、事件环、失败现场、超时治理、repl 环路 | 完成（D0–D5，2026-11-21 归档；原 §5 回放判据已被当天的修复取代） | [../../dev/README.md](../../dev/README.md)、[../status.md](../status.md) §1 |
| [2026-11-DS1-single-storage.md](2026-11-archive-batch2.tar.gz) | 单一存储（目标 D）：去掉 Cluffer，document 节点树成为唯一存储；P0–P4、基准与验收 | 完成（2026-11-10），2026-11-12 归档 | [../status.md](../status.md) §3、[../document-model.md](../document-model.md) |
| [2026-11-CL1-remove-cluffer-from-clim.md](2026-11-archive-batch2.tar.gz) | 从 eikonal.clim 摘掉 Cluffer：Edward input editor 换树内 line-buffer，删同级 `../cluffer` | 完成（2026-11-10，0.4.1），2026-11-12 归档 | [../status.md](../status.md) §3.4、[COMPATIBILITY.md](../../COMPATIBILITY.md) |
| [2026-11-refoundation-roadmap.md](2026-11-refoundation-roadmap.md) | 再奠基：eikonal 语义主干 + harness Lisp 化；Cut 0–4、3b/3c、P0/P1/P2 与剩余顺序 | 2026-11-07 收口、2026-11-08 P1 三项落地；2026-11-12 归档 | [../status.md](../status.md)、[2026-11-engineering-roadmap.md](2026-11-archive-batch5.tar.gz) |
| [LM1-foundation-last-mile.md](2026-11-archive-batch2.tar.gz) | 地基最后一公里：命令元数据唯一源、自省同源、document 写路径边界、API 稳定/实验分层 | 2026-11-03 完成（§7），已归档 | [../status.md](../status.md)、[../tasks/README.md](../tasks/README.md) |
| [CH1-chat-ui-foundation.md](2026-11-archive-batch2.tar.gz) | 聊天输入框/焦点地基：focus-target、统一编辑命令、重绘契约、稳定 session、浮层层 | 2026-11-03 完成（A–E，§7），已归档 | [../status.md](../status.md)、[../tasks/README.md](../tasks/README.md) |
| [chat-ui-audit.md](2026-11-archive-batch2.tar.gz) | CH1 之前的聊天输入框框架性检查：五套模型、问题与证据 | CH1 已完成，问题已收敛；作为历史检查报告归档 | [CH1-chat-ui-foundation.md](2026-11-archive-batch2.tar.gz)、[../status.md](../status.md) |
| [2026-11-eikon-mode-plan.md](2026-11-archive-batch2.tar.gz) | eikon 模式 P2.6 规划：`.eikon` 页面、格式/模式/迁移与阶段 | 已落地；2026-11-14 旧 `.eik` 退役后现行文档重写，规划归档 | [../eikon-mode.md](../eikon-mode.md) |
| [2026-11-UD1-unified-document.md](2026-11-UD1-unified-document.md) | 统一 document 与可编辑块：路径位置、Markdown 源保真树、块/单元格渲染与编辑、旧路清理 | Stage 0–5 完成（2026-11-05），交付见 §10 | [../status.md](../status.md)、[2026-11-roadmap.md](2026-11-archive-batch5.tar.gz) |
| [2026-11-WB1-word-boundary.md](2026-11-archive-batch5.tar.gz) | 词边界统一：`next-word-boundary`、buffer/document 适配器、Stage 3/4 的 core 机制 | 完成（core，2026-11-05）；分词器包外置 | [../status.md](../status.md) §3.1 |
| [2026-11-EV1-eval-harder.md](2026-11-archive-batch2.tar.gz) | Tier B 评测加难：12 任务 × 3 = 36/36 仍饱和 | 已收口，判据未满足 | [../status.md](../status.md) §4、[2026-11-platform-roadmap.md](2026-11-archive-batch5.tar.gz) P2 |
| [2026-11-Q1-engineering-health.md](2026-11-archive-batch3.tar.gz) | 工程健康度：变异自检、属性测试/fuzz、冷启动、两条架构缝、文档漂移 | 完成（2026-11-05） | [../status.md](../status.md) §4 |
| [2026-11-Q1-A1-audit-inventory.md](2026-11-archive-batch2.tar.gz) | Q1-A1 产出：20 个审计盘点 + 12 个升级候选 | Q1 产出，只读 | [2026-11-Q1-engineering-health.md](2026-11-archive-batch3.tar.gz) |
| [2026-11-Q1-B6-inventory.md](2026-11-archive-batch2.tar.gz) | Q1-B6 产出：16 个删除/保留候选与风险 | Q1 产出，只读 | [2026-11-Q1-engineering-health.md](2026-11-archive-batch3.tar.gz) |
| [2026-11-Q1-B7-drill.md](2026-11-archive-batch2.tar.gz) | Q1-B7 产出：只读文档写最小包的冷启动演练与卡点 | Q1 产出，只读 | [2026-11-Q1-engineering-health.md](2026-11-archive-batch3.tar.gz) |
| [2026-11-W1-cut3a-gate-report.md](2026-11-archive-batch2.tar.gz) | Cut 3a 第一片：`gate-report.sexp`、`manifest.sexp`、`--changed` | 完成（2026-11-06），2026-11-08 归档 | [dev/README.md](../../dev/README.md)、[../status.md](../status.md) |
| [2026-11-W2-cut1d-tree-surface.md](2026-11-archive-batch2.tar.gz) | Cut 1d：树 surface 的 IME / 搜索回归 | 完成（2026-11-06），2026-11-08 归档 | [../status.md](../status.md) §3.1 |
| [2026-11-W3-cut2-command-outcome.md](2026-11-archive-batch2.tar.gz) | Cut 2：`command-outcome`、恢复选择器、5 条 restart | 完成（2026-11-06，tag `cut-2`），2026-11-08 归档 | [../status.md](../status.md) §3.1、[../command-layer.md](../command-layer.md) |
| [2026-11-W4-command-handoff.md](2026-11-archive-batch2.tar.gz) | 命令交接：frame accessor 与 minibuffer 重绘断言 | 完成（2026-11-08），同日归档 | [../status.md](../status.md) |
| [2026-11-LP1-deep-lispification.md](2026-11-archive-batch2.tar.gz) | harness 深层 Lisp 化：object-first、restart、event-message、拆 god files | 完成（2026-11-08），同日归档；2026-11-16 决策收口 | [../../../eikonal.harness/docs/history/2026-12-harness-history.tar.gz](../../../eikonal.harness/docs/history/2026-12-harness-history.tar.gz)（包内 `lispification-status.md`）§9–§10 |

document-first 迁移的索引与压缩包仍单独保留：

| 文档 | 内容 | 现行替代 |
| :--- | :--- | :--- |
| [2026-10-document-migration.md](2026-10-document-migration.md) | T1–T9b / D1 的任务与总规划索引 | [../architecture.md](../architecture.md)、[../status.md](../status.md) |

## 决定、设计笔记与保留理由

| 文档 | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [decisions.md](decisions.md) | 删除 / 停止 / 暂缓的决定记录（C4）：日期、为什么、在哪取回或复查 | 只读决定记录；能力事实不在这里 | [2026-11-engineering-roadmap.md](2026-11-archive-batch5.tar.gz) C1/C4、[../status.md](../status.md) |
| [2026-11-G3s-incremental-spike.md](2026-11-archive-batch2.tar.gz) | Q2-A2：CLIM 增量重画的调用点、耗时对比与「CLIM 省不了什么」的实测 | G3 于 2026-11-11 暂停，spike 作为当时的判断依据归档 | [2026-11-editing-roadmap.md](2026-11-archive-batch5.tar.gz) G3s / G3 |
| [2026-11-G5-agent-presentation-notes.md](2026-11-archive-batch2.tar.gz) | G5 剩余部分：agent 结果里可点 presentation 的三个方向与代价 | 只做到设计笔记，未实施；G5 仍按 editing-roadmap 排期 | [2026-11-editing-roadmap.md](2026-11-archive-batch5.tar.gz) G5 |
| [2026-11-swallow-rationale.md](2026-11-archive-batch2.tar.gz) | B1 停点：剩下 `ignore-errors` 的分类保留理由与新增代码规则 | 数值已随清理变化，保留理由仍作为当时的分类依据 | [../../dev/README.md](../../dev/README.md)、[../no-gates.md](../no-gates.md) §7 |


## 代码审查报告（打包）

工作区根目录散落的 `eikonal-review-*.md` 于 2026-11-21 统一打包；2026-12-08 又补了
2026-11-23 与 2026-12-04 两份（[2026-12-archive-reviews.tar.gz](2026-12-archive-reviews.tar.gz)）。
解包后文件名不变。
报告是**当时的审查现场**，结论以现行 [../status.md](../status.md) 与
[../../CHANGELOG.md](../../CHANGELOG.md) 为准。

| 文档（压缩包内） | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [eikonal-review-2026-11-15.md](2026-11-archive-reviews.tar.gz) | 代码审查（HEAD `e0a76aa5`）：架构/门禁基线；指出 `check-chat-list.lisp` 多余右括号导致门禁红 | 问题已修，报告只读 | [../../CHANGELOG.md](../../CHANGELOG.md)「全量审查修复」、[../status.md](../status.md) |
| [eikonal-review-2026-11-15-round2.md](2026-11-archive-reviews.tar.gz) | 第二轮审计（HEAD `fa724035`）：输入事务/回滚、`C-x l` 挂起等 | 修复已合入 | [../../CHANGELOG.md](../../CHANGELOG.md)「第二轮审查修复」 |
| [eikonal-review-2026-11-16-full.md](2026-11-archive-reviews.tar.gz) | 全量审查（HEAD `ac8da148`，143/143）：代码、文档与门禁 | 只读 | [../status.md](../status.md) |
| [eikonal-review-2026-11-16-gui.md](2026-11-archive-reviews.tar.gz) | GUI 显示审查（HEAD `9b6aea5c`）：真实离屏 frame 的几何/排版问题 | 多数在门禁覆盖之外，留作现场 | [../status.md](../status.md) §3 |
| [eikonal-review-2026-11-21.md](2026-11-archive-reviews.tar.gz) | 最近一周审查（HEAD `035625d3`，254 个提交） | 只读 | [../status.md](../status.md)、[../../CHANGELOG.md](../../CHANGELOG.md) |
| [eikonal-review-2026-11-23.md](2026-12-archive-reviews.tar.gz) | 自开发评估（HEAD `e771c7a7` + 未提交工作树）：对当天 WIP 快照的只读审查 | 只读 | [../status.md](../status.md)、[../../CHANGELOG.md](../../CHANGELOG.md) |
| [review-2026-12-04-eikon-large-knowledge-links.md](2026-12-archive-reviews.tar.gz) | EL1 大文档与 knowledge 链接层审查：按「20MB 承诺 / 丢数据 / 链接可用」排序 | 只读 | [../status.md](../status.md)、[../eikon-mode.md](../eikon-mode.md) |

> **2026-11-28（AQ1 / EX2 / EX3 / EX4）**：审批/提问选择框（AQ1）修好并做活窗口
> 假审批验证；窗格 SVG 逐像素收口（EX3）完成，`M-x export-pane-svg` 带 `C-u`
> 路径、CFF 轮廓与 20 次资源审计，sample 窗格比较 mean 0.1441 / ink 0.9706 /
> shift (0,0)；LaTeX 可编译回归（EX4）完成，`:engine` 分叉 + ASCII 数学 +
> `:cite` 通道，quapi 两遍 pdflatex 0 error。四份结果见各自归档文。

### 2026-11-28 本批（AQ1 / EX2 / EX3 / EX4）

| 文档 | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-11-AQ1-approval-choice.md](2026-11-archive-batch5.tar.gz) | 审批/提问选择框不弹出：先立 choice/overlay，命令错误也按取消交回；状态文案、13 项审计、活窗口假审批截图 | 修好并验证；真实按键注入/destructive 审批未跑 | `chat/questions-ask.lisp`、`chat-status.lisp`、`dev/audits/check-approval-choice.lisp` |
| [2026-11-EX2-pane-svg-export.md](2026-11-archive-batch4.tar.gz) | 窗格视图 SVG 导出：`M-x export-pane-svg` 用窗格 layout/几何出图，懒加载 export | EX3 收口（C-u、CFF、公式逐字、资源、比较脚本） | `document-export-commands.lisp`、EX3 归档 |
| [2026-11-EX3-pane-svg-parity.md](2026-11-archive-batch5.tar.gz) | 窗格 SVG 逐像素：FreeType/CFF 轮廓、公式逐字、20 次资源、`compare-pane-svg.py`、审计 31 项 | 出口判据满足；公式极端 kerning 留后续 | `eikonal.clim` 字体轮廓、`eikonal.export/svg.lisp`、`dev/tools/compare-pane-svg.py` |
| [2026-11-EX4-latex-export-compile.md](2026-11-archive-batch5.tar.gz) | LaTeX 导出可编译：`:engine :xelatex/:pdflatex`、ASCII 数学、`:cite`、空白/文献表、24 项审计 | 出口判据满足；quapi 11 页（旧 12 页是临时脚本写法） | `eikonal.eikon/export-latex.lisp`、`eikonal.math/latex-export.lisp`、`dev/audits/check-eikon-latex-compile.lisp` |

## 2026-11-30 收口批次（LR2–LR18 / BF1 / CR1 / GF1 / GT1）

除 CR1 与 GT1 外，本批文档已打包进
[2026-11-archive-batch4.tar.gz](2026-11-archive-batch4.tar.gz)；下表中指向该包的行，
链接文本仍是原文件名，解包后文件名不变。

| 文档 | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-11-IMG1-image-drawing.md](2026-11-archive-batch5.tar.gz) | 图片/绘图：`image-object` provider facade、SVG 路径/源码、PDF 页 provider、DSL 代码绘图、figure/LaTeX assets 与编辑命令 | 完成（2026-11-30；image 测试 6 文件、pdf 3 文件、eikon figure/export 9/9；`make test` 377） | [../status.md](../status.md) §2、[../tasks/README.md](../tasks/README.md) |
| [2026-11-LD1-lisp-native-debug.md](2026-11-archive-batch5.tar.gz) | Lisp 原生调试/打磨：`debug-report`（condition/restarts/backtrace/input/document/evals，≤8KB）、`lisp-debug-report`/`lisp-methods`/`lisp-who-*`/`lisp-slots`/`lisp-state`、scenario DSL + 5 场景、strict 模式、命令边界 `:retry/:continue/:skip/:abort`、metrics/profile/cover/snap-diff | 完成（2026-11-30；`make test` 377、`make smoke` 5/5、repro 5/5、live 7/7；修 5 个真实 bug） | [../debugging.md](../debugging.md)、[../status.md](../status.md) §1、[../tasks/README.md](../tasks/README.md) |
| [2026-11-GT1-gate-teardown.md](2026-11-archive-batch5.tar.gz) | 拆掉批处理门禁（编排/策略/报告/锁/红棘轮），保留 document model / transaction / paths / api-surface 4 条断言，做成 in-process `make test`；验证下沉到 `make test` / `dev/repl.sh` / `dev/repro/` | 完成（2026-11-30；`make test` 377 + 纯层 28/185 全绿，`make smoke` 5/5；GT1.7 跨线程检查留 GT2） | [dev/checks/README.md](../../dev/checks/README.md)、[AGENTS.md](../../AGENTS.md)、[../status.md](../status.md) §1 |
| [2026-11-LR2-core-hardening.md](2026-11-archive-batch4.tar.gz) | 核心加固 P0：`define-page-function`、API docstring 守卫、事务 O(1) 内容快照、undo/redo 恢复、注解/路径边界、命令宏去重与清理 | 完成（2026-11-29；document 25/25、`BUILD-OK`；backend/布局/存储/lisp-mode 另开 LR3–LR18） | [../status.md](../status.md)、[../document-model.md](../document-model.md)、[../architecture.md](../architecture.md) |
| [2026-11-LR3-backend-protocol.md](2026-11-archive-batch4.tar.gz) | session backend 协议化：公开 `session-backend` 仍答关键字，内部持 CLOS backend 对象并按泛函数分派 | 完成（2026-11-30；buffer/tree/builder 行为一致、document 25/25、`BUILD-OK`） | [../status.md](../status.md)、[../document-model.md](../document-model.md) |
| [2026-11-LR4-api-surface-generation.md](2026-11-archive-batch4.tar.gz) | API 面单一来源：manifest v2 是唯一手写来源，`--write` 生成 `:export` 与 `*api-surface*` | 完成（2026-11-30；80 导出 67/5/8、`--check` 通过且 `--write` 幂等） | [../api-stability.md](../api-stability.md)、[../package-index.md](../package-index.md) |
| [2026-11-LR5-lisp-mode-cache.md](2026-11-archive-batch4.tar.gz) | lisp-mode 读缓存：顶层 form 边界与 `IN-PACKAGE` 按 document revision / 弱哈希缓存 | 完成（2026-11-30；form 边界与 `read-buffer-form` 逐点一致、`BUILD-OK`） | [../mode-system.md](../mode-system.md)、[../package-index.md](../package-index.md) |
| [2026-11-LR6-paint-visible-range.md](2026-11-archive-batch4.tar.gz) | 绘制从可见行开始：`paint-typeset-layout` 用 `layout-line-index` 二分求可见行区间 | 完成（2026-11-30；typesetting 171/171；无 clip 仍整篇） | [../typesetting.md](../typesetting.md)、[../status.md](../status.md) |
| [2026-11-LR7-chat-layout-rollback.md](2026-11-archive-batch4.tar.gz) | 聊天列显隐的布局回滚：`set-chat-visible` 出错时恢复主行/info 行孩子、可见标志与焦点 | 完成（2026-11-30；正常路径不变，回滚路径未真实窗口演练） | [../architecture.md](../architecture.md)、[../status.md](../status.md) |
| [2026-11-LR8-lisp-mode-structural.md](2026-11-archive-batch4.tar.gz) | lisp-mode 结构化高亮第一片：`DEF*` 名字与 `IN-PACKAGE`/`DEFPACKAGE` 包名 face | 完成（2026-11-30；REPL 四个 span/face 全对） | [../mode-system.md](../mode-system.md) |
| [2026-11-LR9-splice-allocation.md](2026-11-archive-batch4.tar.gz) | 节点向量 splice 分配优化：一次分配 + 三段 `replace`，200k 行基准 | 完成（2026-11-30；insert 49→46ms；完整 rope 未做，先 profile） | [../status.md](../status.md)、[../document-model.md](../document-model.md) |
| [2026-11-LR10-caret-point-sync.md](2026-11-archive-batch4.tar.gz) | caret 唯一公开 setter：`session-set-caret` 同时写 caret 与 buffer point，GUI 不再直接 setf | 完成（2026-11-30；全仓只剩一处实现、REPL 1:1、`BUILD-OK`） | [../document-model.md](../document-model.md)、[../architecture.md](../architecture.md) |
| [2026-11-LR11-annotation-projection.md](2026-11-archive-batch4.tar.gz) | 注解投影：`document-annotations-projection-p`，text-buffer 不再写没人读的 `%annotations` 槽 | 完成（2026-11-30；document 25/25、`BUILD-OK`） | [../document-model.md](../document-model.md) |
| [2026-11-LR12-line-index-freshness.md](2026-11-archive-batch4.tar.gz) | 行索引 freshness：编辑路径更新过 line-starts 后外层 `:after` 不再清掉 | 完成（2026-11-30；200k 行连续插入 21.1→3.9ms/次、document 25/25） | [../status.md](../status.md)、[../document-model.md](../document-model.md) |
| [2026-11-LR13-chat-width-truth.md](2026-11-archive-batch4.tar.gz) | 聊天列宽单一来源：删 `*chat-column-width*` 全局副本，frame 槽是唯一真相 | 完成（2026-11-30；全仓无全局名、`BUILD-OK`） | [../architecture.md](../architecture.md) |
| [2026-11-LR14-relayout-entry.md](2026-11-archive-batch4.tar.gz) | 可见性切换的单一重排入口 `relayout-frame`（sync → layout → place → 可选刷新） | 完成（2026-11-30；内部三套实现未合并，边界见归档文） | [../architecture.md](../architecture.md) |
| [2026-11-LR15-lisp-indent.md](2026-11-archive-batch4.tar.gz) | lisp-mode 第一片缩进：括号栈 + 字符串/注释状态，`DEF*` 身体 +2 | 完成（2026-11-30；REPL 缩进 2/0；未接 TAB/RET） | [../mode-system.md](../mode-system.md) |
| [2026-11-LR16-relayout-call-sites.md](2026-11-archive-batch4.tar.gz) | 其余重排调用点收进 `relayout-frame`：`resize-chat-column`、`dired-info-relayout` | 完成（2026-11-30；`windows-events` 保留便宜 resize 路径） | [../architecture.md](../architecture.md) |
| [2026-11-LR17-indent-command.md](2026-11-archive-batch4.tar.gz) | lisp-mode 缩进的 M-x 入口：`lisp-indent-line` 接 `MODE-INDENT-LINE` | 完成（2026-11-30；`fboundp`/`user-command-p` 为 T；TAB 未接） | [../mode-system.md](../mode-system.md) |
| [2026-11-LR18-frame-layout-model.md](2026-11-archive-batch4.tar.gz) | frame-layout 模型合并宽度权威：`compute-frame-layout` 只算一次，sync/place 消费 | 完成（2026-11-30；四种状态 model 与 direct 一致；真实窗口像素未验收） | [../architecture.md](../architecture.md) |
| [2026-11-BF1-code-audit-fixes.md](2026-11-archive-batch4.tar.gz) | 代码审计四个复现 bug：`MODE-INDENT-LINE` stale TEXT、块注释/字符字面量括号、空块路径、`document-swap-node` 行索引 | 完成（2026-11-30；document 28/28；三条低风险项记录未修） | [../status.md](../status.md)、[../document-model.md](../document-model.md) |
| [2026-11-CR1-caret-repaint-followup.md](2026-11-archive-batch5.tar.gz) | 光标/选区重画后续维修：回归探针、layout 路径索引、选区 y 带剪枝、整块刷新分解、拖选差量；CR1.1/1.6 接受现状 | 完成（2026-11-30；方向键 2–8ms、公式 2–6ms、拖选 3–12ms；两项转 RD1） | [2026-11-RD1-rendering-repaint.md](2026-11-archive-batch5.tar.gz)、[../status.md](../status.md) |
| [2026-11-RD1-rendering-repaint.md](2026-11-archive-batch5.tar.gz) | 渲染/重画：刷新请求合并、retained scene 唯一绘制、expose/滚动/公式键入回归 | 完成（2026-11-30；整帧 p95 12ms、公式键入 p95 14ms；旧 record 路径已删） | [../status.md](../status.md) |
| [2026-11-GF1-math-glyph-fallback.md](2026-11-archive-batch4.tar.gz) | 数学字形回退：`\uparrow`/`\downarrow` 不再按槽位号画成 `#`；缺字画盒并只 warn 一次 | 完成（2026-11-30；`check-math-glyph-fallback` 43/43，手动审计） | [../status.md](../status.md)、[../../../eikonal.math/README.md](../../../eikonal.math/README.md) |

## 2026-12 任务

> 9 份都在 [2026-12-archive-batch.tar.gz](2026-12-archive-batch.tar.gz) 内；
> 下表链接指向该包。

| 文档 | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-PJ1-project-index.md](2026-12-archive-batch.tar.gz) | `eikonal.project`：ASDF 图 + 文件头/包/顶层定义 join 成按需查询面；反向依赖、check、快照、平台/harness/人用入口 | 完成（2026-12-01；`make test` 377 + 28/197、`make project-test` 83/83、`make smoke` 5/5；快照 96,511B；热查询 p95 ≤1ms；`project-check` 0 未声明 import） | [../help-system.md §11](../help-system.md)、[../systems.md](../systems.md)、[../status.md](../status.md)、[../../CHANGELOG.md](../../CHANGELOG.md) |
| [2026-12-AT1-array-and-table.md](2026-12-archive-batch.tar.gz) | 数学阵列格式（`array*` / `layout-grid` / `:cell-style` / 列跨度）+ 文档表格 `:aligns` 单真源与 `tabular` 导出 | 完成（2026-12-01；eikonal.math 42 个检查文件全 PASS + typesetting 668/668；核心 380/0；markdown 5 文件、eikonal.eikon book 67/67；AT1.6 拆独立窗口） | [../../../eikonal.math/README.md](../../../eikonal.math/README.md)、[../status.md](../status.md)、[../../CHANGELOG.md](../../CHANGELOG.md) |
| [2026-12-AS1-agent-session.md](2026-12-archive-batch.tar.gz) | 镜像内 agent 的 eval session（package/history/transcript/reset，按对话 `chat:<id>` 隔离）+ `lisp-session`/`lisp-transcript`/`lisp-session-reset` 工具 + `M-x lisp-transcript` 只读 buffer | 完成（2026-12-01；探针 16/16、`make test` 380/0 + 28/197、`make smoke` 5/5、`EIKONAL_RUN=0 ./run.sh` BUILD-OK；工具数 34/49） | [../chat.md](../chat.md)、[../status.md](../status.md)、[dev/probes/check-agent-session.lisp](../../dev/probes/check-agent-session.lisp)、[../../CHANGELOG.md](../../CHANGELOG.md) |
| [2026-12-SF1-source-forms.md](2026-12-archive-batch.tar.gz) | 源码顶层 form 的 source index；agent 工具 `lisp-source-outline` / `lisp-source-form` / `lisp-source-replace-form`（revision CAS、dry-run、一个事务一个 undo 组） | 完成（2026-12-01；探针 25/25、`make test` 380/0、`make smoke` 5/5；动作空间 36/52） | [../chat.md](../chat.md)、[../status.md](../status.md)、[../../dev/probes/check-source-forms.lisp](../../dev/probes/check-source-forms.lisp) |
| [2026-12-SP1-session-persistence.md](2026-12-archive-batch.tar.gz) | agent eval session 的 package/transcript 持久化（0600 快照、懒读回、坏文件 `.corrupt`）+ `lisp-session-replay` 显式重放 | 完成（2026-12-01；跨进程探针 3+14、`make test` 380/0、`make smoke` 5/5；动作空间 36/53） | [../chat.md](../chat.md)、[../status.md](../status.md)、[../../dev/probes/check-session-persist.lisp](../../dev/probes/check-session-persist.lisp) |
| [2026-12-IM2-image-repro.md](2026-12-archive-batch.tar.gz) | image 代数/有界装载历史、`lisp-checkpoint` 重建配方、child `:replay-session` | 完成（2026-12-01；探针 15/15、`make test` 380/0、`make smoke` 5/5；动作空间 37/54） | [../chat.md](../chat.md)、[../status.md](../status.md)、[../../dev/probes/check-image-repro.lisp](../../dev/probes/check-image-repro.lisp) |
| [2026-12-AE1-agent-evaluation.md](2026-12-archive-batch.tar.gz) | tool-level agent 评测 suite（query/edit/recovery/session/image；`make agent-eval`，不进 `make test`） | 完成 tool-level（2026-12-01；21/21，35 calls，约 10.3s；model-level 未做，明确跳过） | [../../dev/agent-eval/README.md](../../dev/agent-eval/README.md)、[../status.md](../status.md) |
| [2026-12-MG1-image-merge.md](2026-12-archive-batch.tar.gz) | `eikonal.image` 并入 `eikonal.eikon`：源码进 `image/`、清单/运行时登记合并、包索引七→六 | 完成（2026-12-03；核心 `make test` 380/0、`make smoke` 5/5；eikon 10 个脚本绿，含新增 package 11/0；`check-eikon-include` 与缺 opticl 的图片断言为已知环境红；pdf provider 8/0、markdown 61/0） | [../package-index.md](../package-index.md)、[../image.md](../image.md)、[../../../eikonal.eikon/image/README.md](../../../eikonal.eikon/image/README.md)、[../../CHANGELOG.md](../../CHANGELOG.md) |

## 2026-12-04 收口批次（B/C/E/F/G/H/I）

> 7 份任务文件与 B5 supervisor 审计在
> [2026-12-archive-batch2.tar.gz](2026-12-archive-batch2.tar.gz) 内；
> E4 系统合并审计与 H2–H4 决策记录在
> [2026-12-archive-decisions.tar.gz](2026-12-archive-decisions.tar.gz) 内。

| 文档 | 当时是什么 | 归档原因 | 现行替代 |
| :--- | :--- | :--- | :--- |
| [2026-12-B-runtime-control.md](2026-12-archive-batch2.tar.gz) | B 运行时安全与控制（B1–B10）：取消/超时、审批、sandbox、checkpoint、supervisor | B1–B10 全部完成；B6 的并发/diff 边界与 B7 权限分权已在 results 记清 | [../no-gates.md](../no-gates.md)、[../permissions.md](../permissions.md)、[../status.md](../status.md) |
| [2026-12-C-harness-consolidation.md](2026-12-archive-batch2.tar.gz) | C harness 收口（C1–C7）：wire 边界决定、取消协议、条件文化、service mixin、系统合并、文档对齐 | C1–C7 全部收口；C1/C5 为决策收口，不是对象化/合并完成 | [../../../eikonal.harness/docs/native-architecture.md](../../../eikonal.harness/docs/native-architecture.md)、[../roadmap.md](../roadmap.md) |
| [2026-12-E-api-version-systems.md](2026-12-archive-batch2.tar.gz) | E API/版本/系统/包边界（E1–E7）；E4 系统合并审计依据 | E1–E7 完成；E4 决定不做 34→~12 整体合并 | [../api-stability.md](../api-stability.md)、[../package-index.md](../package-index.md)、[../systems.md](../systems.md) |
| [2026-12-F-build-repro-deploy.md](2026-12-archive-batch2.tar.gz) | F 构建/复现/部署（F1–F7）：冷启动、soak、core、runbook 与恢复演练 | F1–F7 完成；启动/内存/恢复有可复跑数字 | [../runbook.md](../runbook.md)、[../restore-drill.md](../restore-drill.md)、[../clim-fork.md](../clim-fork.md) |
| [2026-12-G-validation-docs.md](2026-12-archive-batch2.tar.gz) | G 验证方式与文档（G1–G8）：两套哲学、门禁退役、红队与文档索引 | G1–G8 完成；no-gates 成为验证口径 | [../no-gates.md](../no-gates.md)、[../debugging.md](../debugging.md)、[../README.md](../README.md) |
| [2026-12-H-scope-product.md](2026-12-archive-batch2.tar.gz) | H 范围与产品决策（H1–H6）：1.0 口径、harness 形态、安全模型、runbook、唯一验收场景 | H1–H6 全部落地；H2–H4 由作者拍板 | [../roadmap.md](../roadmap.md)、[../permissions.md](../permissions.md)、[../runbook.md](../runbook.md) |
| [2026-12-I-dedup-single-source.md](2026-12-archive-batch2.tar.gz) | I 去重与单一事实源（I1–I12）：同名工具/文档/构建入口收口 | I1–I12 完成 | [../architecture.md](../architecture.md)、[../package-index.md](../package-index.md) |
| [2026-12-B5-supervisor-audit.md](2026-12-archive-batch2.tar.gz) | B5 审计：回合/进程执行体的登记、停法、restart 与演练；决策不 force-kill turn | B5 完成；审计底稿，现行行为以代码与 status 为准 | [../status.md](../status.md)、[../permissions.md](../permissions.md) |
| [2026-12-E4-system-merge-audit.md](2026-12-archive-decisions.tar.gz) | E4 决策记录：48 系统/editor 10 桶的事实，为什么 1.0 不做 34→~12 整体合并 | 决定已计入 E 线；打包保留，避免以后重复论证 | [../systems.md](../systems.md)、[../roadmap.md](../roadmap.md) |
| [2026-12-H2-H4-decisions-needed.md](2026-12-archive-decisions.tar.gz) | H2–H4 决策 brief 与作者勾选：1.0 范围、harness 形态、安全模型 | 已决定；打包保留选项与理由供回溯 | [../permissions.md](../permissions.md)、[../runbook.md](../runbook.md)、[../roadmap.md](../roadmap.md) |

**2026-12-09 EX5**：旧同级 `eikonal.export` checkout 已归档为
`.archive/eikonal.export-2026-12-09`（tag `archive-before-ex5`，bundle
`.archive/eikonal.export-before-ex5.bundle`）；现行替代是 core 的 `code/export/`，
四个系统名不变。详见 [batch5](2026-12-archive-batch5.tar.gz) 包内
`2026-12-EX5-export-into-core.md`。

## 使用约定

- 不要在归档文档里改内容；要修正事实，请改当前文档，并在提交信息里说明。
- 需要引用 tarball 里的结论时，先解包（文档名与归档时一致）；本页链接指向对应 `.tar.gz`。
  本目录保留的 `.md` 直接可读。
- 新归档文件名加 `YYYY-MM-` 前缀，并在上表补一行；较大的批次追加到 tarball，
  本页只保留索引与文件名。代码审查报告也一样：打包进 `2026-11-archive-reviews.tar.gz`
  这类批次包，不留在工作区根目录。
