# 工作台路线（原平台路线）

> 状态：reframed；最后核对：2026-11-21（文档对齐；`run.sh` 默认 `runtime-dev` 口径；定位与阶段判据不变）。[architecture.md §1.0](architecture.md) 已把定位
> 改为「个人工作室，不是平台」；本文不再是对外平台计划。P3 的第三方生态 / API 冻结
> 取消，P0/P1/P2/P4 只作为个人工作台的功能排序与判据参考。能力事实仍以
> [status.md](status.md) 为准。
> 2026-10-30 新建；2026-10-31 更新 §4；2026-11-04 更新 P2 判据注记、
> P3/P4、§1/§2 现状核对与 §3 末的 Q1 横切线；2026-11-05 补 UD1 横切线；
> 2026-11-06 UD1 收口、§1/§2 现状对齐；同日 P2 判据换口径（EV1 §1.8）并加 §3.0
> 判据写法；2026-11-07 对齐 Cut 1d/Cut 2 的完成状态（status.md 为准）。
> 上位目标：[architecture.md §1.0](architecture.md)「个人工作室，不是平台」。
> 本文只写**工作台分层、阶段与判据**；能力事实见 [status.md](status.md)，编辑面骨架见
> [roadmap.md](roadmap.md)，0.2.0 计划已归档（
> [archive 压缩包](archive/2026-11-archive-docs.tar.gz)）。
> agent 侧的自省实现规划在 eikonal.harness 仓的 `docs/platform-introspection-plan.md`
> （v3，2026-10-31 按 0.2.0 代码复核；逐仓库事实见同目录 `reference-code-notes.md`）。
> 2026-10-31：0.2.0 已发布，P0/P1 从「并行窗口」转入执行；E1c（产物观察）
> 已按运行时收益提为正式工作包。

## 0. 一句话

**工作台 = 命令 + 文档 + 自省 + 包；编辑是第一个应用，agent 是第一个非人类用户。**

判断一个能力是不是「工作台能力」，仍用总纲的三条：它是命令而不是旁路；同一命令可被
键盘、脚本、agent 调用；工作台能 describe/apropos/xref 它。

## 1. 分层

```text
L3 扩展     包 API · 发布 · 文档 · 索引（个人）
L2 应用     编辑面(typeset) · 聊天 · dired · eikon · image · link · formula
L1 工作台服务 帮助/自省 · 会话 · 包运行时 · 主题 · 键位
L0 内核     document · mode · command · transaction/undo · surface
```

| 层 | 已有 | 缺口 |
| :--- | :--- | :--- |
| L0 内核 | document 节点/事务、mode、command 可见性、typeset surface | 严格乱序 undo（K3）；UD1 已收口（块/路径，2026-11-05）；G6 起 `.md` 为 source/document 双模式 |
| L1 服务 | `C-h` 全套、`help-data`、每目录/文件会话、包运行时、主题、38 个 agent 工具（写闸代码默认关、run.sh 默认开） | 无（0.3.1 已收口）；写面默认关与 eval 审批见 P2 |
| L2 应用 | typeset、chat surface、dired、eikon、image、link、formula | 0.2.0 已收口；剩余见 [status.md](status.md) §3 |
| L3 扩展 | 清单/版本/依赖/安装、API version、九包；xref 定义/引用跳转（M-. / M-?，含 11 个 checkout） | LSP、完整 Info；个人包文档与索引；不做第三方生态 / API 冻结 |

## 2. 现状：工作台的地基已经有一半

- **命令层**：`DEFINE-USER-COMMAND` / `DEFINE-INTERNAL-COMMAND` 的可见性已迁移完成，
  M-x 与帮助只列用户命令（见 [command-layer.md](command-layer.md)）。
- **人类侧自省**：`C-h` 一族已经等价于 Emacs 的 `describe-function` / `describe-variable` /
  `describe-symbol` / `where-is` / `apropos-command` / `describe-mode`（见
  [help-system.md](help-system.md)）。0.3.1 已把数据层抽成 `help-data`，agent 工具与
  help 渲染同源；剩余缺口见 [status.md](status.md) §3。
