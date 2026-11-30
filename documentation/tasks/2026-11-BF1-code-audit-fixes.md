# BF1 · 代码审计发现的四个 bug

> 状态：completed（2026-11-30 开窗并完成）。
> 来源：用户要求“审查代码 bug”；重点看最近 LR 系列与布局/缩进/行索引改动。

## 1. 已复现并修复

### BF1.1 `MODE-INDENT-LINE` 的 stale TEXT 会删掉正文

- 现象：对 `"  (bar))"` 调 `M-x lisp-indent-line`（或直接
  `base:mode-indent-line`）后，循环用删除前捕获的 `TEXT` 继续判断行首空白；
  每删一个空格，`TEXT` 仍指向旧位置，于是把 `(` 也当空白继续删，最终在
  行尾报 `DOCUMENT-CURSOR-BOUNDARY-ERROR`，正文被破坏。
- 修复：先算一次 `LEADING`（首个非空白列），再 `loop repeat LEADING` 删除；
  不再在循环里读旧 `TEXT`。`code/lisp-mode/indent.lisp`。
- 验证：`"(defun foo ()\n  (bar)\n)"` 行 1 indent=2、行 2 indent=0，正文正确；
  之前会报 boundary error。

### BF1.2 缩进扫描器把块注释/字符字面量里的括号当语法

- 现象：`#| ( |#` 或 `#\(` 会被计入括号栈；例如
  `"(defun foo ()\n  #| (\n  |#\n  (bar))"` 的 `(bar))` 缩进算成 6（修复后 1，
  因为上一行是注释而不是 DEF；至少不再把注释里的 `(` 算进去）。
- 修复：`%scan-line-parens` 改为跨行状态：`in-string`、`block-depth`（支持嵌套
  `#|`/`|#`）、字符字面量 `#\X` 一次跳过 3 个字符。`code/lisp-mode/indent.lisp`。
- 验证：`#\(` → stack NIL；`#\)` → 不 pop；`#| ( ` → block-depth=1；
  `" ( ` → in-string=T；`; ( ` → 无效果。

### BF1.3 `DOCUMENT-POSITION-FROM-PATH` 拒绝空块的内部位置

- 现象：`(make-block :paragraph '())` 的 `#(0 0)` 是“空块末尾的缝隙”，旧检查用
  `(node-children node)` 为空来判断叶子，于是把空块也当叶子拒绝，抛
  `DOCUMENT-BOUNDARY-ERROR`。
- 修复：判据改成 `(not (typep node 'block))`：块即使没有孩子也是容器；文本 run /
  行内对象才是叶子。`code/document/protocol-document.lisp`。
- 验证：空块 `#(0 0)` 返回 position `0:0`；文本 run 上的 `#(0 0)` 仍报边界错误。

### BF1.4 `DOCUMENT-SWAP-NODE` 不失效行索引

- 现象：`document-swap-node` 直接 `%simple-splice-at`，绕过
  `DOCUMENT-INSERT/-DELETE/-REPLACE` 的 `:after`。对 text-buffer 做
  `"a\nb"` 把第 1 个节点（line-break）换成 text-run 后，节点数从 3 变 2，
  但 `TEXT-DOCUMENT-LINE-COUNT` 仍答 2（实际应为 1）。
- 修复：给 `document-swap-node` 加 text-document 的 `:after`，调用
  `%INVALIDATE-LINE-INDEX`。`code/buffer/storage/text-document-edit.lisp`。
- 验证：同样 swap 后 `TEXT-DOCUMENT-LINE-COUNT` = 1，text=`"aXb"`。

## 2. 未修复的低风险项（已记录，不声称是 bug）

- `%scan-line-parens` 的 `escaped` 每行重置：字符串行末以 `\` 结尾时，下一行首字符
  的转义状态会丢；极少见，未复现。
- 事务 rollback 恢复 text-buffer 的 decorations 时不 `note-decoration-change`；
  错误路径之后若没有下一次重画，decoration 变更序号可能滞后。
- tree-document 的 rollback 不恢复 `%dirty-roots` / saved-* 状态；现有 rollback 也
  没恢复，属既有边界。

## 3. 验证

- `eikonal.document/tests`：28/28（新增 empty-block/leaf path 回归）。
- 加载 `eikonal.lisp-mode` / `eikonal.buffer-storage`：无编译错误。
- `EIKONAL_RUN=0 ./run.sh`：见提交记录（own compile 警告不在本次文件）。
