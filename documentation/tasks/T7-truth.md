# T7 真相统一：命令只走 document 事务（P5）

> 任务号：T7；阶段：P5；依赖：T6 + D1；估计：2–3 轮（D1=A 已定）；
> 波次：W6。
> 设计来源：[document-first-plan.md](../document-first-plan.md) §4 P5。
> 目标：命令层不再直接改 Cluffer；undo/redo 统一到 document 事务；注解单向写入。

## 目标

1. 命令层禁止直接 `edit:` / `cluffer:` 调用（加审计扫描，出现即失败）。
2. undo/redo 统一到 document 事务：Cluffer 原语只作后端内部回滚，用户历史只有一份。
3. 装饰（decorations）只作为 buffer 后端的注解存储；显示只读 document 注解。
4. mode 能力检查落到每个编辑入口；被拒绝的操作不产生半截修改。

## 前置条件

- T6 已合入：主编辑区走 surface，命令层已经通过 session 拿文档。
- 读过规划 §2（四条不变量）与 §4 P5。
- **D1 已决策为 A**（见 [D1-line-view.md](D1-line-view.md)）：只读源码视图；
  不要在 T7 里重新讨论 B。

## 代码审查后的实际清单（2026-10-29）

document surface 已经走 `session-edit`；真正直接写 Cluffer 的是下面这些：

| 位置 | 写什么 | 说明 |
| --- | --- | --- |
| `code/gui/clim-esa/base/delete-table.lisp` | `edit:perform`（删 item/region/expression） | **line view 命令表** |
| `code/gui/clim-esa/base/transform-table.lisp` | `edit:perform`（大小写/transpose/表达式） | **line view 命令表** |
| `code/base/mode.lisp`（`mode-indent-line`） | `edit:delete-item-forward` / `insert-items` | line view 缩进 |
| `code/gui/clim-esa/chat/chat-commands.lisp` | `join-line` / `delete-items-at-position` | 旧聊天转录维护；T8 删除，不必迁移 |
| `code/base/document-adapter.lisp` | `document-insert/delete/replace` | buffer 后端实现，保留 |

`insert-table.lisp` 目前只有移动（`edit:perform 'edit:move`），没有写操作。

**决策已移到 D1**（`D1-line-view.md`），已定为 **A（只读源码视图）**，T7 按 A 执行：

- A（已定）：删掉 line-view 命令表（delete/transform/indent），T7 估计 2–3 轮。
- B（不启用，保留备查）：给 buffer 后端补按 `(line, column)` 的 range 操作，4–5 轮。

T7 的「结果」要写明按哪条路径执行、哪些命令表被删/迁移。

## 你拥有的文件（独占，可改）

- `code/base/document-session.lisp`
- `code/base/undo.lisp`
- `code/base/mode.lisp`、`code/base/text-mode.lisp`
- `code/gui/clim-esa/document-editor.lisp`
- `code/gui/clim-esa/chat/chat-input.lisp`（IME/输入路径）
- 命令层文件：`code/gui/clim-esa/*.lisp` 里直接编辑的（`indent-commands.lisp`、
  `comment-commands.lisp`、`isearch.lisp`、`files.lisp`、`kill-ring-view.lisp` 等）
- `dev/audits/check-command-layer.lisp`（新建）、`check-undo.lisp`、`check-modes.lisp`

## 只读（不要改）

- `code/typesetting/`、`cluffer/`、`documentation/`（集成者）
- `code/gui/clim-esa/main-surface.lisp`（T6 已完成）

## 步骤

### 1. 扫描命令层

先做一份**操作级**清单，不要只 grep 符号：`edit:perform` 同时用于 move/copy（非内容写）
和 delete/transpose（内容写）。建议的扫描：

```sh
grep -rnE "edit:(insert|delete|perform|change-case|transpose)|eikonal\.cluffer:(insert|delete|split|join)" \
  code/ --include=*.lisp | grep -v "code/base/undo.lisp" | grep -v "code/base/document-adapter.lisp"
```

然后按操作名分类：

- **内容写**：`insert-items`、`delete`、`change-case`、`transpose`、`edit.exp:*`、
  `join-line`、`delete-items-at-position` → 删或改 `session-edit`。
- **非内容写**：`edit:move`、`edit:copy`、mark/exchange/back-to-indentation → 允许，
  但要在审计里列白名单。
- **后端内部**：`document-adapter.lisp`、`buffer.lisp` 的 `edit:perform :around` → 允许。
- **T8 才删**：`chat-commands.lisp` 的旧转录直写 → T7 审计显式白名单并标到期删除；
  不要把 T7 的“扫描干净”建立在 T8 的代码上。

按上面的清单逐个改：D1=A 时 line-view 表随只读源码视图一起删；D1=B 时改成
`session-edit` 的 `:insert-text` / `:delete-text` / `:replace-text`。`check-command-layer`
要按操作名断言，不能只匹配 `edit:perform`，否则 move/copy/旧聊天会误报。

### 2. undo/redo 统一

