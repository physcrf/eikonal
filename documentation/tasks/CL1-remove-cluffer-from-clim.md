# CL1 — 从 eikonal.clim 摘掉 Cluffer（Edward input editor）

> 状态：**done**（2026-11-10 完成 P0–P4）。
> 前置：[DS1](DS1-single-storage.md) 已完成，eikonal 核心不再依赖 Cluffer。
> 相关：[document-contract.md](../document-contract.md)、
> [architecture.md](../architecture.md) §2.1、[status.md](../status.md) §3.4。

## 0. 一句话

eikonal 核心已经不用 Cluffer 了；但同级 `eikonal.clim` 的 input editor（Edward）还依赖
它，`eikonal.clim.core/streams` 的 `:depends-on` 里仍有 `eikonal.cluffer`。这个任务的目标
是**让 eikonal.clim 也不再需要 Cluffer**，然后删掉同级 `../cluffer` checkout。

## 1. 现状（2026-11-10 复核）

核心侧

- `eikonal/code` 与 `eikonal/text-editing` 中 `eikonal.cluffer` / `cluffer:` 的引用为 **0**。
- 核心 ASDF 依赖里没有 cluffer；0.4.0 发布说明已把 Cluffer 标为「只有 eikonal.clim 用」。

eikonal.clim 侧

| 文件 | `eikonal.cluffer` 引用数 | 作用 |
| --- | ---: | --- |
| `toolkits/clim/system/internal-buffer.lisp` | 162 | 基于 Cluffer 的 line buffer（输入编辑的底层存储） |
| `toolkits/clim/input-editor/edward.lisp` | 70 | Edward input editor 本体 |
| `toolkits/clim/system/cluffer-clim.lisp` | 28 | Cluffer 与 CLIM sheet/stream 的桥 |
| `toolkits/clim/input-editor/editing-stream.lisp` | 21 | `standard-input-editing-stream` |
| `toolkits/clim/input-editor/gadgets.lisp` | 12 | 文本编辑 gadget |

- `toolkits/clim/eikonal.clim.core.asd` 的 `eikonal.clim.core/streams` 明写
  `:depends-on ("eikonal.silex" "trivial-garbage" "eikonal.cluffer")`。
- `standard-input-editing-stream` 还被 `input-editor/accept.lisp`、
  `builtin/global-commands.lisp` 和 examples 引用。

eikonal 实际使用情况

- eikonal 代码里对 `standard-input-editing-stream` 的引用为 **0**；
  自由文本输入走 `read-minibuffer-line`（30 处）。
- [extended-command.lisp](../../code/gui/clim-esa/extended-command.lisp) 的注释明确写着
  「本树的迷你缓冲不是 interactor，CLIM 的 ACCEPT 在迷你缓冲上不可用」，所以 eikonal
  的命令参数读取绕开了 CLIM 的 input editor。
- 仍有 8 处 `eikonal.clim:accept` 调用（`dired-actions.lisp`、`rich-text.lisp`、
  `mode.lisp` 的 presentation 方法）。它们可能只在 dired/富文本这些路径上，
  需要逐条确认是否本来就是死路或可换成 minibuffer。

结论：Cluffer 对 eikonal 是**编译期包袱**，运行期大概率没有走到；但 eikonal.clim
的 system 定义和类引用还在，不能直接删库。

## 2. 目标

1. `eikonal.clim` 的 system 依赖里不再出现 `eikonal.cluffer`。
2. `eikonal.clim` 的 input editing 路径用非 Cluffer 实现（或整块删掉）。
3. 工作区里不再需要同级 `../cluffer` checkout；`dev/bootstrap.lisp` 的源码注册不需要
   为它保留特例。
4. 核心门禁、eikonal.clim 的构建与测试全绿；eikonal 的交互路径不回退。

## 3. 非目标

- 不重写 eikonal 自己的编辑器存储（那是 DS1，已完成）。
- 不追 McCLIM 上游的 input editor 演进；本仓的 CLIM 是裁剪后的 fork。
- 不为 CLIM examples 保留完整 input editor 兼容；examples 可以删或标为不支持。

## 4. 阶段

### P0 — 盘点与基线（0.5 天）

- 列出 5 个 cluffer 文件里每个 public 符号的消费者，区分：
  - 只在 input editor 内部用；
  - 被 `accept.lisp` / `global-commands.lisp` / `silex` 导出面用；
  - 被 examples/tests 用。
- 逐条确认 eikonal 的 8 处 `accept` 调用：哪些真的能到达，哪些早就因为
  「迷你缓冲不是 interactor」而不可用。
