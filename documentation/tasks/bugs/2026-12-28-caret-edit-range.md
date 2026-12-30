# 2026-12-28 光标跳转、跨块/边界编辑删除失败

- 状态：verified（离屏模型/命令/光标探针已过；真实窗口按键手试待作者重启确认）
- 用户报告：「eikonal 光标的跳转，光标所在位置的编辑和删除仍然有不少 bug。经常乱跳，删除也有删不了或者跳着删的情况。审查一下是否有底层设计问题。」
- 目标运行态：主编辑区，.eikon tree 文档，含标题/段落块和行内公式
- 目标身份：本轮为源码级审查 + 离屏探针，未取得活窗 image id

## 假设

| # | 假设 | 验证 | 结果 | 下一步 |
| - | --- | --- | --- | --- |
| 1 | 块内合法端点（行内对象/换行前）被 tree 旧规则拒绝 | 范围 `#(0 0):6 → #(0 1):0`；document 层可删，tree 会话报「跨行编辑的端点必须落在文字上」 | 成立 | 同一容器范围统一交 document 层 |
| 2 | 跨块选区没有删除计划 | 两个 paragraph 块，选区 `#(0 0):2 → #(1 0):2`，报「跨块编辑未支持」 | 成立 | 新增跨容器范围删除计划 |
| 3 | 块边界既是上一行行尾又是下一块开头，导航/编辑写法不同 | 版面第 0 行尾是 `#(1):0`；旧 SET-CARET 无条件折成标题首叶；End/C-e 会跳进下一块 | 成立 | 版面折叠 + 结构规则共用；行尾保留块前缝隙 |
| 4 | 顶层删除后没有标题被删时，标题级别仍被改 | `(loop minimize)` 空列表返回 0，后面标题被误降级 | 成立 | 空列表返回 NIL |
| 5 | 编辑/撤销/结构命令直接写 cursor，呈现侧 side/goal/prefix 残留 | 代码路径审查；编辑收尾只清 mark | 成立 | 共用 `DOCUMENT-SURFACE-CLEAR-CARET-PRESENTATION` |
| 6 | 超宽文字盒按字符拆开时把每行的 `START/OFFSET` 重新从 0 开始 | 题注 "Tab caption" 折行后第二行 `capti` 的盒 start 从 4 变 0，C-a 落不到题注前缀 | 成立 | 拆盒时把原 `TEXT-BOX-START` 加回每片 |
| 7 | 嵌套端点的跨容器 `:REPLACE-TEXT` 仍只走 tree 块编辑 | 两段顶层段落替换报「跨块编辑未支持」 | 成立 | 复用删除范围计划，再在结果位置插入 |
| 8 | Math 结构编辑在 live view-state 上直接写 caret，绕开 session 通知 | 公式 focused/insert/exit/delete 路径直接 `SETF VIEW-STATE-CARET`；editor API 未导出 `SESSION-SET-CARET` | 成立 | 导出 SESSION-SET-CARET；math 在 live view-state 走它，detached/headless 才直写 |

## 现场

  - 跨块删除：`dev/probes/check-cross-block-delete.lisp` → 25/25。
  - 同容器文字到行内对象前删除；
  - 同类段落合并（含空块、块尾/块首端点、注解搬迁、一次撤销）；
  - 标题/段落不同类保留边界；删除普通块不改变后面标题级别；
  - `DOCUMENT-BLOCK-MERGE-BOUNDARY-RANGE` 反向/正向边界。
  - 表格/嵌套列表项的首尾残余：逐层同容器删除，表格尾隙与单元格尾隙
    不再被当成「删除从 offset 0 开始」。
  - 同一个列表项内（外层文字 → 内嵌段落）跨子容器：按最深公共块容器删中间
    孩子，并验证光标停在块边界、不钻进嵌套块。
    直接孩子/内嵌块、内嵌块/直接孩子、两个内嵌块之间（带中间整块）均有回归。
- 光标边界：`dev/probes/check-block-gap-caret.lisp` → 8/8。
  - 块前行尾 End/C-e 不跳；删除留下的块边界光标仍留在行尾；
  - 显式 `:LINE-BREAK` 后的块路径仍折进块内第一行。
  - `SESSION-SET-CARET` 也清窗格呈现状态。
- 命令层：`dev/probes/check-block-boundary-commands.lisp` → 4/4。
  - 段落块边界 Backspace/Delete 真正合并；
  - 标题/段落边界退格不删字符、只左移。
- 前缀光标：`dev/probes/check-prefix-cursor-parity.lisp` → 14/14；
  题注折行续行的位置恢复后，C-a 停到题注编号最左字符，编号区不可编辑。
