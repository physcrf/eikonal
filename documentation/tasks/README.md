# 任务拆分与并行窗口

> 状态：design；最后核对：2026-10-28。
> 本文把 [document-first-plan.md](../document-first-plan.md) 的阶段拆成可独立执行的
> 任务，供**多个窗口并行**推进。每个任务一个文件：`Tn-*.md`。
>
> 设计、阶段目标与总估计在规划文档；这里只回答"谁在哪个窗口做什么、能碰哪些文件、
> 怎么算做完"。

## 0. 怎么用

1. 挑一个**依赖已合入**的任务（见 §2），在它自己的窗口里打开。
2. 把该任务文件全文给窗口（或让它先读 `documentation/tasks/Tn-*.md`），并要求它：
   - 只改「你拥有的文件」；
   - 只 `git add` 自己改的文件，禁止 `git add -A`；
   - 完成后在本文件末尾的 **结果** 一节写清改了哪些文件、跑过哪些命令、数字与遗留。
3. 依赖合入前不要开工；拿不准就把问题写进结果的「阻塞」。
4. 任务之间的共享文件由**集成者**（主窗口/人）在波次边界统一改，见 §3。

窗口启动模板：

```text
读 documentation/tasks/Tn-*.md 全文，按其中的「步骤」执行。
只改「你拥有的文件」；完成前跑完验收命令，并把结果写进该文件末尾的「结果」一节。
遇到需要改共享文件或别的任务的文件，不要动，写进「阻塞」。
```

## 1. 依赖与波次

```text
T1 止血与基线
 ├─► T3 投影（Cluffer 文档视图） ─┐
 └─► T2 TeX 迁出 ─► T4 typesetting 内核 ─┴─► T5 surface 统一
                                              ├─► T6 主编辑区换 typeset
                                              │     └─► T7 真相统一 ─► T8 删除旧栈
                                              └─► T9 能力上探（可与 T6 并行）
```

| 波次 | 可并行窗口 | 说明 |
| --- | --- | --- |
| W0 | T1 | 止血与基线，必须先合入；它建好基准与并行基建 |
| W1 | T2 ∥ T3 | T2 只动 typesetting/文档，T3 只动 cluffer/document 与投影；互不相交 |
| W2 | T4（T2 合入后即可开，不必等 T3） | 新系统要 `eikonal.typesetting` 这个名字，必须等 T2 删掉旧系统 |
| W3 | T5 | 需要 T3+T4 都合入 |
| W4 | T6 ∥ T9 | T6 动 GUI 主编辑区，T9 动 typesetting/api/包；文件不相交 |
| W5 | T7 | 需要 T6 |
| W6 | T8 | 需要 T7；只做删除与收尾 |

任务的依赖是**任务级**的：W1 里 T2 先合入，T4 就能开工，不必等 T3 跑完。

## 2. 任务表

| 任务 | 阶段 | 内容 | 依赖 | 估计 | 状态 |
| --- | --- | --- | --- | --- | --- |
| [T1](T1-stopgap.md) | P0 | 三个止血修复、基准脚本、并行 FASL 缓存 | — | 1 轮 | pending |
| [T2](T2-tex-move.md) | P0b | TeX 引擎并入 `../eikonal.math/`，腾出 `eikonal.typesetting` | T1 | 1 轮 | pending |
| [T3](T3-projection.md) | P1 | `eikonal.cluffer.document` 文档视图、节点/注解缓存 | T1 | 3–4 轮 | pending |
| [T4](T4-typesetting-core.md) | P2 | 盒模型、度量协议、断行、索引、增量、shadow 对照 | T2（基线来自 T1） | 3–4 轮 | pending |
| [T5](T5-surface.md) | P3 | document surface 统一到 typeset，删重复实现 | T3, T4 | 2–3 轮 | pending |
| [T6](T6-main-surface.md) | P4 | 主编辑区换用 typeset 路径（默认 surface 已有） | T5 | 1–2 轮 | pending |
| [T7](T7-truth.md) | P5 | 命令只走 document 事务，undo 统一 | T6 | 3–4 轮 | pending |
| [T8](T8-remove-legacy.md) | P6 | 删除 analyzer/fundamental view/旧窗格/重复实现 | T7 | 2 轮 | pending |
| [T9](T9-capabilities.md) | P7 | 分页/表格/两端对齐/盒协议，`:typesetting.md` | T5 | 2–3 轮 | pending |

总计约 18–24 轮（与规划文档 §4 的估计一致；T6 前身已完成，省 1 轮）。

## 3. 并行规则

### 3.1 文件所有权

- 每个任务文件列了「你拥有的文件」；**只有这些文件可以改**。
- 其余文件一律只读；需要改时写进结果的「阻塞」，由集成者排给下一个任务。
- 所有权在波次边界可以转移（例如 `chat.lisp` 先归 T1，T6 才再碰），以任务文件为准。

