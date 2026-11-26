# 工作台路线（原平台路线）

> 状态：**无未完成的阶段（2026-11-26）**：P0/P1 完成，P3 取消对外
> 目标，P4 是现行工作方式而非待办。以下保留分层、判据与止损记录。[architecture.md §1.0](architecture.md) 已把定位
> 改为「个人工作室，不是平台」；本文不再是对外平台计划。P3 的第三方生态 / API 冻结
> 取消，P0/P1/P4 只作为个人工作台的功能排序与判据参考。能力事实仍以
> [status.md](status.md) 为准。
> 2026-11-26：新增横切 BK1（eikon style 分层与书籍规模；窗口判据 P0–P2 完成，
> P3 第一片、P4 完成、P5 部分），见
> [archive/2026-11-BK1-eikon-styles.md](archive/2026-11-BK1-eikon-styles.md)；同日新增横切 EL1
> （`.eikon` 单文件大文档 20MB+，P0–P5 完成；BK1 P6 拆到这里），见
> [archive/2026-11-EL1-eikon-large-files.md](archive/2026-11-EL1-eikon-large-files.md)。
> 2026-10-30 新建；2026-10-31 更新 §4；2026-11-04 更新
> P3/P4、§1/§2 现状核对与 §3 末的 Q1 横切线；2026-11-05 补 UD1 横切线；
> 2026-11-06 UD1 收口、§1/§2 现状对齐；同日加 §3.0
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
| L1 服务 | `C-h` 全套、`help-data`、每目录/文件会话、包运行时、主题、38 个 agent 工具（写闸代码默认关、run.sh 默认开） | 无（0.3.1 已收口） |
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
   没有后备的判据会把阶段永久钉在「进行中」。
3. **失败即记录**：达不到就写进 [status.md](status.md) §4 与本文，不静默延期。
4. **优先非通过率指标**：能用回合数、墙钟、错误率、人工干预次数说清的，不用 pass@1。

P0/P1 已完成，不回填；P3/P4 下次改动时补齐。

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

### P4 人机结对自修改（现行工作方式，不作为待办）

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

Q1 不排在 P3 之前，也不阻塞它；按窗口穿插，判据见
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

### 横切：eikon style 分层与书籍规模（BK1，不新增阶段）

> 状态：**completed（2026-11-26，窗口判据 P0–P2）**；P3 第一片、P4 完成、P5 部分。
> 归档文 [2026-11-BK1-eikon-styles.md](archive/2026-11-BK1-eikon-styles.md)。

L2 的 `.eikon` 从“单页小文档”扩到“书”：机制进格式/文档模型（`:include` 块、生成块、
页头字段、编号原语），形态由 style 解释（`eikonal.eikon.generic` /
`eikonal.eikon.book`，同一 checkout 下的独立系统，不新开顶层包）。四条取舍已定：
层级 = heading level + style 映射；include 仅章级；TOC/标题页只存声明；切 style 只换
解释。P0（尺寸守卫/脏标记/autosave）与 CB1 的页头字段持久化是共用前置；阶段 P0–P5
（P6 已拆到 EL1）、出口判据与文件所有权见任务文件。

### 横切：`.eikon` 单文件大文档（EL1，不新增阶段）

> 状态：**completed（2026-11-26，P0–P5）**；归档文
> [2026-11-EL1-eikon-large-files.md](archive/2026-11-EL1-eikon-large-files.md)。

L2 的 `.eikon` 单文件从“单页小文档”扩到 20MB 级可编辑：断行与造盒分离（行索引 +
惰性盒）、脏块增量重排、流式保存与脏集合 `modified-p`、不摊平整篇的导航/搜索。
P4 的决定是不做懒脊、50MB 正式只读（只读源码分页可读完整文件）。P0–P5 全部收口：
4–24MiB 默认可编辑，20MiB 多段打开 1.9s、滚动 3ms、改一段 36ms；单段 >16MiB 与
>24MiB 只读。Fenwick/纯视口段落排版为非验收优化。数字与出口判据见任务文件。

### 横切：再奠基（跨仓，不新增阶段）

> 状态：current（2026-11-07：Cut 0–4、3b/3c 与 P0/P1 已收口；Cut 5 指标全绿）。见 [refoundation-roadmap.md](archive/2026-11-archive-batch2.tar.gz)。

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
- 扩展：作者按文档给自己写一个包时，需要额外读的核心源码文件数（目标：0，仅作参考）。

不以功能数量、star 数或审计条数本身作为工作台进度。

## 6. 不做什么

- 不做应用商店 / 网络包索引（第一阶段）。
- 不做包沙箱：包就是用户权限下的 Lisp 代码（与 [architecture.md](architecture.md) §1.2 一致）。
- 不做 MCP server、ACP 或任何外部 agent 接入：agent 是原生居民，工具就是函数调用
  （同上 §1.2）。参考仓库里的 MCP 只借机制，不借协议。
- 不做 image-only agent，不以 eval 替代文件与文档持久化。
- 不为了「平台」这个名义重排发布顺序；不做第三方生态、社区运营与 API 冻结（2026-11-07）。
