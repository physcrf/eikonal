# 工程健康度路线（Q2）

> 状态：current；2026-11-10 建立。
> Q1（[2026-11-Q1-engineering-health.md](archive/2026-11-Q1-engineering-health.md)）在
> 2026-11-05 收口：变异 30/30、`--full` 全绿、恢复演练与容器脚本落地。Q2 接的是
> Q1 没覆盖的那一半：**验证本身可不可信、失败可不可见、面积能不能减**。
>
> 本文只写**要做什么、判据、顺序**；能力事实归 [status.md](status.md)，编辑面骨架归
> [roadmap.md](roadmap.md)。数字是建立时（2026-11-10）的实测，权威值以脚本输出为准。

## 0. 一句话

Q1 把「有没有验证」补上了；Q2 补「验证是不是唯一评审、失败会不会被重跑吃掉、代码面积
会不会只增不减」——**先减面积，再谈新能力**。

## 1. 原则

1. **每条有判据。** 判据是脚本、数字或一份可核对的记录，不是「感觉更稳」。
2. **删除优先。** 能删的测试、导出、探针、死路径先删；删不掉的写清保留理由。
3. **门禁是唯一评审，所以门禁要有见证人。** 本机今天的绿不算数；要有定时运行与
   历史报告，失败要能定位到审计名与日志。
4. **一次只开一条承重线。** Q2-A 清完之前不开 Q2-C；Q2-B 内部按 B1→B4 顺序做，
   不同时铺开。

## 2. 排序

| 序 | 项 | 规模 | 判据 |
| --- | --- | --- | --- |
| A1 | APNG 审计收口 | 1 小时 | 归档/门禁/删除三选一，两处文档不再互相矛盾 |
| A2 | 缓存键分类（revision vs epoch） | 半天 | 每个 `document-revision` 使用点有类别；事务内重画有检查 |
| A3 | `probe-render.lisp` 清理 | 半小时 | `dev/tools/*.lisp` 全部可 load，或从 README 移除 |
| A4 | `with-document-edit` 单次求值 | 半小时 | 宏展开只出现一次 document 形式；有副作用形式的检查 |
| B1 | `ignore-errors` 棘轮 | 1–2 天 | 脚本进 `make check`，allowlist 只减不增 |
| B2 | 秒级测试子集 | 2–3 天 | `make test-fast` < 5s，覆盖 document/typesetting 纯层 |
| B3 | flaky 审计隔离 | 1 天 | 连续 10 次 `--full --jobs 4` 零重跑，或 quarantine 有记录 |
| B4 | nightly 门禁 | 半天 | 连续 7 天有 `gate-report`，失败能定位 |
| C1 | `eikonal.api` 收缩 | 2–3 天 | 导出 ≤ 200，manifest/边界审计仍绿 |
| C2 | 长行性能用例 | 半天 | 1MB 单行有上限数字，超限红 |
| C3 | 第二双眼睛（不变量审查） | 持续 | 承重提交附「不变量 + 验证」段；抽查 10 次有记录 |
| C4 | 删除决定记录 | 持续 | 每个删测试/功能的提交写明归档位置或理由 |

Q3 的候选（编辑面，Genera 线）在 §6，不混进这张表。

## 3. Q2-A 正确性与回归（先做）

### A1 APNG 审计收口

`98d60f68` 删除了 `check-image-animation-render` / `check-image-animation-surface`，
理由是「不在门禁」；但 [Q1-B6 盘点](archive/2026-11-Q1-B6-inventory.md) 当时的结论是
「保留，并接入 `--full` 或在 README 标注手工跑」，因为删掉会永久丢掉 APNG 播放的
像素级断言。两处记录现在互相矛盾。

- **动作**：从 `98d60f68^` 取回两个脚本，各跑一次；绿就把至少 render 那条接进
  `--full`（不开窗，成本低），或把两条都补进 `documentation/history/2026-11-eval.tar.gz`；
  红就把失败原因写进归档再删。
- **判据**：`dev/audits/README.md`、Q1-B6 盘点、实际文件三者一致；`--full` 的审计
  计数与 `check-doc-facts` 对齐。

### A2 缓存键分类：revision 还是 edit-epoch