- 题注 GUI：`dev/probes/check-eikon-captions-gui.lisp` → 6/6。
- 跨块替换：`dev/probes/check-cross-block-replace.lisp` → 5/5。
- Math 光标：`check-formula-caret-selection` 24/24、`check-formula-structure`
  78/78、`check-formula-undo` 15/15、`check-commit-atomicity` 15/15、
  `check-formula-cell-delete` 12/12、`check-formula-char-range-edit` 8/8。
  `check-formula-input` 的符号映射失败、`check-formula-navigable` 还期望旧的
  `(:token :subexpression)`（实现已带 `:script`）与本轮光标入口无关。
- 外部重读：`dev/probes/check-external-page-reload-caret.lisp` → 6/6；
  外部改写后自动重读，caret 仍在第 4 个节点、滚动保持 120。
- 回归：`make test-fast` 539/539；`make test` 388/388、
  `check-caret-escape` 3/3、`check-caret-spelling` 6/6、
  `check-kill-boundary-caret` 4/4、`check-word-kill-inline-object` 4/4、
  `check-backspace-heading-start` 6/6、`check-line-start-prefix` 11/11；
  `check-table-cell-up-down` 14/14、`check-table-cell-tab` 9/9、
  `check-focus-table` 25/25、`check-table-grid` 9/9；
  `make typesetting-test` 6465/6465。

## 结论

- 根因：
  1. 编辑层只有「同一容器」范围，而命令/选区自然产生跨容器范围；tree 层还留了第二套
     更严格的 `%TREE-BLOCK-EDIT-SPAN` 端点规则。
  2. 块前缝隙同时承担上一行行尾/下一块行首；旧 SET-CARET 无条件折块路径，删除路径
     又不经它写位置，导航/编辑两种状态不一致。
  3. 标题升级函数的空 `loop minimize` 返回 0，是独立的底层哨兵错误。
  4. `%SPLIT-WIDE-TEXT-BOX` 按字符切超宽文字盒时，把每行切片重新从 0 计
     `START/END`，于是窄列/带前缀题注的续行位置错位，鼠标/C-a/编辑落点都偏。
- 改法：
  - `code/base/document-session-tree.lisp`：同容器（含 offset）删除交 document 层；
    跨容器删除交范围计划；表格编辑端点的单元格尾隙按内容末尾解释，起始光标按
    重建后的起点格回报；跨容器 `:REPLACE-TEXT` 复用删除计划后再插入；标题级别
    空列表返回 NIL。
  - `code/base/document-session-range.lisp`（新）：整块删除、首尾残余、同类
    `:PARAGRAPH` / `:LIST-ITEM` 合并、注解重映射、块边界合并范围；首尾残余按
    「每层只删同容器孩子」递归收口，表格/嵌套列表项不再被扁平块限制卡住；
    同一顶层块内跨子容器也按最深公共块容器删中间孩子。
  - `code/gui/clim-esa/document-surface-caret.lisp` + `code/typesetting/content-lines.lisp`：
    `LAYOUT-FOLD-BLOCK-GAP` 统一块前缝隙折叠（同一显示行、显式换行/文档起点才折），
    呈现状态由 `DOCUMENT-SURFACE-CLEAR-CARET-PRESENTATION` 统一清理。
  - `code/base/document-session-edit.lisp`：新增 `SESSION-CARET-CHANGED` 通知，
    `SESSION-SET-CARET` 写入后让显示侧窗格清呈现状态（编辑/撤销/结构命令仍由各自
    收尾清理，避免每个按键都遍历窗格树）；
    `DOCUMENT-BLOCK-START-POSITION` 让 EIKON 标题/章节/锚点/引用跳转仍落到块内首叶，
    同时 `DOCUMENT-VIEW-PANES` 现在也会遍历 document-editor 的顶层 vrack。
  - `document-editor-commands.lisp`：Backspace/Delete 在可合并块边界调用范围计划；
    编辑/撤销/重做清理呈现状态。
  - `code/typesetting/engine-lines.lisp`：超宽文字盒切片保留原 `TEXT-BOX-START`，
     续行不再从 offset 0 重算；`code/typesetting/test/line-break.lisp` 增加覆盖。
  - `code/api/editor/packages.lisp`：`EIKONAL.EDITOR.API` 导出
    `SESSION-SET-CARET`；`code/math/formula.lisp` 新增 `%WRITE-VIEW-CARET`，
    公式 focus/insert/exit/delete 和 focus 导航在 live view-state 上走 session
    光标入口，headless/detached view-state 保持直接写。
- 未做：真实窗口（L3）冷启动按键目视。
- 2026-12-28：IO1 已实现并验证同容器、同块跨子容器、跨块的 internal 端点删除/
  替换（document 层与 tree 共用 staging；同对象闭合范围仍 fail-closed）；详见
  [IO1 行内对象内部端点的裁剪协议](../IO1-inline-object-internal-trim.md) §11。
