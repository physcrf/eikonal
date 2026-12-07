# TR1 · 工作台端到端轨迹（design）

> 状态：**completed**（2026-12-08：轨迹一 12/0、轨迹二 5/0、轨迹三 11/0
> 全部落地）。来源：2026-12-07 的 Lisp 视角复审
> （现有 3 条 trajectory 不覆盖最危险的写路径）。
> 相关：`dev/traces/run.lisp`（S0，GUI 轨迹）、`dev/repro/scenario.lisp`（LD1，
> headless 场景）、[../debugging.md](../debugging.md)、[../no-gates.md](../no-gates.md)。
> 轨迹是**手动探针**，不是门禁。

## 0. 问题

现有可重放轨迹只有三条（`dev/traces/2026-12-06-{block-caret,chats-heading,dired-cursor}.sexp`），
覆盖光标、聊天标题、dired；它们不回答三个最危险的问题：

1. **源码编辑回路**：`lisp-source replace-form` → `lisp-load` → `lisp-eval` → undo
   之后，源码、image、document 三者是否一致？
2. **块内注解往返**：在 blockquote/table-cell 里加粗 → 保存 → 重开，格式与位置是否
   还在？（依赖 DP1 的结论。）
3. **agent 工具改 buffer**：一次工具调用改页面 → undo → 是否回到原状？
   工具结果里的 revision/undo 归属是否对？

这三条都是“结构改动之后最容易悄悄坏”的路径，而单测只覆盖 document 纯层。

## 1. 现状证据（2026-12-07 读码）

| 观测 | 位置 | 结论 |
| :--- | :--- | :--- |
| 轨迹 runner 已有 `:goto/:key/:command/:call/:assert-*` | `dev/traces/run.lisp` | 可扩展，不用新框架 |
| 轨迹用 offscreen frame + `EXECUTE-FRAME-COMMAND` | 同上 | 走真实命令分发，不是直调 helper |
| 场景 DSL 有 `insert/delete/undo/redo/goto/call-command` | `dev/repro/scenario.lisp` | headless 场景可复用 |
| 源码工具已有 replace-form/load/eval | `code/gui/clim-esa/platform-write.lisp`、`eval.lisp` | 可直接调函数，不必过 agent |
| `make smoke` 只覆盖开/编辑/撤销/存盘 | `Makefile` | 不覆盖源码回路与块注解 |

## 2. 目标与非目标

### 目标

- **G1 三条可重放轨迹**：源码回路、块内注解往返、工具改 buffer + undo；每条记录
  初始状态、步骤、期望、实际与第一处差异。
- **G2 复用现有 runner**：优先给 `dev/traces/run.lisp` 加 `:replace-form` /
  `:load` / `:eval` / `:save` / `:reopen` 步骤；不适合 GUI 的用
  `dev/repro/` 的 headless 场景。
- **G3 失败可读**：失败时打印 `@@@ 失败 [file] check expected/actual`，与现有轨迹
  一致；不靠 sleep 猜时序。
- **G4 不进门禁**：轨迹是手动探针；`make smoke` / `make test` 不变。

### 非目标

- 不做完整 agent 评测（AE1 已有 tool-level suite）、不接真模型。
- 不替代 `make smoke`、`make test`、真窗口试用。
- 不新增 CI/门禁/覆盖率目标。
- 不覆盖所有 UI 路径；只覆盖三条最危险的写路径。

## 3. 设计

### 3.1 轨迹一：源码回路（headless 优先）

```
setup: 临时目录 + 一个最小 .lisp 文件（两个顶层 form）
step: lisp-source replace-form（改第二个 form，dry-run 先看）
step: lisp-load load-file
step: lisp-eval（读回函数定义）
step: lisp-source replace-form（改成会报错的 form）→ 期望失败且源码未半改
step: undo
assert: 源码文本 = 原文件；image 里的定义 = 原定义；document 无未保存改动
```

判据：每一步都有 revision/definition 的可观察值；失败时能看出是「源码没落盘」
「image 没换」「document 没同步」中的哪一个。

### 3.2 轨迹二：块内注解往返（依赖 DP1）

```
setup: 一个 markdown document 模式页面，含 blockquote + 两段文字
step: 选中跨 run 的一段 → 加粗
step: 保存
step: 重新打开
assert: 文本不变；粗体范围不变；块结构不变
step: undo → 保存 → 重开
assert: 回到原状
```

如果 DP1.0 结论是「块内注解不需要」，这条改为「单 run 内加粗往返」，仍然保留，
因为它是 `.md` document 模式的基本回路。

### 3.3 轨迹三：工具改 buffer + undo

```
setup: 打开一个 buffer，记录 revision/undo depth
step: 调一次工具函数（或 execute-command）改一行
assert: revision +1；undo depth +1；工具结果带 revision
step: undo
assert: 文本回到原状；revision 前进；undo depth 回到 0
step: 再调一次工具，让其失败（只读/冲突），断言错误条件与 restart
```

判据：工具结果里的 revision 与 document 实际 revision 一致；undo 归属正确
（session-owner）；失败时条件类型可读。

### 3.4 运行方式

```sh
# GUI 轨迹（offscreen，已有 runner）
EIKONAL_TRACE=dev/traces/2026-12-08-source-loop.sexp \
  sbcl --non-interactive --load dev/traces/run.lisp

# headless 场景
sbcl --non-interactive --load dev/repro/run.lisp -- 2026-12-08-source-loop.lisp
```