- **agent 侧已有 38 个工具**（2026-11-20，四档见 status.md §0.1）：最初的
  `editor-buffers` / `editor-read` / `editor-edit`（原 `editor-write`）仍在；查询、命令调用、undo/redo、
  产物观察（`editor-page`）与只读运行时工具都已接入；写闸代码默认关，run.sh 自
  2026-11-21 起默认开（自开发回路）。命令、选区、模式、
  document 结构查询与 `C-h` 已同源；剩余缺口见 [status.md](status.md) §3。
- **会话**：每个目录/文件对象挂一条 AI 会话，聊天是语言中立的后端协议，harness 是
  可选同进程后端。
- **文档**：document 是 Lisp 对象图，自省可以覆盖「文档结构」而不只是代码。
  内容模型已统一（UD1，2026-11-05；G6 起 `.md` 为 source/document 双模式）：
  `.md` 树文档 + canonical 写回、聊天 block 节点、
  块/单元格按路径寻址；里程碑见 [roadmap.md §3.0](roadmap.md)，
  交付见 [UD1](archive/2026-11-UD1-unified-document.md) §10。

所以工作台化不是从零建，而是**把已有的 UI 侧与 agent 侧能力并进同一套服务、命令化、权限化**。

## 3. 阶段

### 3.0 判据怎么写（2026-11-06）

阶段判据是**可证伪的约定**，不是愿望。每条判据落笔时要有四件事，缺一不算写清：

1. **可测定义**：指标、样本、比较窗口；不用「更好」「更顺」这类词。
2. **预登记的证伪后备**：指标被证明不可达或没有区分度时换成什么、什么时候由谁决定。
   没有后备的判据会把阶段永久钉在「进行中」——P2 就是这样被钉了一个月。
3. **失败即记录**：达不到就写进 [status.md](status.md) §4 与本文，不静默延期。
4. **优先非通过率指标**：能用回合数、墙钟、错误率、人工干预次数说清的，不用 pass@1。

P2 是第一条按这个格式重写的判据（见下）。P0/P1 已完成，不回填；P3/P4 下次改动时补齐。

### P0 命令层收口（与 0.2.0 并行）

> 状态：**完成（0.3.1，2026-11-03）**。

- 目标：每个工作台能力先有命令，再有工具；命令有足够元数据被 describe。
- 事项：
  - 命令元数据补 `:safety`（read / write / destructive）、`:undo-group`、`:approval`
    （:never / :ask）与 `:agent-callable`；**安全级只决定暴露上限，不等于审批**，
    两者分开记（三个机制的划分见 harness 仓 `docs/platform-introspection-plan.md` §3.1）。
  - `call-command` 的公共入口：与 M-x 走同一条调用路径——\`(execute-frame-command frame
    (cons command args))`，参数按 `climi::*command-parser-table*` 的 `required-args`
    校验、缺省取命令自己的 `:default`；undo 组、命令历史、钩子因此照旧生效。
  - `describe-command` / `list-commands` 的数据字段固定下来（名字、签名、键位、安全级、
    来源包、可否 agent 调用）。
- 判据：`list-commands` 能覆盖所有用户命令；审计证明 M-x 与 `call-command` 进入**同一个
  函数**（不是行为相似）；help 审计全绿；M-x 无 `com-` 泄漏（已达成）。
- 不做：不重写命令系统，不把内部命令塞进 M-x；首版只开放一份显式白名单（约 20 条），
  会读迷你缓冲的交互命令标记为不可 agent 调用。

### P1 自省服务化（与 0.2.0 并行）

> 状态：**完成（0.3.1，2026-11-03）**。