- 记录 `eikonal.clim` 当前可加载、examples 可跑的基线（至少 `eikonal.clim` 系统构建）。
- **出口**：消费者表 + accept 调用点结论 + 一份「删/换/留」清单。

### P1 — eikonal 侧脱离 CLIM input editor（1–2 天）

- 把 8 处 `eikonal.clim:accept` 换成 `read-minibuffer-line` 或命令自己的读取函数。
  优先处理 dired-actions、rich-text；`mode.lisp` 的 presentation 方法确认是否还需要。
- 确认 eikonal 不再创建 `standard-input-editing-stream`，也不依赖 `accept` 的
  interactor 分支。
- **出口**：eikonal 的 `grep accept` 只剩余不需要 input editor 的路径；
  `check-dired`、`check-rich-text`、`check-mode` 相关审计绿。

### P2 — eikonal.clim 摘掉 input editor / Cluffer（2–4 天）

两条路，P0 后选一条：

- **A. 整块删 input editor**：从 `eikonal.clim.core/streams` 移除 `input-editor`
  模块与 `cluffer-clim` / `internal-buffer`，删掉 `standard-input-editing-stream`
  相关的 `accept` 方法、presentation action 和 examples。适合「eikonal 完全不用
  interactor」的情况。
- **B. 保留最小 input editing，换非 Cluffer 实现**：用一个基于字符串/行的简单
  buffer 重写 `internal-buffer` 与 `editing-stream`，Edward 的命令层保留。
  工作量大，只有在 P0 证明某条路径仍需要交互式输入编辑时才选。

无论哪条路，都要：

- 更新 `eikonal.clim.core.asd` 的依赖与 components；
- 清理 `silex` 包导出面里只服务于 input editor 的符号；
- 删除 `cluffer-clim.lisp`、`internal-buffer.lisp`、`edward.lisp`、
  `editing-stream.lisp`、`gadgets.lisp`（或替换）；
- 更新 `eikonal.clim` README 的依赖说明。

### P3 — 删同级 cluffer checkout（0.5 天）

- 删除 `../cluffer`（本地新仓，未推送；提交 `e315f1e`）。
- `eikonal/dev/bootstrap.lisp` 的显式目录注册不再需要 cluffer。
- 更新 `MIGRATION.md`、`NOTICE`、`COMPATIBILITY.md`、`documentation/status.md`：
  Cluffer 从「eikonal.clim 的依赖」改为「已完全移除」。
- **出口**：`grep -rn eikonal.cluffer` 在 eikonal 与 eikonal.clim 里为 0；
  `asdf:find-system "eikonal.cluffer"` 为 NIL。

### P4 — 验证与收口（1 天）

- `./dev/check-all.sh --full` → 127/127。
- `./dev/check-package-repos.sh` → exit 0。
- `eikonal.clim` 的构建（至少 `ql:quickload "eikonal.clim"`）与现有 tests/examples
  的冒烟；不再支持的 examples 明确删除或标注。
- 在 `documentation/status.md` §3.4 和 release notes 里记结果。

## 5. 出口判据

- eikonal.clim 的 `:depends-on` 不含 `eikonal.cluffer`，代码里 0 引用。
- 工作区不再需要 `../cluffer`；删除后核心与 eikonal.clim 都能构建。
- eikonal 的自由文本提示仍可用（`read-minibuffer-line` 路径）。
- 核心 full 门禁与包测试全绿。
- 没有为了变绿而放宽断言；删掉的只是 input editor / cluffer 路径。

## 6. 风险

- **accept 的 interactor 分支**：`input-editor/accept.lisp` 里
  `standard-input-editing-stream` 的方法和 `builtin/global-commands.lisp` 的
  presentation action 需要一起处理，否则 CLIM 编译不过。
- **examples**：`examples/accepting-values-test.lisp`、`two-prompts.lisp`、
  `av-test.lisp` 依赖 input editing；本仓不以 examples 为验收面，可以删或降级。
- **presentation 类型**：`mode.lisp` 的 `accept` 方法可能被 CLIM 命令参数读取用到，
  需要 P0 确认。
- **回滚**：`../cluffer` 的提交 `e315f1e` 保留了完整树；eikonal.clim 的改动应在独立
  分支/提交，失败可回退。
- **0.4.0 已发布**：本任务属于 0.4.0 之后的清理，不改已发布的 tag；完成后按需发
  0.4.1 或 0.5.0。

## 7. 文件所有权