不新增 `make` 目标；如果作者要一条命令，可加 `make traces`（手动探针，不改
`make test`）。

## 4. 切片

| 切片 | 内容 | 规模 | 判据 |
| :--- | :--- | :--- | :--- |
| TR1.1 | 源码回路（headless 场景） | 1 窗 | 改/载/求值/undo 四步都可观察；失败能定位到源/像/document |
| TR1.2 | 块内注解往返（GUI 轨迹；DP1 后） | 1 窗 | 保存/重开文本与粗体范围不变；undo 恢复 |
| TR1.3 | 工具改 buffer + undo（GUI 轨迹） | 0.5–1 窗 | revision/undo depth 与结果一致 |
| TR1.4 | 文档：`debugging.md` 加一节「三条轨迹」；可选 `make traces` | 0.5 窗 | 文档能照跑；不新增门禁 |

## 5. 拥有文件

- `dev/traces/run.lisp`（新步骤）
- `dev/traces/2026-12-08-*.sexp`（新）
- `dev/repro/2026-12-08-*.lisp`（新，headless）
- `dev/repro/run.lisp`（只在需要新 step 时）
- `documentation/debugging.md`
- `Makefile`（只在加 `make traces` 时）

## 6. 验收

- 三条轨迹在当前 HEAD 上通过；把其中一步故意改错（例如 replace-form 的 form
  边界偏一格），失败信息能指出「源码 / image / document」中的哪一侧。
- 轨迹不依赖网络、真模型、时钟；临时目录用 `EIKONAL_STATE_DIR` 隔离。
- 失败不吞：打印 expected/actual 与第一处差异。

## 7. 风险与回退

| 风险 | 回退 |
| :--- | :--- |
| 源码工具需要写闸/审批，headless 下不可用 | 直接调 `lisp-source-replace-form` 函数并显式传 `:dry-run`，不过 agent 审批层 |
| 轨迹依赖 GUI 焦点/时序，易 flaky | 用 `wait-until`/`settle`，不 sleep 猜；GUI 只做一条（块注解） |
| `.md` 保存依赖包/mode 加载 | 轨迹显式 `ql:quickload` 包，缺包就 skip 并打印原因，不静默绿 |
| 轨迹变成门禁 | 只放 `dev/`，不进 `make test`；文档写明手动 |

## 8. 结果

（未开工。）

## 5. 实施记录（2026-12-08）

### 轨迹二切片：块内跨 run 注解 → 保存 → 重开

`dev/probes/tr1-block-annotation-roundtrip.lisp`（手动探针，**5/0**）：

1. 建一个 `.eikon` 文档：blockquote 下两个 text-run（"ab" + "cd"）；
2. 加一条跨 run 注解，起点 `#(0 0)` 偏移 0、终点 `#(0 1)` 偏移 2，属性
   `:text-style :strong`（嵌套 path，DP1.1 的边界）；
3. 存盘 → `eikon-document-load` 重开：文本、块 kind/子节点数、注解两端与属性
   逐项相等；
4. `document-clear-annotations` → 再存 → 再开：文本与块结构不变、注解为零。

这条轨迹同时覆盖 PF2 的注解格式与 DP1 的嵌套 path；失败时 `@@@ 失败` 打出第一
处差异。

### 轨迹一：源码回路（`dev/probes/tr1-source-loop.lisp`，12/0）

offscreen frame + 临时 `.lisp` 文件（两个顶层 form）：

1. `lisp-source-outline` 找到第二个 form 与 revision；
2. `replace-form :dry-run t` 给出旧/新文本预览，不动文件；
3. 实际 `replace-form :save t :load t`：`:status :ok`、`:saved` 真、文件已是新
   form；在探针镜像里 `load` 后函数返回 3；
4. `document-undo` 后缓冲区回到原文本；保存 + 重新 load 后文件与 image 定义都
   回到 2；
5. 把 form 换成不可读的 `(defun broken`：条件被拒、源码逐字节不变。

### 轨迹三：工具改 buffer + undo（`dev/probes/tr1-tool-edit-undo.lisp`，11/0）

offscreen frame + `EIKONAL.CHAT:EDITOR-EDIT`（模型 `editor-edit` 工具背后的同一
入口）：

1. 安装 frame 的编辑器桥（直接 `make-editor-frame` 不会走 EIKONAL 启动函数），
   确认桥带 `EDIT` 能力；
2. 一次 `:replace_text`：正文改为 `hello module`，结果 `:revision-after = before+1`、
   `:undo-count = 1`，`document-undo-depth` +1；
3. 用**陈旧 revision** 再调：`DOCUMENT_CHANGED`，正文不变；
4. 一次 `document-undo` 回到 `hello world`。

### 轨迹一、二的记录

轨迹一 12/0（源码回路）、轨迹二 5/0（块内跨 run 注解存盘/重开），见
`dev/probes/tr1-source-loop.lisp`、`dev/probes/tr1-block-annotation-roundtrip.lisp`。

### 未做（不阻塞本条验收）

- `dev/traces/run.lisp` 的 `:save`/`:reopen`/`:tool` 步骤：三条轨迹都先用独立
  headless 探针（G2 允许「不适合 GUI 的用 headless」），没有改 GUI runner。