`1731600e` 修了输入框「事务内重画用旧版面」：`document-revision` 只在事务提交时前进，
而输入框在命令体里就 redisplay；现在 layout 缓存并进 `document-edit-epoch`。同类使用点
还有 `document-window` 的 tick、`gui-frame` 的 buffer 信息、`autosave` 的跳过判断。

- **动作**：`grep -rn 'document-revision' code` 逐个归类：
  **画图/派生视图** → `document-edit-epoch`；**CAS/一致性检查/落盘** → 保持 revision
  （提交后才算数）。不要无差别替换。
- **判据**：每个使用点在文档或注释里有类别；新增一条检查覆盖 `document-window` 的
  「事务内 tick 重画」；`check-layout-authority` 仍绿。

### A3 `probe-render.lisp` 清理

它引用的 `line-cache-view` / `make-eikonal.clim.view` / `update-view-from-analyzer`
都已删除，文件现在**读不进去**；`dev/README.md` 只标了「已失效」。

- **动作**：按 surface 重写，或删除（git 历史保留）。
- **判据**：`dev/tools/` 下每个 `.lisp` 都能 `sbcl --load` 通过；不能的从 README 移除。

### A4 `with-document-edit` 单次求值

宏展开把 `document` 形式求值两次；当前调用点都传变量，属 latent。

- **动作**：用 `once-only` / gensym 包一次；加一条用 `(progn (incf n) doc)` 形式的检查。
- **判据**：展开里只出现一次；审计检查通过。

## 4. Q2-B 工程健康（本月）

### B1 `ignore-errors` 棘轮

`code/` 现有 655 处（2026-11-10）。大多数在重绘/可选功能边界，可以理解；但在一个把
「工作台认识自己」当目标的项目里，吞掉的错误正是最该报告的。

- **动作**：照 `check-file-size.py` 做 `tools/check-error-swallowing.py`：先只统计、
  生成 per-file allowlist，之后只减不增；优先收 `platform.lisp`、`document-surface-paint.lisp`、
  `chat-input.lisp`。持久化边界（autosave / store / package install）改
  `handler-case` + 一条消息。
- **判据**：脚本进 `make check`；allowlist 只减不增；季度目标 ≤ 400。

### B2 秒级测试子集

`asdf:test-system` 现在 shell 出去跑约 8 分钟门禁。改一个函数要等 8 分钟才有反馈，
对人和 agent 都太慢。

- **动作**：给纯层（`eikonal.document`、`eikonal.typesetting`）加 in-image 快速套件，
  `make test-fast` 目标；与 `--full` 的分工写清楚（快速套件管协议/排版，门禁管集成）。
- **判据**：`make test-fast` < 5s；连续一周每次改纯层先跑它；`--full` 不因此减少断言。

### B3 flaky 审计隔离

`chat-document` / `document-unification` 在 quickload 阶段偶发退 1、重跑即绿
（2026-11-10 聚焦跑观察到两次）。重跑通过不能算通过。

- **动作**：查是不是并行 fasl/state 目录竞争；给每个审计独立 `EIKONAL_STATE_DIR`；
  仍复现的进 `dev/audits/quarantine.sexp` 并记录 owner/原因。
- **判据**：连续 10 次 `--full --jobs 4` 零重跑；或 quarantine 有记录且不计入绿。

### B4 nightly 门禁

不接 GitHub Actions 是决定，但「127/127」不能只是某天的本地事实。

- **动作**：一台机器 nightly 跑 `./dev/check-all.sh --full --jobs 4`，把
  `dev/gate-report.sexp` 按日期存档（例：`dev/reports/2026-11-10.sexp`）。
- **判据**：连续 7 天有报告；失败能在 `dev/gate-status.sh` 与 `dev/.gate.log` 定位到审计名。

## 5. Q2-C 面积与结构（下一批）

### C1 `eikonal.api` 收缩

492 个导出里 315 个是 `:internal`，仍然 `:export`。分层靠审计守，编译器帮不了。

- **动作**：internal 默认不导出，或拆 `eikonal.api.internal`；保留清单由
  `check-package-api-boundary` 的扫描结果决定。
