# CP2b · 结构化文本折叠（heading / list-item）

> 状态：**completed**，2026-11-23 归档。接续
> [CP2](../archive/2026-11-CP2-structured-text.md) §5.3 的 P3。
> 
> 折叠是 **view state**，不是 document：不写节点、不进 undo、不改变序列化。
> 折叠只决定 layout 跳过哪些顶层节点；同一份 document 的两个窗格可有不同折叠状态。

## 1. 目标

1. **状态**：每个 session 的 view-state 里一个 `eikonal.fold:fold-state`（key 用块
   身份/`:block-id`）；默认全展开，切换只改这个状态。
2. **范围**：
   - 折叠 heading：隐藏它之后直到下一个 `level <= 当前` 的 heading 之前的顶层节点
     （正文段落、空行、列表、代码、表格都算正文）。
   - 折叠 list-item：隐藏后续嵌套项（`:indent > 当前`）及其续行，直到下一个
     `indent <= 当前` 的 list-item 或非 list 块。
   - 多个折叠取并集；隐藏节点仍留在 document 里，位置/序列化不变。
3. **layout**：`typeset-document` 接受 `hidden-node-p` + `hidden-key`；被隐藏的顶层
   段落不产生 line-box，`hidden-key` 进版面缓存键；切折叠只重排、不改 document。
4. **光标**：光标移进隐藏区域时自动展开覆盖它的折叠，光标不消失；折叠命令先把光标
   停在块上。
5. **键/命令**：`C-c TAB` 切换光标所在 heading/list-item 的折叠；
   `M-x block-toggle-fold`（收块参数，M-x/translator 可用）、`block-fold-all` /
   `block-unfold-all`。折叠块右侧画 `…` 提示。
6. **审计**：`check-block-fold` 覆盖 heading/list 隐藏范围、toggle、layout 行数、
   文档字节不变、光标自动展开；真实窗口截图。

## 2. 不做

- 不改 document 模型、不加节点属性、不做持久化折叠状态。
- 不做代码块/引用/表格的 fold（后续），不做折叠动画。
- 不改现有 Tab 表格导航；折叠用 `C-c TAB`。

## 3. 文件所有权

- 新建：`code/gui/clim-esa/base/block-fold.lisp`（纯逻辑，editor.base）、
  `code/gui/clim-esa/document-block-fold.lisp`（命令/键/指示）、
  `dev/audits/check-block-fold.lisp`。
- 修改：`base/eikonal.editor.base.asd`（依赖 `eikonal.fold`、加载顺序）、
  `document-surface-layout.lisp`（hidden 参数/缓存槽）、`document-surface.lisp`
  （layout-hidden-key 槽）、`document-surface-caret.lisp`（自动展开）、
  `base/typeset-paint.lisp` 或 `document-surface-paint.lisp`（指示）、
  `eikonal.editor.asd`。
- 文档：本文件、`tasks/README.md`、`documentation/README.md`；收口时归档。

## 4. 结果

（2026-11-23。）

### 4.1 落地

- **纯逻辑** `code/gui/clim-esa/base/block-fold.lisp`：折叠状态放
  `view-state` 的 `:block-fold` 包私有状态（`eikonal.fold:fold-state`，默认全展开）；
  key 优先 `:block-id`，否则块对象本身。`block-fold-ranges` 计算 heading/list-item
  隐藏区间，`block-fold-hidden-nodes` 给出 EQ 隐藏表和版面缓存指纹。
- **layout**：`typeset-document` 的签名**不变**；隐藏谓词与指纹用
  `*TYPESET-HIDDEN-NODE-P*` / `*TYPESET-HIDDEN-KEY*` 动态绑定，`%typeset-document`
  在分段后过滤隐藏段落，`hidden-key` 进版面缓存键。编辑器在
  `document-surface-layout` 里绑定；`layout-hidden-key` 进 pane 槽与失效路径。
- **光标**：`document-surface-set-caret` 调 `block-fold-unfold-position`，光标落进
  隐藏区时先展开覆盖折叠并让版面失效，不会画到不存在的行。
- **命令/键**：`block-toggle-fold`（M-x 收 block 参数）、`block-fold-all` /
  `block-unfold-all`、`C-c TAB` 在光标块上切换；Tab 仍归表格换格。
- **提示**：`document-surface-display` 在折叠块右侧画 `…`，只读上一帧段缓存，
  不重排/不记录。
- **修复**：`C-c TAB` 的键序列必须写成 `((#\c :control) (#\Tab))`；写成
  `((#\c :control) #\Tab)` 会让 CLIM 把 `(#\c :control)` 当 key-or-name，命令表
  加载时报错并连带 eikon 包加载失败。

### 4.2 验证

- `make check`：`CHECK-ALL-OK`；`./dev/check-all.sh --full`：8/8，`CHECK-ALL-OK`。
- `check-block-fold`：12/12，`@@@ BLOCK-FOLD-OK`：
  heading 折叠隐藏 body/子标题直到下一个同级标题；list-item 折叠隐藏嵌套项；
  layout 行数 9→6；折叠不改变 Markdown 字节；光标移进隐藏区自动展开；
  fold-all/unfold-all 正常。
- `check-presentation` 48/48、`check-structured-presentation` 31/31 继续绿。
- 真实窗口（Markdown 文档）：`C-c TAB` 折叠 `# One` 后只剩 `One …`，正文/子标题
  全部收起；list-item 折叠只收起嵌套项、保留 sibling；光标移到隐藏正文时自动展开；
  M-x `block-toggle-fold` + 键盘路径 0 生效；截图确认 `…` 标记与“标题 已折叠”消息。

### 4.3 遗留

- 折叠只支持 heading / list-item；code/quote/table 的 fold 未做。
- 折叠状态不持久化，切换 session/重开窗口默认全展开（符合本任务边界）。
- `check-block-fold` 按现行政策手动跑，未进 8 条核心名单。