### 3.2 共享文件（集成者专属）

这些文件**任务窗口不要改**，由集成者在合入时统一更新：

- `CHANGELOG.md`
- `documentation/status.md`
- `documentation/README.md`
- `documentation/document-first-plan.md`
- `documentation/roadmap.md`
- `documentation/tasks/README.md`（§2 的状态列）
- `dev/check-all.sh`（新审计的登记）

任务自己的结果写在自己 `Tn-*.md` 的「结果」一节，集成者据此更新上面这些文件。

### 3.3 构建缓存与并发

同一个 checkout 里并行跑构建会抢 `_eikonal-fasl/`。T1 会给 `dev/bootstrap.lisp` 加
`EIKONAL_FASL_DIR` 支持；此后每个窗口用自己的缓存：

```sh
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-T3 ./run.sh
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-T3 make check   # make 目标会继承环境
```

在 T1 合入前不要并行构建：先串行等 T1。

### 3.4 Git 纪律

- 只 `git add` 自己改的文件；**禁止 `git add -A` / `git commit -a`**（会带上别的窗口的改动）。
- 提交信息按 `STYLE.md`：先做了什么，再为什么，最后验证方式。
- 一个任务可以多次提交；不要把别的任务的改动夹带进来。
- 工作区如有别人的未提交改动，不要 stash/checkout 它们。

### 3.5 验收命令