- **判据**：第一阶段 internal 默认不 `:export`；长期目标导出 ≤ 200（stable 92 +
  experimental 85 + 必要的单包 internal）；manifest、`check-api-surface`、九个包
  测试仍绿。

### C2 长行性能用例

`check-perf-budget` 的 10MB 文本是 99 字符一行；document 是「一行一个节点」，
1MB 单行（minified JSON、日志）是这套设计的病理情况。

- **动作**：加一个 1MB 单行的建模/编辑/排版场景。
- **判据**：有上限数字（ms/MB），超限红；基线写进 `dev/bench/budgets.sexp`。

### C3 第二双眼睛：审不变量，不审风格

风格有 `check-style.py`，门禁管行为；缺的是「这次改动碰了哪条不变量」的复核。

- **动作**：写 `dev/review-invariants.md`（10 条问题：写路径/事务/注解/位置/缓存/错误），
  承重提交在消息里附「不变量 + 验证」两段；人或另一个模型按它审 diff。
- **判据**：抽查最近 10 个承重提交，8 个有这两段；发现的问题记进 CHANGELOG 或归档。

### C4 删除决定记录

APNG 这次的矛盾来自「删了但没写为什么、归档在哪」。

- **动作**：`AGENTS.md` 加一条：删测试/审计/功能必须写明归档位置或理由；
  `documentation/archive/decisions.md` 建一张表（日期 / 删了什么 / 为什么 / 在哪取回）。
- **判据**：之后每个删除提交都有一行；`98d60f68` 补一条。

## 6. Q3 候选：编辑面（Genera 线）

Q2 修的是「验证可不可信、面积能不能减」；Q3 是编辑面本身。Genera 值得偷的不是
「再做一个 Lisp OS」，而是三个赌注：**presentation 是通用接口、镜像是可检查的活对象、
用户是程序员**。本节只列候选与判据；Q2-A 的缓存键分类（A2）没做完之前不动 G3。

| 序 | 项 | 规模 | 判据 |
| --- | --- | --- | --- |
| G1 | 类型化参数读取（`accept`） | 1 周 | 声明类型不再退化成字符串；至少 6 类可指认 |
| G2 | 块/单元格成为 presentation | 1 周 | 表格/单元格/标题有类型、命令菜单、`C-h` |
| G3 | displayer/identity 的增量重画 | 2–3 周 | 按 path 失效；不再新增 revision/几何缓存键 |
| G4 | documentation 作为对象槽 | 3–5 天 | 稳定命令/模式/face/kind 100% 可 `C-h` |
| G5 | agent 作为 presentation 客户端 | 1 周 | agent 能用 path 选中块；同一命令三端同参 |

### G1 把 `accept` 做通，参数读取只有一条路

**问题**：`read-command-arguments` 从 `climi::*command-parser-table*` 拿到呈现类型，
却用 `parse-command-argument` 手写 `string` / `integer` / `mode` / `member` /
`completion` 分支，其余退化成字符串；0.4.1 还有 8 处 `CLIM ACCEPT` 换成了
`read-minibuffer-line`（dired 6、rich-text 2）。类型是声明式的，读取器是 switch。

**动作**：迷你缓冲支持一小撮 presentation 类型（buffer、path、command、mode、integer、
document-position/block）；`read-command-arguments` 改为走 `accept`；dired/rich-text
换回。**判据**：声明类型不再静默退化成字符串（有检查）；至少这 6 类能指向活对象；
M-x 与鼠标对同一命令给出同一参数类型。

### G2 块/单元格成为 presentation

**问题**：`present-inline-object` 只覆盖公式/图片/链接；表格、单元格、标题、代码块
有 `block-box`、有路径、有命中，但不是 presentation type，所以「删这一行 / 复制这个
单元格 / 转成 CSV」没有统一的命令入口。

**动作**：`define-document-presentation`（类型、printer、命令、describe、face），
把命中测试已经返回的 path 接上；先做 `:table` / `:table-cell` / `:heading` /
`:code-block`。**判据**：指着表格右键/`C-h`/M-x 解析到同一个 presentation；至少 3 个
命令接受块参数；键盘、鼠标、agent 用同一个 handle。

