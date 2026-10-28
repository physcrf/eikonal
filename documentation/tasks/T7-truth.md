# T7 真相统一：命令只走 document 事务（P5）

> 任务号：T7；阶段：P5；依赖：T6；估计：3–4 轮；波次：W5。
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

```sh
grep -rn "edit:\|eikonal\.cluffer:" code/gui/clim-esa/ | grep -v "base/"
```

把命中的编辑入口改成 `session-edit`：`:insert-text` / `:delete-text` /
`:replace-text`，结构操作等 T9/后续定义。文件读写、光标移动（不改内容）除外。

### 2. undo/redo 统一

- 用户可见历史只保留 document 事务（缓冲区后端的事务仍由 `doc` 协议记录）。
- `undo.lisp` 的四个原语钩子退为后端内部回滚；不再产生第二条用户历史。
- `session-edit` 的本地栈只做"本窗格撤自己的编辑"，全局栈仍是 document 的。
- `C-_` / `C-?` 在 text/markdown/eikon 三档行为一致；撤销后光标/选区规范化。

### 3. 注解单向写入

- mode（markdown、eikon、rich-text）通过 `document-add-annotation` 写注解，或直接
  改节点属性；不再直接 `add-decoration` / `clear-decorations`（buffer 后端的
  decoration 由 document 协议内部写）。
- 显示只读 `document-annotations`（T5 已接）。
- 装饰的变更序号仍作为投影缓存键；不改变 T3 的视图接口。

### 4. 能力边界

- 所有编辑入口先 `ensure-document-operation`；拒绝时不留事务、不动光标。
- text-mode 打开含对象/块的文档：显式诊断（只读或提示切 eikon-mode），不静默降级。
- 结构操作（`:wrap-inline`、`:set-heading` 等）在本任务只保证"声明了能力才允许"，
  具体实现按包/模式的现有命令接。

### 5. 审计

- `check-command-layer`：
  - 静态扫描命令层源码，不允许出现 `edit:` / `eikonal.cluffer:` 的写操作调用；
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