每个任务至少跑：

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-Tn make check
```

再跑任务文件里列出的专项审计/基准。`make audit` 只在集成者合入时跑（耗时且要全绿）。

## 4. 窗口开工/收工清单

开工：

- [ ] 依赖任务的状态是 done（看 `documentation/tasks/README.md` §2 或 git log）。
- [ ] `git status` 里没有你准备改的文件被别的窗口占用。
- [ ] 读过对应的规划小节与任务文件全文。

收工：

- [ ] 只改了「你拥有的文件」。
- [ ] 专项审计/基准有输出，数字抄进结果。
- [ ] `make check` 通过（用独立 FASL 缓存）。
- [ ] 结果一节写了：改了哪些文件、命令与数字、遗留/阻塞、下一步建议。
- [ ] 只 add 自己的文件并提交。

## 5. 集成者在波次边界的检查

1. `git status` 与 `git diff`：确认每个窗口只改了它拥有的文件。
2. 合入顺序按依赖；合入后跑 `make audit`（全量），失败就退回该任务。
3. 更新 §2 状态、`documentation/status.md`、`CHANGELOG.md`、规划文档里的阶段状态。
4. 把新审计登记进 `dev/check-all.sh`（任务不直接改它）。
5. 依据上一个任务的结果，调整下一个任务的「前置条件/已知坑」。

## 6. 任务状态

> 状态值：`pending` / `running` / `done` / `blocked`。
> 任务窗口只在自己的 `Tn-*.md` 末尾写结果；本表由集成者改。

| 任务 | 状态 | 备注 |
| --- | --- | --- |
| T1 | pending | 聊天暂停开关已先落地（`b98704d`）；余 3 个修复 + 基准 + FASL 缓存 |
| T2 | pending | 可与 T3 并行；core 的 `typesetting/` 仍占着系统名 |
| T3 | pending | 可与 T2 并行；投影仍是每次全量重建 |
| T4 | pending | 等 T2 合入（要 `eikonal.typesetting` 名字） |
| T5 | pending | 等 T3+T4；主编辑区/聊天/窗口共用同一个 surface |
| T6 | pending | 前身 Phase F/G 已完成；余"换 typeset + 性能门禁"，1–2 轮 |
| T7 | pending | 先定 line view 去留（见 §7.6） |
| T8 | pending | 等 T7；旧栈清单见 §7.7 |
| T9 | pending | 等 T5，可与 T6 并行 |

## 7. 现状核对（2026-10-29）

> rebase 到 `ff1677e` 后按代码复核了一遍；结论用来说明"任务文件里哪些还成立、
> 哪些范围要收窄"。行号以当前 `master` 为准。

### 7.1 T1

- `document-layout-link-at` 仍把 `render-context` 当 plist：`getf` 在
  [document-layout.lisp:313](../../code/gui/clim-esa/base/document-layout.lisp#L313)。
- 版面缓存键仍只有 revision / 宽度 / 注解数，没有文档身份：
  [document-surface.lisp:120](../../code/gui/clim-esa/document-surface.lisp#L120)。
- `invalidate-layout-tops` 仍无条件 `maphash` 全表（同文件 :576 起）。
- 没有 `dev/bench/`；`dev/bootstrap.lisp` 没有 `EIKONAL_FASL_DIR`。
- 聊天暂停开关已提交（`*chat-transcript-surface-enabled*` 默认 NIL），修复
  viewport/跟底后应重新默认打开。

### 7.2 T2

- core 的 `typesetting/` 仍在，`eikonal.typesetting` 仍是 TeX 引擎；`../eikonal.math`
  里的拷贝仍是 vendored 源码、没有 ASDF 测试系统。
- core 的 `typesetting/eikonal.typesetting.asd` **没有 `:serial t`**：改 `node.lisp`
  结构不会触发依赖文件重编译，清缓存前会报 "redefine STRUCTURE-OBJECT"。
- `typesetting/test/` 有 11 个 fiveam 文件；`dev/tools/run-typesetting-tests.lisp`
  仍指向 core 系统；`check-rich-text-framework` 的两条断言仍写 `eikonal.typesetting`。

### 7.3 T3

- `document-node-at` 仍是 `(nth index (buffer-document-nodes buffer))`，每次重建整份
  投影；`document-node-count` 每次重算 `%buffer-line-node-starts`。
- 聊天 message-node 只缓存了 Markdown 块（`chat-message-markdown-*`），节点本身每次
  流式都重建。
- `cluffer:items` 对关闭行返回行自己的向量（不可保存），投影必须复制字符串。

### 7.4 T4/T5

- `layout-document` 与 `draw-document` 都在；`document-surface-display` 每帧用
  `draw-document`，`document-surface-layout` 仍调 `layout-document`。
- 块仍按子节点整行堆叠，不做软换行；`document-window` 也用 `draw-document`。
- `document-surface-layout` 每次调用都 `(length (document-annotations document))`，
  buffer 后端会重建整张注解表；T3 的注解缓存要顺带解决。

### 7.5 T6

- Phase F/G 的用户可见部分已在 0.1.1 完成：txt/md 打开默认 surface
  （[buffer-switch.lisp:221](../../code/gui/clim-esa/buffer-switch.lisp#L221) 的
  `open-main-document-surface`）、分窗每窗独立 session/view state、IME/搜索/滚动已接。
- 因此 T6 不再是"把主编辑区切到 surface"，而是"**把已有 surface 的绘制/命中换到
  T5 的 typeset 路径，并过性能门禁**"，估算从 2–3 轮降到 1–2 轮。

### 7.6 T7

直接写 Cluffer 的实际位置（document surface 已经走 `session-edit`）：

| 位置 | 写什么 | 归属 |
| --- | --- | --- |
| `base/delete-table.lisp`、`base/transform-table.lisp` | `edit:perform`（删/大小写/transpose/表达式） | **line view 命令表** |
| `code/base/mode.lisp`（`mode-indent-line`） | `edit:delete-item-forward` / `insert-items` | line view 缩进 |
| `chat/chat-commands.lisp` | `join-line` / `delete-items-at-position`（清/截断转录缓冲区） | 旧聊天转录，T8 删除 |
| `code/base/document-adapter.lisp` | `document-insert/delete/replace` 的 buffer 实现 | 后端内部，保留 |

**T7 前必须先定 line view 的去留**：它现在是可编辑的逃生口，所以命令表直接写 Cluffer；
如果逃生口改成只读源码视图，这些表可以删；如果保留可编辑，就得让它们也走 session，
否则 T7 的"命令层无 Cluffer 直写"不成立。

### 7.7 T8

| 旧实现 | 行数 |
| --- | --- |
| `code/gui/clim-esa/view/fundamental/view.lisp`（含 `display-lines`） | 2009 |
| `code/syntax/fundamental/analyzer.lisp` + view/packages/asd | 199 + |
| `code/gui/clim-esa/chat/chat-transcript-view.lisp` | 1462 |
| `code/gui/clim-esa/base/document-layout.lisp`（T5 删） | 367 |
| `code/gui/clim-esa/base/renderer.lisp` 的重排部分（T5 删，保留绘制原语） | 493 中的一部分 |

删除前先确认 `eikonal.clim.view` 的协议方法还有谁在用（isearch、补全、窗口位置）。

### 7.8 与迁移无关、但顺手发现

- 0.1.1 新增的 `code/package/lock.lisp` 结构清晰：同目录临时文件 + rename、写失败
  只 warn（[install.lisp:337](../../code/package/install.lisp#L337)），不阻断已成功的
  目录事务；审计 `check-package-lock` 覆盖原子写与漂移。无需改。
- `chat-commands.lisp` 的 `%clear-line-items` 手工补 `notify-item-count-changed`，
  是旧转录缓冲区的脆弱点；随 T8 删除。
- 状态文档原先写"主聊天面板自动用 document surface"，与 `*chat-transcript-surface-enabled*`
  默认 NIL 不一致；已在 `status.md` 修正为 🟡 并加已知缺口。