- eikonal：`dev/bootstrap.lisp`、`documentation/status.md`、`MIGRATION.md`、
  `NOTICE`、`COMPATIBILITY.md`、`code/gui/clim-esa/{dired-actions,rich-text,mode}.lisp`
  里的 accept 调用点。
- eikonal.clim：`toolkits/clim/eikonal.clim.core.asd`、
  `toolkits/clim/input-editor/*`、`toolkits/clim/system/{cluffer-clim,internal-buffer}.lisp`、
  `toolkits/clim/builtin/global-commands.lisp`、`silex/system/packages.lisp`、
  `README.md`、examples。
- `../cluffer`：只在 P3 删除；删除前不要再改内容。

## 8. 待决问题

1. eikonal 的 8 处 `accept` 里，哪些是真能到达的？如果全都不可达，P2 走 A 方案。
2. CLIM examples 是否保留？如果保留，是否为它们维护一个非 Cluffer 的最小
   input editing 实现？
3. ~~完成后版本号怎么走：0.4.1（纯清理）还是 0.5.0（CLIM 行为变化）？~~ 已定：**0.4.1**。

## 9. 结果（完成后填）

- 状态：
- 改动文件：
- 跑过的命令与数字：
- 遗留 / 阻塞：

## 10. P0 盘点与路线决定（2026-11-10）

### 10.1 Cluffer 引用面

| 文件 | 行数 | `eikonal.cluffer` 引用 | 作用 |
| --- | ---: | ---: | --- |
| `toolkits/clim/system/internal-buffer.lisp` | 643 | 162 | 输入编辑的行缓冲、游标、slide、kill ring |
| `toolkits/clim/input-editor/edward.lisp` | 547 | 70 | Edward 命令层 |
| `toolkits/clim/system/cluffer-clim.lisp` | 248 | 28 | Cluffer 行/游标实现（gap buffer） |
| `toolkits/clim/input-editor/editing-stream.lisp` | 850 | 21 | `standard-input-editing-stream` |
| `toolkits/clim/input-editor/gadgets.lisp` | 287 | 12 | text-field / text-editor pane |
| `toolkits/clim/eikonal.clim.core.asd` | — | 1 | `core/streams` 的 `:depends-on` |

消费者只有输入编辑这条链：`cluffer-clim` 只被 `internal-buffer` 用；`internal-buffer`
的符号只被 edward / editing-stream / gadgets 用。silex、examples、tests 不直接用
Cluffer 的类型或函数。

### 10.2 eikonal 的 8 处 `accept`

- `dired-actions.lisp` 6 处：删除确认、立即删除、复制、改名、建目录、打开目录。
- `rich-text/rich-text.lisp` 2 处：属性表编辑（presentation 入口与「光标处」入口）。

它们都在命令体内，按键可到；但本树的迷你缓冲不是 interactor，CLIM `ACCEPT`
在这条路上不可用（`extended-command.lisp` 文件头与 `chat-input.lisp` 的
「唯一一条路」注释都记了实测的 `The function COMMON-LISP:STREAM is undefined`）。
`mode.lisp` 的两个 `define-presentation-method accept` 不是调用点：M-x 的必填参数由
`read-command-arguments` 按呈现类型直接读（`mode` 走 `find-mode`），不经过 CLIM
ACCEPT。

### 10.3 基线

- `ql:quickload "eikonal.clim.core/streams"`：OK。
- `asdf:test-system "eikonal.clim/test"`：2089 checks，2088 pass，1 个已知失败
  `TEXT-SELECTION.SMOKE`（与 README 记的基线一致）。

### 10.4 路线：B（换实现，不整块删）

A 方案不可行：`standard-input-editing-stream` 不只被 eikonal 的旧 accept 调用点用，
CLIM 自己的 `ACCEPT`（`input-editor/accept.lisp`、`commands/processor.lisp`）、
accept-values 对话框（`dialogs/`）和 text-field / text-editor pane
（`input-editor/gadgets.lisp`）都建立在它上面。整块删会删掉仍工作的 CLIM 设施，
不是「只删 Cluffer」。

因此走 B：Edward 命令层、editing-stream、gadgets 原样保留，底层换成树内
`eikonal.clim.line-buffer`——缓冲区是行的向量，行是 gap buffer；保留游标
left/right sticky、slide、行号、以及 editing-stream 需要的 create/modify 时间戳
更新协议。

## 11. P1 结果（2026-11-10）

- `dired-actions.lisp` 的 6 处 `eikonal.clim:accept` 换成
  `read-minibuffer-line (eikonal.clim:frame-standard-input frame) ...`；
  `:default` 保留（空输入取默认值），Escape 仍按取消处理。