- 用户可见历史只保留 document 事务（缓冲区后端的事务仍由 `doc` 协议记录）。
- `undo.lisp` 的四个原语钩子退为后端内部回滚；不再产生第二条用户历史。
- `session-edit` 的本地栈只做"本窗格撤自己的编辑"，全局栈仍是 document 的。
- `C-_` / `C-?` 在 text/markdown/eikon 三档行为一致；撤销后光标/选区规范化。

### 3. 注解单向写入

- mode（markdown、eikon、rich-text）通过 `document-add-annotation` 写注解，或直接
  改节点属性；不再直接 `add-decoration` / `clear-decorations`（buffer 后端的
  decoration 由 document 协议内部写）。
- 显示只读 `document-annotations`（T5b 已接）。
- 装饰的变更序号仍作为投影缓存键；不改变 T3 的视图接口。

### 4. 能力边界

- 所有编辑入口先 `ensure-document-operation`；拒绝时不留事务、不动光标。
- text-mode 打开含对象/块的文档：显式诊断（只读或提示切 eikon-mode），不静默降级。
- 结构操作（`:wrap-inline`、`:set-heading` 等）在本任务只保证"声明了能力才允许"，
  具体实现按包/模式的现有命令接。

### 5. 审计

- `check-command-layer`：
  - 静态扫描命令层源码，按操作名禁止内容写；move/copy/后端内部与 T8 暂存项显式
    白名单（白名单带到期任务）；
  - 运行时：被 mode 拒绝的操作抛 `document-operation-not-allowed`，document 内容与
    事务栈不变；
  - `session-edit` 之外没有第二条写路径（用包装函数计数）。
- `check-undo`：三档 mode 的撤销/重做、跨窗格本地栈保护、redo 栈清空规则。
- `check-modes` / `check-text-mode` / `check-eikon-mode` 不回归。

## 验收

```sh
python3 tools/check-style.py --tracked
EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t7 make check

cd dev/audits
sbcl --non-interactive --load check-command-layer.lisp
sbcl --non-interactive --load check-undo.lisp
sbcl --non-interactive --load check-modes.lisp
sbcl --non-interactive --load check-text-mode.lisp

EIKONAL_FASL_DIR=/tmp/eikonal-fasl-t7 make audit
```

退出条件：命令层扫描干净；三档 mode 的打开/编辑/保存/重开与 undo/redo 全过；
`make audit` 全绿；被拒绝的操作不产生半截事务。

## 交付物

- 命令层迁移、undo 统一、注解单向写入、能力检查；
- 新增/扩展审计；
- 本文件「结果」（含未迁移的命令清单与原因，若有）。

## 已知坑

- 有些命令（缩进、注释、大小写）一次改多行；要么用一次 `session-edit` 的 range 操作，
  要么拆成多个事务，不能绕过 session 直接改 Cluffer。
- 缓冲区后端的 undo 记录与 document 事务不要同时入用户历史；先确认 `C-_` 只走一条。
- Markdown 的结构命令目前改源码 span；确保它经由 `session-edit`，并在源码未变区域
  逐字保留。
- 聊天输入框是 text-pane 的 IME 路径，不是 document 正文；只改"提交字符进正文"的
  那一步，不要把它整体迁成 surface。

## 结果

> 完成后由本窗口填写：迁移的命令、undo 行为、审计结果、遗留命令与原因、给 T8 的
> 删除清单确认。

## 结果（2026-10-31 完成，T8 白名单除外）

### 已完成

- 扩展 `check-command-layer`：按**操作名**扫描命令层内容写，而不是只匹配
  `edit:perform`；move/copy 不误报。
- 当前白名单 3 项：
  - T8：`chat-commands.lisp`；
  - 后端内部：`undo.lisp`、`document-adapter.lisp`。
- 静态断言：白名单外的新直写立即失败；白名单清单数量固定，迁移时同步收缩。
- 运行时：只读 session 拒绝 `session-edit`，document 不变。
- `check-command-layer` 37 项、0 失败，已是 `--full` 成员。

### 已完成（本轮）

- 删除 `transform-table.lisp` 与 `indent-commands.lisp`；
- 删除 `mode-indent-line` 的 Cluffer 直写默认实现（保留泛型扩展点）；
- `delete-table` 的 DELETE 全部走 `delete-document-range`，去掉表达式直写回退；
- 白名单 6 → 3；`check-command-layer` 37、`check-modes` 60、`check-kill-ring` 76 全过。

### undo / 注解

- `check-undo` 63 项、0 失败：text/markdown/eikon 三档撤销/重做、跨窗格本地栈；
- 注解写入：`add-decoration` 仍是 buffer 后端的注解存储（rich-text 对象插入、
  isearch transient、package-menu 渲染走这里）；显示只读 document 注解（T5b），
  不再有第二套显示注解。
- 唯一剩余白名单是 T8 要删的 `chat-commands.lisp` 旧聊天窗格直写。

### 未完成（T8）

- 旧聊天窗格删除后，白名单缩到 2 项（undo/document-adapter 后端内部）。
- mode 能力边界逐入口检查作为 T8 删除前的回归审计，不新增功能。

### 提交

- `78b5916` 删除 transform 表与缩进直写命令；
- `e42a8e4` 大小写变换保留 document 写路径（`case-edit.lisp`）；
- `f5383f5` DELETE 全部走 document 区间。