- 目标：help 的**数据层**与**渲染层**分开，agent 与 UI 共用同一份数据。
- 事项：
  - **不开新系统**（`eikonal.editor` → `editor.base`、`api` → `editor`，插在中间会成环）：
    在 `eikonal.editor` 内先抽 `help-data.lisp`（纯函数、返回 plist），再加 `platform.lisp`
    做组合，`eikonal.api` 升一版导出（0.2.0 时 v9，目标 v10）。
  - 把 describe/where-is/apropos/mode 的解析搬进 `help-data`，`help-render-topic` 改为消费
    同一份数据；键位查询复用 `command-key-sequences`，不另算一套。
  - agent 侧补 `editor-commands` / `editor-command` / `editor-where-is` /
    `editor-mode(s)` / `editor-selection` / `editor-node-at-point` / `editor-document`；
    buffers 与读写已有工具，经现有的 `editor-bridge` 暴露（聊天层不直接依赖 editor）。
  - **点查询优先**：按运行时收益，先做 selection / node-at-point / mode / dirty，
    `editor-document` 默认只给摘要，整棵树必须显式要求——整树与运行时定义自省对论文、
    跑数据这两个场景是负收益（论证见 harness 仓 `docs/platform-introspection-plan.md` §3.4）。
  - **产物观察（E1c）**：`editor-page`（PDF/页面渲染成图片结果）与 `editor-build`
    （构建命令 + 首条错误定位）。0.2.0 的 typeset/PDF 已让它可做，对论文是运行时
    收益最高的一项；排在点查询之后。
  - 宿主 image 的运行时只读（定义/类/方法/宏展开/系统）也落在同一模块：
    同进程直接调 `sb-introspect`/MOP，非 SBCL 时整族不注册——**不需要**跨进程 provider。
    但按运行时收益，它只在「代码/数据跑在同一个 image」时为正；论文与外部脚本场景
    用不上，排在点查询与产物观察之后。
- 判据：help 改走服务后 `make audit` 全绿（项数按届时实际值；0.2.0 时 78）；
  **同源审计**：对固定 30 个主题，
  agent 工具返回的字段与 help 渲染所用字段逐项相等；schema 只在实际启用的模式里增长。
- 不做：不在这一阶段引入 eval；只读；不做 xref/Info/LSP。

### P2 agent 接入（0.2.0 之后）

> 状态：**进行中**；动作空间四档与 `editor-edit` 已落地。判据于 2026-11-06 换口径
> （见下），基线已于 2026-11-26 用本地会话实测（方法见 §P2 末）。

- 顺序修正为：命令调用（`call-command` + undo）→ 宿主 image 只读运行时 → 受限写
  （compile 白名单、eval 双闸）。
- 先做命令再做大运行时：命令那条路复用 M-x 的 `(cons command args)`，自动拿到 undo 组；
  运行时写要面对「image 中毒」，必须后置。
- **目标 image（连到用户项目自己的进程）不在本版**：它要跨进程线格式、连接生命周期、
  崩溃/挂死处理，attached 还无法强杀；等宿主这条被评测证明有用、且有真实需求再另立提案。
- 边界修正：**进程隔离不是安全边界**。宿主 image 就是用户自己的 image，真正约束 agent 的是
  动作空间、审批、undo 与文件围栏；eval 的 deadline 是协作式的，不是硬超时。
- 判据（2026-11-06 换口径，依据 [EV1](archive/2026-11-archive-batch2.tar.gz) §1.8）：
  **不用 pass@1**。Tier B 已饱和（core 45/45、hard 36/36），降为回归套件；改用四个
  非通过率指标，基线取 2026-11-06 的 HEAD 实录，比较窗口为一个版本：
  - 回合数：同一任务的中位回合数；
  - 墙钟：从提问到可用的中位秒数；
  - 工具错误率：`:failed` 结果占工具调用的比例；
  - 人工干预次数：一次任务里人工接管或纠正的次数。
  四项中至少两项改善、且没有一项回退超过 10%，才算达成。
- **基线（2026-11-26，首次可复算）**：`dev/tools/agent-baseline.lisp` 扫描
  `~/.eikonal.d/chats/` 的版本 2 会话，把每条 user 消息当一个任务：
  **3 个会话 / 70 个任务**；中位回合数 **29**、中位墙钟 **174 s**、工具错误率
  **1.57%**（44 / 2797）、人工干预 **10 / 70**（前一个任务没有正式回答就又
  收到 user 消息）。样本是 2026-11-25 的本地开发会话；完整方法与限制见
  [history/2026-11-agent-baseline.md](history/2026-11-agent-baseline.md)。
  一个版本后用同一脚本复测，比较窗口按上面的四项判据。
- 证伪后备（预登记）：一个版本后四项仍无区分度，判据改为「真实使用时长」（作者按
  自己的工作流使用 agent 的小时数/周）；若连这项也不动，P2 降级为「能力已落地」，
  不再作为阻塞阶段。这个决定由作者在版本回顾时做，不留给窗口自判。
