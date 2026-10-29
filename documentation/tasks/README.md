# 任务拆分与并行窗口

> 状态：design；最后核对：2026-10-29（重规划：D1、T5a-c、T9a-b、集成门禁）。
> 本文把 [document-first-plan.md](../document-first-plan.md) 的阶段拆成可独立执行的
> 任务，供**多个窗口并行**推进。每个任务一个文件：`Tn-*.md`。

## 0. 怎么用

1. 挑一个**依赖已合入**的任务（见 §1），在它自己的窗口里打开。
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
D1 line view 决策 ──────────────┐（最晚 W4 前）
T1 止血与基线                   │
 ├─► T3 投影 ─► T5a 只读 typeset │
 └─► T2 TeX 迁出 ─► T4 typeset ─┘
                                 ├─► T5b 可编辑/消费者 ─► T6 主编辑区 ─► T7 真相 ─► T8 删旧栈
                                 ├─► T5c 聊天 surface
                                 └─► T9a API/盒协议 ─► T9b 分页/块盒子
```

| 波次 | 可并行窗口 | 说明 |
| --- | --- | --- |
| W0 | T1 ∥ D1 | T1 止血/基线；D1 只写决策，不写代码，但必须在 W4 前完成 |
| W1 | T2 ∥ T3 | T2 跨仓迁 TeX；T3 只动 cluffer/document 与投影 |
| W2 | T4 | 只做纯排版引擎，不接 GUI |
| W3 | T5a | 只读 surface + metrics/paint，保留旧路径开关 |
| W4 | T5b ∥ T5c ∥ T9a | T5b 可编辑/消费者；T5c 聊天 surface；T9a API/盒协议 |
| W5 | T6 ∥ T9b | T6 主编辑区验收；T9b 分页/块盒 |
| W6 | T7 | 命令层/undo/注解统一 |
| W7 | T8 | 删除旧栈 |

依赖是**任务级**的：T2 合入后 T4 即可开，不必等 T3；T5b 需要 T5a + D1；T6 需要
T5b；T7 需要 T6 + D1；T8 需要 T7；T9b 需要 T9a。

## 2. 任务表

| 任务 | 阶段 | 内容 | 依赖 | 估计 | 状态 |
| --- | --- | --- | --- | --- | --- |
| [D1](D1-line-view.md) | P-1 | line view 去留决策（已选 A：只读源码视图） | — | 0.5 轮 | done |
| [T1](T1-stopgap.md) | P0 | 三个止血修复、基准脚本、并行 FASL 缓存 | — | 1 轮 | done |
| [T2](T2-tex-move.md) | P0b | TeX 引擎并入 `../eikonal.math/`，腾出 `eikonal.typesetting` | T1 | 1 轮 | done |
| [T3](T3-projection.md) | P1 | `eikonal.cluffer.document` 文档视图、节点/注解缓存 | T1 | 3–4 轮 | done |
| [T4](T4-typesetting-core.md) | P2 | 盒模型、度量协议、断行、索引、增量、shadow 对照 | T2 | 3–4 轮 | done |
| [T5a](T5a-surface-core.md) | P3a | typeset 只读 surface、CLIM metrics/paint、开关 | T3, T4 | 2 轮 | done |
| [T5b](T5b-surface-consumers.md) | P3b | 可编辑 surface/消费者迁移，删旧 layout/draw | T5a, D1 | 2–3 轮 | done |
| [T5c](T5c-chat-surface.md) | P3c | 主聊天 surface viewport/跟底/默认开 | T5a | 1–2 轮 | done |
| [T6](T6-main-surface.md) | P4 | 主编辑区/分窗/IME/搜索验收，性能门禁 | T5b | 1–2 轮 | done |
| [T7](T7-truth.md) | P5 | 命令只走 document 事务、undo 统一 | T6, D1 | 2–3 轮（A） | done |
| [T8](T8-remove-legacy.md) | P6 | 删除 analyzer/fundamental view/旧窗格/重复实现 | T7, D1 | 2–3 轮 | running |
| [T9a](T9a-api-boxes.md) | P7a | typesetting.md、API v6、盒协议、math 适配 | T5a | 1–2 轮 | done |
| [T9b](T9b-pagination-blocks.md) | P7b | 分页/打印、块盒子、pdf 示例 | T9a | 2–3 轮 | done |

总计约 **20–28 轮**（D1=A 只读源码），D1=B 可编辑再 +2 轮；按并行波次日历约
**16–22 轮**。T5 拆开后的估计比原 18–24 更接近可执行范围。

## 3. 并行规则

### 3.1 文件所有权

- 每个任务文件列了「你拥有的文件」；**只有这些文件可以改**。
- 其余文件一律只读；需要改时写进结果的「阻塞」，由集成者排给下一个任务。
- 所有权在波次边界可以转移（例如 `chat.lisp` 先归 T5c，T8 再碰），以任务文件为准。
- T5a/T5b 共用 `document-surface.lisp`，但分波次：T5a 只改只读分支，T5b 才切默认可编辑。

### 3.2 共享文件（集成者专属）

这些文件**任务窗口不要改**，由集成者在合入时统一更新：

- `CHANGELOG.md`
- `documentation/status.md`
- `documentation/README.md`
- `documentation/document-first-plan.md`
- `documentation/roadmap.md`
- `documentation/tasks/README.md`（§2 状态、§6 状态）
- `documentation/tasks/*.md` 的结果/状态（任务自己写结果，集成者汇总状态）
- `dev/check-all.sh`（新审计的登记）
- `MIGRATION.md`（T2/T3 并行时由集成者合并两行改动，任务只写结果）

### 3.3 构建缓存与并发

同一个 checkout 里并行跑构建会抢 `_eikonal-fasl/`。T1 合入后每个窗口用自己的缓存：

```sh
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-T3 ./run.sh
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-T3 make check   # make 目标会继承环境
```

在 T1 合入前不要并行构建：先串行等 T1。

### 3.4 Git 纪律

- 只 `git add` 自己改的文件；**禁止 `git add -A` / `git commit -a`**。
- 提交信息按 `STYLE.md`：先做了什么，再为什么，最后验证方式。
- 一个任务可以多次提交；不要把别的任务的改动夹带进来。
- 工作区如有别人的未提交改动，不要 stash/checkout 它们。

### 3.5 验收命令

每个任务至少跑：

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-Tn make check
```

再跑任务文件里列出的专项审计/基准。`make audit` 只在集成者合入时跑（耗时且要全绿）；
改动 API/typeset/packages 时还要跑 `make packages`，见 §5。

## 4. 窗口开工/收工清单

开工：

- [ ] 依赖任务的状态是 done（看 §6 或 git log）。
- [ ] `git status` 里没有你准备改的文件被别的窗口占用。
- [ ] 读过对应的规划小节与任务文件全文。
- [ ] D1 未决时不要开 T5b/T7/T8。

收工：

- [ ] 只改了「你拥有的文件」。
- [ ] 专项审计/基准有输出，数字抄进结果。
- [ ] `make check` 通过（用独立 FASL 缓存）。
- [ ] 结果一节写了：改了哪些文件、命令与数字、遗留/阻塞、下一步建议。
- [ ] 只 add 自己的文件并提交。

## 5. 集成者在波次边界的检查

1. `git status` 与 `git diff`：确认每个窗口只改了它拥有的文件。
2. 合入顺序按依赖；合入后跑对应门禁：

| 波次 | 必跑 |
| --- | --- |
| W0 | `make check`；D1 决策落纸 |
| W1 | `make check`；T2 的 `asdf:test-system "eikonal.math"`；T3 的 `check-document-projection` |
| W2 | `make check`；T4 的 `asdf:test-system "eikonal.typesetting"` + parity |
| W3 | `make check` + `make audit`（只读 surface） |
| W4 | `make check` + `make audit` + `make packages`（API/typeset 影响六包） |
| W5 | `make check` + `make audit` + `make packages` + `make workspace` |
| W6 | `make check` + `make audit`（全量） |
| W7 | 四套门禁 + `./dev/build-package-archive.sh` |

3. 更新 §2/§6 状态、`documentation/status.md`、`CHANGELOG.md`、规划文档里的阶段状态。
4. 把新审计登记进 `dev/check-all.sh`（任务不直接改它）。
5. 依据上一个任务的结果，调整下一个任务的「前置条件/已知坑」。

## 6. 任务状态

> 状态值：`pending` / `running` / `done` / `blocked`。
> 任务窗口只在自己的 `Tn-*.md` 末尾写结果；本表由集成者改。

| 任务 | 状态 | 备注 |
| --- | --- | --- |
| D1 | done | 2026-10-29 用户确认 A：只读源码视图；T7 2–3 轮、T8 删旧 view |
| T1 | done | 2026-10-29 完成：3 修复 + bench + `EIKONAL_FASL_DIR`；聊天 surface 留 T5c |
| T2 | done | 2026-10-29 完成：math 测试 639 项；核心 `typesetting/` 已删；归档含引擎 |
| T3 | done | 2026-10-29 完成：view + 18 项审计；20k node-at 0.15µs；message-node 缓存 |
| T4 | done | 2026-10-29 完成：55 项测试；parity 9 项；20k 行 149ms / 改一段 17ms |
| T5a | done | 2026-10-29：只读 surface + document-window 走 typeset；旧路径保留；caret 差 0px |
| T5b | done | 旧 layout/draw 已删；文件 buffer 只读源码视图完成；内存 buffer line view 留给 T7 |
| T5c | done | 默认开、viewport 换孩子、尺寸、跟底/手动滚动完成 |
| T6 | done | 交互审计全过；性能例外转 post-T9 backlog |
| T7 | done | line-view 直写已清；undo 63 项通过；注解走 buffer 后端存储 |
| T8 | running | 对象点击坐标已解（审计的 x 少了 inset）；surface/window 只走 typeset、开关已删（`989622f`）；余旧栈删除 |
| T9a | done | API v6、盒协议、typesetting.md、math 盒适配完成 |
| T9b | done | 分页/block-box/quote-code-list/表格列宽/PDF 示例完成 |

## 7. 现状核对（2026-10-29）

> rebase 到 `ff1677e` / `e91601e` 后按代码复核；行号以当前 `master` 为准。

### 7.1 T1

- `document-layout-link-at` 仍把 `render-context` 当 plist：`getf` 在
  [document-layout.lisp:313](../../code/gui/clim-esa/base/document-layout.lisp#L313)。
- 版面缓存键仍只有 revision / 宽度 / 注解数，没有文档身份：
  [document-surface.lisp:120](../../code/gui/clim-esa/document-surface.lisp#L120)。
- `invalidate-layout-tops` 仍无条件 `maphash` 全表（同文件 :576 起）。
- 没有 `dev/bench/`；`dev/bootstrap.lisp` 没有 `EIKONAL_FASL_DIR`。
- 聊天暂停开关已提交（`*chat-transcript-surface-enabled*` 默认 NIL），修复
  viewport/跟底后由 T5c 重新默认打开。

### 7.2 T2

- 已完成：核心 `typesetting/` 已删除；TeX 引擎只在
  `../eikonal.math/typesetting/`（`eikonal.math.typesetting`）。
- math 的 ASDF 测试系统是 `eikonal.math/typesetting-tests`，`make test` 跑 639 项；
  tools/examples/README/LICENSE 已迁入 math。
- `check-rich-text-framework`、`dev/tools/run-typesetting-tests.lisp`、NOTICE、
  README/STYLE/MIGRATION/dev-README/architecture/rich-text 已改指
  `eikonal.math.typesetting`。
- math `Makefile` 的 `dist` 已包含 `typesetting/` 与 `tests/`，并补了 `.PHONY`；
  归档安装验证通过。

### 7.3 T3

- 已完成：`eikonal.cluffer.document` 按行缓存节点，`document-node-at` 二分；
  未改行节点对象复用，20k 行单次 0.15 µs。
- 注解 projection 仍在 `document-adapter`（视图只缓存结果，避免 base/view 环）；
  连续读同一张注解表 EQ。
- message-node 按 (live/折叠/正文) 缓存；流式只重建变化的一条。
- 依赖方向由 `eikonal.base` -> `eikonal.cluffer.document`；upstream `eikonal.cluffer`
  未反向依赖 `eikonal.document`，`MIGRATION.md` 已记录。
- 行索引仍是每次同步重建前缀和（O(行数)），节点不重建；Fenwick 留给后续实测。

### 7.4 T4/T5

- T4 已完成：`eikonal.typesetting` 独立于 CLIM；55 项测试、parity 9 项全过。
- T5a 已完成：只读 surface 与 document-window 在开关
  `*document-surface-typeset-p*` 打开时走 typeset；旧 `layout-document` 路径保留。
- 类型化 metrics/paint 在 `code/gui/clim-esa/base/typeset-{metrics,paint}.lisp`；
  caret 与旧实现 x/y 差 0px，链接/文本命中、滚动缓存通过。
- T5b 才切可编辑并删旧实现；T5c 单独修聊天。

### 7.5 T6

- Phase F/G 的用户可见部分已在 0.1.1 完成：txt/md 打开默认 surface
  （[buffer-switch.lisp:221](../../code/gui/clim-esa/buffer-switch.lisp#L221) 的
  `open-main-document-surface`）、分窗每窗独立 session/view state、IME/搜索/滚动已接。
- T6 不再是"把主编辑区切到 surface"，而是"**验证 T5b 的 typeset 路径**并过性能门禁"。

### 7.6 T7

直接写 Cluffer 的实际位置（document surface 已经走 `session-edit`）：

| 位置 | 写什么 | 归属 |
| --- | --- | --- |
| `base/delete-table.lisp`、`base/transform-table.lisp` | `edit:perform`（删/大小写/transpose/表达式） | line view 命令表；D1=A 时删 |
| `code/base/mode.lisp`（`mode-indent-line`） | `edit:delete-item-forward` / `insert-items` | line view 缩进；D1=A 时删 |
| `chat/chat-commands.lisp` | `join-line` / `delete-items-at-position` | T8 删除；T7 扫描要暂存 |
| `motion-table.lisp` / `insert-table.lisp` | `edit:perform 'edit:move` / copy | 非内容写；扫描白名单 |
| `code/base/document-adapter.lisp` | `document-insert/delete/replace` | 后端内部，保留 |
| `code/base/buffer.lisp` | `edit:perform :around`（undo） | 后端内部，保留 |

**T7 前必须先做 D1**：只读源码视图（A）能删掉 line-view 表；保留可编辑（B）要给
buffer 后端补 range 操作。T7 的静态扫描必须按操作分类，不能只 grep `edit:perform`，
否则 move/copy/旧聊天会误报。

### 7.7 T8

| 旧实现 | 行数 |
| --- | --- |
| `code/gui/clim-esa/view/fundamental/view.lisp`（含 `display-lines`） | 2009 |
| `code/syntax/fundamental/analyzer.lisp` + view/packages/asd | 199 + |
| `code/gui/clim-esa/chat/chat-transcript-view.lisp` | 1462 |
| `code/gui/clim-esa/base/document-layout.lisp`（T5b 删） | 367 |
| `code/gui/clim-esa/base/renderer.lisp` 的重排部分（T5b 删，保留绘制原语） | 493 中的一部分 |

D1=A 时 T8 可删 fundamental view/syntax；D1=B 时保留编辑表，只删显示/重排。删除前
确认 `eikonal.clim.view` 的协议方法还有谁在用（isearch、补全、窗口位置）。

### 7.8 与迁移无关、但顺手发现

- 0.1.1 新增的 `code/package/lock.lisp` 结构清晰：同目录临时文件 + rename、写失败
  只 warn（[install.lisp:337](../../code/package/install.lisp#L337)），不阻断已成功的
  目录事务；审计 `check-package-lock` 覆盖原子写与漂移。无需改。
- `chat-commands.lisp` 的 `%clear-line-items` 手工补 `notify-item-count-changed`，
  是旧转录缓冲区的脆弱点；随 T8 删除。
- 状态文档原先写"主聊天面板自动用 document surface"，与 `*chat-transcript-surface-enabled*`
  默认 NIL 不一致；已在 `status.md` 修正为 🟡 并加已知缺口。

## 8. 明确不在本轮规划内

以下按 [status.md](../status.md) 的已知缺口保留，**不要误以为 T1–T9 覆盖**：

- 图片 SVG/显式格式/显示尺寸（`eikonal.image`）；
- 公式直接编辑升级为节点写路径（T9a 只做盒协议/只读渲染）；
- Info 阅读器；
- 其他语言包；
- 包锁文件第二版（恢复/同步）；
- 聊天产品化之外的其它面板；
- 发布版本号/标签（由集成者在波次边界另定）。