- `rich-text.lisp` 的 2 处同样换掉；取消时不再读 `nil`，命令直接返回。
- `mode.lisp` 的两个 presentation `accept` 方法保留：它们不经过本树的命令参数
  读取，也不影响 P2；若 P2 后确认无调用再一并删。
- 门禁：`./dev/check-all.sh --changed` → `=== CHECK-ALL-OK ===`
  （结构 + 编辑器构建、`storage-boundary`、`document-unification`；
  `document-unification` 首次 exit 1，重跑通过）。

## 12. P2 结果（2026-11-10）

- 新增 `eikonal.clim` 的 `toolkits/clim/system/line-buffer.lisp`：缓冲区是行的
  向量，行是 gap buffer；`buffer` / `line` / `cursor`、left/right sticky、slide
  用的比较原语、行号、`items`、`split-line` / `join-line`、以及
  `UPDATE` 的 create/modify/skip 时间戳协议都在树内实现。
- `internal-buffer.lisp`、`edward.lisp`、`editing-stream.lisp`、`gadgets.lisp`
  只做 `eikonal.cluffer:` → `eikonal.clim.line-buffer:` 的机械替换；
  `cluffer-clim.lisp` 删除；`eikonal.clim.core/streams` 的 `:depends-on` 去掉
  `eikonal.cluffer`。
- README 与 `documentation/notes/internal-buffer.org` 去掉 Cluffer 依赖描述。
- 验证：`asdf:test-system "eikonal.clim/test"` → 2089 checks，2088 pass，唯一失败
  仍是已知的 `TEXT-SELECTION.SMOKE`（`DISPATCH-EVENT` 无方法），与改动前基线逐字
  相同；手工冒烟覆盖插入、split/join、删除、slide 取串与 UPDATE 分类。

## 13. P3 结果（2026-11-10）

- `eikonal.clim` 里 `eikonal.cluffer` 引用为 **0**；`eikonal` 的
  `code/`、`dev/` 里 `eikonal.cluffer` 引用也为 **0**（`dev/tools/probe-render.lisp`
  改用 `eikonal.text.editing:insert-item`）。
- 同级 `../cluffer` checkout 已删除。删除前用
  `git bundle create .dsh-scratch/cluffer-e315f1e.bundle --all` 留了 120K 的本地
  备份（未推送仓库，只有 `e315f1e` 一个提交）；确认不再需要后可一并删掉。
- `documentation/status.md`、`MIGRATION.md`、`COMPATIBILITY.md`、`NOTICE` 已从
  「eikonal.clim 依赖 Cluffer」改为「已完全移除」。

## 14. P4 验证（2026-11-10）

- `./dev/check-all.sh --full` → **127/127**，`=== CHECK-ALL-OK ===`（exit 0；
  13:27:21–13:42:50）。含编辑器无窗口构建、`dired`、`extended-command-fallback`
  与全量 127 个审计；`document-unification` 在更早的 `--changed` 里首次 exit 1、
  重跑通过，全量这次一次通过。
- `./dev/check-package-repos.sh` → **exit 0**：markdown 5 个文件、math 6 个脚本 +
  typesetting 639 checks、image / link / smex / eikon 以及 pdf/ebib/latex 的
  脚本全绿；`PACKAGE-API-BOUNDARY-OK`、`PACKAGE-WORKSPACE-OK`、
  `EIKON-CROSS-OK`、`AUTO-LOAD-OK`。
- `asdf:test-system "eikonal.clim/test"`（删除 `../cluffer` 之后重跑）：
  2089 checks，2088 pass，唯一失败仍是已知的 `TEXT-SELECTION.SMOKE`。
- 出口核对：`eikonal.clim` 与 `eikonal` 的 `code/`、`dev/` 里 `eikonal.cluffer`
  引用都是 0；`../cluffer` 不存在；`eikonal.clim.core/streams` 不再声明 Cluffer。

## 15. 收口（2026-11-10）

- 分支已 fast-forward 合并：`eikonal` 与 `eikonal.clim` 的 `cl1-remove-cluffer`
  都进了 `master`。
- 版本定为 **0.4.1**（核心、内置主题、`eikonal.typesetting`、print-items）；
  九个同级包仍是 0.4.0，运行时 API 13 不变。
- `.dsh-scratch/cluffer-e315f1e.bundle` 与临时冒烟脚本已删除。
- `mode.lisp` 的两个 presentation `accept` 方法已删除；`mode` / `minor-mode`
  呈现类型保留，供 M-x 参数读取。