- 注入测试（恶意 form、死循环、巨输出、破坏性命令）全部被拦或受限；任何一次
  `eval` 事故都能靠重启恢复。
- 细节见 harness 仓 `docs/platform-introspection-plan.md`（v2）；本文只定边界。
- **动作空间四档已实现**（AM1，2026-11-02）：`EIKONAL_CHAT_MODE` 选档（代码默认
  `:editor-act`；`run.sh` 2026-11-21 起默认 `:runtime-dev`），按 agent 作用域 deny 裁剪；结果与遗留见 harness 仓
  [`action-space-modes-plan.md`](../../eikonal.harness/docs/action-space-modes-plan.md) §10。
- **直接改文档已有原语**（ED1，2026-11-02）：`editor-edit` 按 document 位置 + revision
  校验 + 目标缓冲区事务；见 [ED1（归档包）](archive/2026-11-archive-docs.tar.gz)。

### P3 扩展与 API（对外目标已取消）

> 状态：**已取消对外目标（2026-11-07）**；xref 保留为个人导航能力，LSP / 完整 Info
> 按需做，不再以「第三方只读文档写包」为判据。

- xref：定义跳转 **M-.** 与引用跳转 **M-?** 都已可用（复用
  `HELP-SYMBOL-SOURCE-INFO` / `HELP-OPEN-SOURCE`；引用扫已加载系统 + 11 个同级
  checkout——九个包 + `eikonal.clim` + `eikonal.harness`，`check-xref` 钉住行号、
  引用与回跳栈）。LSP 级索引未做。
- LSP、完整 Info（A2 最小阅读器已落地）；`eikonal.api` 只做共享面记录，不再冻结对外版本；
  包作者文档与索引按个人需要做。
- 判据：作者按 `extending.md` 能给自己写一个包；不要求第三方只读文档完成。

### P4 人机结对自修改（原「自举」）

- **当前定位**：agent 改工作树，门禁是提交前判据，**验收靠人试用真实窗口**；人不看
  diff、也不逐轮 review（2026-11-06 起）。agent 门禁绿后直接提交，接受与否由人用
  窗口判定；不接受就继续改或 `git revert`。
- **工具形态**：原来的 `dev/self-dev` 循环（一进程一回合 + 门禁 + 失败回滚）已于
  2026-11-04 删除——作者实际按「改完重启」走，不维护常驻循环与旁路状态。
- **运行时装载**：defun 级改动走「外部进程 cold build → 装进宿主 → 回归」
  （`check-self-hosting`）；结构/类改动一律「重启 + 新进程」。
- **提交纪律**：提交信息写复核证据（跑了哪些 scope、数字、已知红）；改门禁
  （`dev/audits`、`dev/check-all.sh`）的提交与功能改动分开。这两条代替原来的
  「人审 diff」——回滚的成本低于等待的成本。
- **以后（核心稳定后）才考虑受限自治**：只对包、主题、文档、测试、示例等叶子模块做
  无人值守候选；核心模块（`code/document`、`code/base`、`code/gui`、CLIM/SDL2、
  harness）要求门禁全绿、能启动、失败能一键回滚。
- **当前判据**：门禁覆盖受影响模块、窗口能起、失败能回滚；不把 pass@1 当当前判据；
  原来的 `dev/eval/self-edit` 已删除，需要时再按真实 bug 重建。
- **明确不做**：完全自举；为过门禁改判据（`dev/audits` / `Makefile` /
  `dev/check-all.sh` 的改动必须单独提交并写明理由）。

### 横切：工程健康度（Q1，不新增阶段）

> 状态：**工作项完成（2026-11-05）**，只剩「效果判据」要等两个版本回看；细节见
> [Q1](archive/2026-11-Q1-engineering-health.md)。

P0–P4 是能力阶段；Q1 是横切线，只补「门禁能不能证伪、项目能不能续上」，不改工作台
分层。它与各阶段的关系：

- **P4** 的「门禁覆盖受影响模块」以门禁能红为前提；Q1-A（变异自检、属性测试、fuzz）
  是这条判据的地基。