### G3 displayer/identity 的增量重画

**问题**：这两天的两个 bug 是同一个病——框架在猜「什么变了、什么可见」：输入框按
`document-revision` 缓存，但 revision 到事务提交才动；表格按行高猜「放不放得下」，
而整张表就是一行。缓存键于是越堆越多（revision、epoch、annotation-key、width、
clip-band、whole-lines）。

**动作**：给 layout 盒稳定身份（path + node identity），加 `display-node` /
`update-displayer`，按 path 失效；先从 block-box（表格/代码卡）切片。**判据**：
表格/输入框的重画由 path 失效覆盖；不再新增 revision/几何缓存键；A2 的分类表是
这项的输入。

### G4 documentation 作为对象槽

**问题**：`describe` / `xref` / `help-data` 能查运行时，但叙述文档在
`documentation/*.md`，和对象是两套；Cluffer/API 数字那次对账、退役术语 grep，
本质都是「文档不在对象上」的税。

**动作**：命令、模式、face、node kind、document format 加 `documentation` 协议；
`C-h` 优先读它，markdown 只放叙述与设计。**判据**：stable 命令/模式/face/kind
（用户命令、模式、face、node kind）100% 有可查文档；`C-h` 在任意 presentation
上能显示；退役术语检查改为查注册表
（或只扫叙述层）。

### G5 agent 作为 presentation 客户端

**问题**：Genera 的用户用鼠标/键盘指着对象；eikonal 的 agent 拿到的是文本和函数调用，
工具结果是 buffer 文本/路径/命令名，不是 UI 的 presentation handle。于是「把那张表
第三行删掉」在 agent 侧是字符串解析，在 UI 侧是点击，两边对不上。

**动作**：`editor-bridge` 加 `present` 动作；工具结果携带 node path / command symbol /
buffer id；聊天结果节点渲染成可点的 presentation。**判据**：agent 能按 path 选中一个
块；同一条命令从键盘、鼠标、agent 调用时参数类型一致；`present` 有审计。

### Genera 测试（新功能准入）

任何新功能，问四句：**有 presentation type 吗？命令能把它当参数吗？`C-h` 能描述它吗？
agent 能用同一个 handle 指它吗？** 四个都否，它大概率是一条旁路。这四条并入
C3 的 `dev/review-invariants.md`。

### 不要抄的

Genera 是带专有硬件、网络命名空间和大团队的操作系统；eikonal 是一个人、一个进程、
一个镜像的个人工作室。网络透明、完整窗口系统、站点级 namespace、flavor 兼容层都
不抄；也不抄 flavor 时代的 MI 复杂度——`text-buffer` 的「MODE-MIXIN 必须排在
BUFFER 前面（实测）」是警告，能组合就组合。UI 密度/组合键同理：个人工作流不需要
一千条命令。

### 与 Q2 的顺序

G1、G2 在 Q2-A 之后可并行；G3 必须等 A2 的缓存分类；G4 独立，可与 B1 并行；
G5 等 G1（要先有统一的参数/handle）。Q3 不阻塞 Q2-B 的 `ignore-errors` 棘轮与
nightly 门禁。

## 7. 不排期

- 类型化热路径（`single-float` + `(speed 3)`）：等 profiling 说排版内核是瓶颈再说；
  现在的性能靠缓存与增量。
- 每 document 事务替代全局 `*document-transaction*`：收益大、风险大，先写设计笔记，
  不直接改。
- CI SaaS、LSP、严格乱序 undo、HTTP 归档：维持 [status.md](status.md) §4 的「不排期」。

## 8. 与 Q1 的关系

Q1 的变异测试、恢复演练、容器脚本、`--full` 分组继续保留，不重开。Q2 只加三件事：
**失败可见（B3/B4）、面积可减（B1/C1）、决定可追（A1/C4）**。

## 9. 相关

- 能力与缺口：[status.md](status.md)
- 编辑面骨架：[roadmap.md](roadmap.md)
- 工作台阶段：[platform-roadmap.md](platform-roadmap.md)（已降级）
- Q1 归档：[2026-11-Q1-engineering-health.md](archive/2026-11-Q1-engineering-health.md)