- **P3 已取消**；Q1-B 的冷启动脚本与卡点记录只作个人包演练（B7 测「新 agent 按文档
  写最小包」），不再作为对外生态判据。
- **L0**：[roadmap.md](roadmap.md) 不变量 3 的已知例外由 Q1-C2 收口。
- **P2**：评测饱和归 [EV1](archive/2026-11-archive-batch2.tar.gz)；Q1-A5 的真实会话回放可作为
  EV1「真实失败案例」的素材来源，不在 Q1 内建评测任务。

Q1 不排在 P2/P3 之前，也不阻塞它们；按窗口穿插，判据见
[Q1](archive/2026-11-Q1-engineering-health.md)。改门禁
（`dev/audits`、`dev/check-all.sh`）的提交必须与功能改动分开，并在提交信息里写明
改了什么、为什么——P4 的「不为过门禁改判据」约束不因自动化放宽。

### 横切：统一 document 模型（UD1，不新增阶段）

> 状态：**completed（2026-11-05）**；交付与数字见
> [UD1](archive/2026-11-UD1-unified-document.md) §10。

L0 的内容模型已收口：`.md` / `.eikon` 同一棵 document 树、块是一等节点、位置是路径、
Markdown 树文档 codec（G6 起 canonical 写回）。`document-position` 的路径化（Stage 1）与 `.md` 树文档
（Stage 2–4）都已落地；收口期间的窗口约束（不要和 WB1 的 Stage 2 同窗口改位置代码）
已随 [WB1](archive/2026-11-archive-batch2.tar.gz) 完成而失效。

### 横切：再奠基（跨仓，不新增阶段）

> 状态：current（2026-11-07：Cut 0–4、3b/3c 与 P0/P1/P2 已收口；Cut 5 指标全绿）。见 [refoundation-roadmap.md](archive/2026-11-archive-batch2.tar.gz)。

eikonal 的三条语义主干（内容 / 控制 / 验证）与 harness 的 Lisp 化放在同一条时间轴上：
Cut 0–5 定义 eikonal 的切断与删除，harness 的四个 `plist → 对象` 切换与四桶分类定义
移植代码的去向，两者在 capability / outcome 词汇上对齐。本文不改 P0–P4；Cut 1 的
1a/1b/1c 已由 UD1 完成（2026-11-05），1d（line view 只读）已于 2026-11-06 W2 完成，Cut 2 已收口；Cut 3 的 3a/3b/3c 与 Cut 4 已于 2026-11-07 全部落地（分组 runner、
生成式 API、事件日志投影）；Cut 5 的指标在 2026-11-07 全绿（eikonal 当时 `--full` 127/127；
当前数字以 [status.md](status.md) §1 与本地 full 报告为准），发布待定。

## 4. 与 0.2.0 的关系

**0.2.0 已发布（2026-10-31）**：T8、K1、图片/排版/运行时收口都已完成。当时 P0/P1 作为
并行窗口并入 0.2.0 计划的 M3/M4，冲突时发布优先；计划原文见
[archive 压缩包](archive/2026-11-archive-docs.tar.gz)。工作台路线是
**排序视角**，不是新一轮大迁移。

## 5. 度量

- 命令覆盖率：`list-commands` 里带完整元数据的比例。
- 自省复用：help 与 agent 工具共用同一数据源的比例（目标：100%）。
- agent 效果：任务回合数、墙钟、工具错误率、人工干预次数（以评测集为准；`pass@1`
  已由 §3/P2 取代，不再作为当前判据）。
- 扩展：作者按文档给自己写一个包时，需要额外读的核心源码文件数（目标：0，仅作参考）。

不以功能数量、star 数或审计条数本身作为工作台进度。

## 6. 不做什么

- 不做应用商店 / 网络包索引（第一阶段）。
- 不做包沙箱：包就是用户权限下的 Lisp 代码（与 [architecture.md](architecture.md) §1.2 一致）。
- 不做 MCP server、ACP 或任何外部 agent 接入：agent 是原生居民，工具就是函数调用
  （同上 §1.2）。参考仓库里的 MCP 只借机制，不借协议。
- 不做 image-only agent，不以 eval 替代文件与文档持久化。
- 不为了「平台」这个名义重排发布顺序；不做第三方生态、社区运营与 API 冻结（2026-11-07）。
