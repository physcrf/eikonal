# CM2 · 光标模型续：position/point 投影 + 公式命令协议（completed）

> 状态：**completed**（2026-12-08 开并完成 CM2.0–CM2.2；surface 直写 11 → 0，
> 公式 C-k / 段落协议落地，见 §4/§5）。
> 来源：2026-12-08 光标/移动统一复查（CM1 后续）。CM1 已把方向键、C-a/C-e、
> 词/段、表格、公式方向键、点击、拖选、翻页、跳转收进
> `DOCUMENT-SURFACE-APPLY-CARET`；本轮又把 pane 的 `CARET-AFFINITY` +
> `CARET-GOAL` 合成 `CARET-PRESENTATION`，并修了 path 软换行、表格行导航、
> 公式 C-a/C-e/Home/End、M-left 包查找、拖选/对象选中、eval API 未绑定、
> surface 打字撤销合并等。剩下的两件是**存储模型**和**公式命令覆盖**。
> 相关：[README.md](README.md)、[../interaction-state.md](../interaction-state.md)、
> [../document-contract.md](../document-contract.md)、
> [../document-model.md](../document-model.md)、
> [../extension-protocol.md](../extension-protocol.md)、
> [CM1 归档](../archive/2026-12-archive-batch4.tar.gz)（包内 `2026-12-CM1-*.md`）。

**一句话**：光标的位置真相仍是 session 的 `view-state-caret`，buffer 的
`document point` 是它的投影；这份任务把投影的写入口收干净（不再有 GUI 直接
写 point），并把公式里剩下的 C-k / 段落类命令补进 `INLINE-OBJECT-*` 协议，
让“对象先吃键”覆盖所有光标移动/删除命令。

---

## 0. 现状与证据

### 0.1 位置：一个真相 + 一个投影

- 真相：`base:view-state-caret`（tree/read-only 也只有它）。
- 投影：buffer backend 的 `edit:point`（`document-cursor`，行/列）；
  `%SESSION-SYNC-BUFFER-POINT` 在每次 `%SESSION-NOTE-CARET` 时把它挪到同一
  行/列（[document-session-edit.lisp](../../code/base/document-session-edit.lisp)）。
- GUI 的 `DOCUMENT-SURFACE-SET-CARET` 调 `%SESSION-SYNC-BUFFER-POINT`；
  非 GUI 路径（undo/redo、session 切换、编辑提交）走
  `%SESSION-NOTE-CARET`。
- 这条投影是**必要**的：line view、补全、isearch、模式行仍读 `edit:point`，
  不能直接删。但它不是第二份内容真相，只是“活动 session 的 cursor 投影”。

已收口（2026-12-08）：
- `DOCUMENT-SURFACE-APPLY-CARET` 是导航写入点，支持
  `:REFRESH :INCREMENTAL/:FULL/:NONE`、`:ENSURE`、`:SCROLLED`；
- 点击/拖选/对象选中/翻页/跳转/Home/End 都走它；
- pane 的侧 + goal column 合成 `CARET-PRESENTATION`；
- `SET-CARET` 一处清侧与 goal。

仍未收：
- GUI 里仍有直接 `edit:move-cursor-to-line` / `setf edit:mark` 的路径
  （word-motion、completion、isearch、help、line view）；其中一部分是 line view
  专用，一部分在 surface 上下文里应该经 `SESSION-SET-CARET`。
- 没有自动断言“caret 行 == point 行”（`interaction-state.md` §3 提到开发构建
  断言，但当前不是常跑探针）。

### 0.2 公式命令覆盖

已由 math 实现/本轮补齐：

- 方向键：`INLINE-OBJECT-MOVE` / `-ENTER`（进入/逐格/退出）；
- C-a/C-e/Home/End：`INLINE-OBJECT-LINE-EDGE`，落到整条公式首/末内容格；
- M-left：公式表覆盖为窗口焦点命令，按 CHAT → SURFACE → BASE 查找；
- Shift+方向键：`INLINE-OBJECT-EXTEND-SELECTION`；
- 键入/Backspace/Delete/Enter：`INLINE-OBJECT-{INSERT-CHARACTER,DELETE,NEWLINE}`。

仍未覆盖：

- **C-k**（kill-line）：公式焦点时落到文档 `COM-DOCUMENT-EDITOR-KILL-LINE`；
  实测不会误删公式后的正文（在公式节点上拿不到可删 range），但也没有公式自己的
  kill 语义（杀当前格/到公式尾？）；
- **段落/词单位**：`M-{` / `M-}` / C-上/下 等落到文档命令；公式里没有“按格/按
  因子跳”的协议；
- 公式内 `C-y`/`M-w` 等已有结构剪贴板命令；不需要改。

---

## 1. 目标与非目标

### 1.1 目标

1. **投影写入单一**：surface 上下文里的光标移动/选区写入只经
   `SESSION-SET-CARET` / `DOCUMENT-SURFACE-APPLY-CARET`；不再有 GUI 命令直接
   `edit:move-cursor-to-line` 改 point 而不同步 view-state。
2. **投影不变量可测**：加探针验证“任意导航/编辑/undo 后，surface caret 的
   行 == buffer point 行”（tree session 跳过）；失败时打印调用点。
3. **公式命令协议补齐**：给“对象先吃键”补 `INLINE-OBJECT-KILL`（和必要的
   `INLINE-OBJECT-PARAGRAPH` / `-WORD`），让公式里的 C-k / 段落移动要么由公式
   处理，要么明确退出公式再走文档命令；不能出现“文档光标动了、公式状态还藏着”。
4. **回归**：现有 `check-cursor-motion`、`eikonal.eikon/check-eikon-surface`、
   `eikonal.math/check-formula-*`、`make test/smoke` 保持 0 失败。

### 1.2 非目标

- 不删除 buffer point / 不改 line view、补全、isearch 的 cursor API；
- 不重写 `text-editing` 的 unit 协议；
- 不把公式结构位置并入 document position（公式格不是 document 字符位置）；
- 不改公式现有键入/撤销/结构编辑语义；
- 不新增键位（C-k / M-{ 等沿用现有绑定；公式表里已有 M-f=分式等语义，不动）。

---

## 2. 切片与做法

### CM2.0 投影审计（先做，低风险）

**拥有文件**：`dev/probes/check-caret-point.lisp`（新增）；
`documentation/interaction-state.md`（只加“投影审计”一段）。

- 扫 GUI 树里所有 `(edit:move-cursor-to-line …)`、`(setf (edit:mark …))`、
  `(edit:point …)` 写入点，输出文件/行/是否 surface 上下文；
- 对每个 surface 文档跑一组导航（方向键、C-a/C-e、词/段、点击、拖选、翻页、
  跳转、undo/redo），断言 `(edit:cursor-line-number (edit:point buffer))` ==
  `(document-position-line-column document (document-surface-caret pane))` 的
  行；
- 失败时打印命令名/位置/两边的行，便于定位。

判据：探针在 HEAD 上能跑；把已知例外（line view、help、只读 tree）列入
allowlist 并写理由。

### CM2.1 收掉 surface 上下文的 point 直写（按命令分片）

**拥有文件**（每片只碰自己那片）：
`code/gui/clim-esa/word-motion.lisp`、`completion*.lisp`、`isearch*.lisp`、
`help-buffer-commands.lisp`、`document-surface-*.lisp`、
`code/base/document-session-edit.lisp`（只在需要时）。

做法：
- 对每个直写点判断：它是 line view/help（保留），还是 surface 文档（改成
  `SESSION-SET-CARET` / `DOCUMENT-SURFACE-SET-CARET`，必要时
  `DOCUMENT-SURFACE-APPLY-CARET :REFRESH :FULL`）；
- 选区/point 只在 `SESSION-SET-CARET` 内推；
- 不为省一次同步而绕过 session 层。

判据（每片）：`check-caret-point` 对应例外减少；`make test` 383/0；
`make smoke` 22/0（碰 UI 时）；不新增 compile warnings。

### CM2.2 公式 kill / 段落协议（先定语义，再实现）

**拥有文件**：`code/gui/clim-esa/base/inline-object-keys.lisp`（协议）、
`code/gui/clim-esa/document-surface-*.lisp`（命令先问对象）、
`eikonal.math/input-mode.lisp`、`eikonal.math/editor-table.lisp`、
`eikonal.math/tests/check-formula-*.lisp`。

#### §2.2.1 语义决定（2026-12-08 定稿）

- **C-k = 清空当前格内容，保留槽与结构焦点**。公式里的“一行”不是一个文档行：
  文档 C-k 按视觉折行/源码行算，在行内对象上根本凑不出可删 range（实测“看起来
  没反应”）。清格是 C-k 在文本里“杀掉行内容、留下空行”的对应物：它不改结构，
  只把当前格变成可见空槽，焦点仍在这一格，继续输入直接填回去。
- **与 C-c C-k 分工**：`C-c C-k`（`formula-structure-delete`）删掉这一格本身，
  父结构少一个参数；C-k 只清内容、不动结构。两把键做的是不同粒度的事，不是
  同一个命令的第二个绑定。`C-c C-n/p`（上下格）也不受影响。
- **undo 一步**：清格走 `formula-editor-replace-content`，与其它公式编辑一样
  只压一条 undo；已输入但未提交的字符 run 先 flush（那是它自己的一条），所以
  C-_ 先回到“有内容、焦点还在”。
- **C-↑/C-↓（段落）在公式里 = 先退出公式，再走文档段落移动**。公式不发明
  “按格/按因子”的段落单位：段落是文档单位，退出后光标按文档的 `:PARAGRAPH`
  单位走。这样不会出现“文档光标走了、公式结构焦点还藏着”的第二状态。
- 不新增键位：沿用 `document-surface-table` 的 C-k 与 C-↑/C-↓；公式表继承它，
  所以公式焦点下自然落到这两个协议入口。

实现：
- 新增 `INLINE-OBJECT-KILL`（默认 NIL），surface 的 kill 命令在写文档 range
  之前先问对象；公式实现 kill 时走公式自己的格/结构删除与 undo；
- 若决定做段落/词，新增 `INLINE-OBJECT-PARAGRAPH`（默认 NIL），surface 的
  段落移动先问对象；公式没吃才走文档 `:PARAGRAPH`；
- 公式表只绑必要键，避免覆盖 M-f=分式等既有语义。

判据：公式里按 C-k 不再落到“无反应/文档命令”的模糊状态；有模型测试
（公式表达式/undo 一步）+ 真实 surface 探针（eikonal.eikon 或新 probe）；
文档命令在公式外行为不变。

### CM2.3 收尾

- `check-caret-point` 加入 allowlist 说明；
- 更新 `documentation/interaction-state.md` §3/§6 与
  `documentation/extension-protocol.md` 的协议表；
- CHANGELOG 记行为变化与验证数字；
- 本文件移进 archive，更新 README 队列。

---

## 3. 风险与回退

- **point 直写改成 session 写**可能改变 line view/补全的刷新节奏：按命令分片，
  每片跑 `make smoke` 与对应探针。
- **公式 C-k 语义**是产品决定：先在 §2.2.1 定稿，再写代码；不先实现再猜。
- **公式 undo**：kill 必须和现有公式编辑 run/undo 粒度一致，不能每键一条 undo。
- **回退**：CM2.1 每片独立提交；CM2.2 的协议默认 NIL，删掉方法即回到文档命令。

## 4. 验证记录

### CM2.0 投影审计（2026-12-08，完成）

- 新增 `dev/probes/check-caret-point.lisp`：
  - 静态扫描 `code/gui/clim-esa/**/*.lisp` 里 `(edit:move-cursor-to-line`、
    `(setf (edit:mark`、`(setf (edit:point`；line view/help/列表 pane/编辑原语等
    16 个文件列进 allowlist（每条带理由），其余计为 surface 直写。
  - 运行时：真实 buffer surface（`open-document-session` + `make-buffer-document-session`）
    跑初始 set-caret、←/→/↑/↓、C-a/C-e、M-f/M-b、C-↑/C-↓、跳文末/文首，
    每步断言 caret 行 == point 行；负控制直接 `move-cursor-to-line`，探针必须抓到
    caret=0:0 / point=2:0，再 `session-set-caret` 回同步。
- 基线：静态 45 处，**11 处 surface 直写**（`isearch.lisp` 3、
  `isearch-query-replace.lisp` 2、`eval-repl.lisp` 3、`eval-commands.lisp` 1、
  `editor-tools.lisp` 1、`xref.lisp` 1）；运行时 16/16 通过。
- 文档：`documentation/interaction-state.md` §3 加“投影审计”一段；
  `dev/probes/README.md` 登记探针。
- 命令：`sbcl --non-interactive --load dev/probes/check-caret-point.lisp`
  → `@@@ CARET-POINT-OK checks=16 failures=0 surface-direct=11`。

### CM2.1 第一片：isearch / query-replace（2026-12-08，完成）

- `isearch.lisp`：新增 `goto-match`，匹配/接受/取消都先写
  `SESSION-SET-CARET`（`DOCUMENT-LINE-COLUMN-POSITION`），只有没有 surface
  session 的纯 buffer 回退才直接挪 point（标 `CM2-ALLOW`）。
- `isearch-query-replace.lisp`：两处替换结束后的光标收进
  `%QUERY-REPLACE-GOTO-OFFSET`，surface 上写 session caret，回退同上。
- 探针给 `CM2-ALLOW` 行（含上一行注释）开内联豁免；静态 surface 直写
  **11 → 6**（剩 `eval-repl` 3、`eval-commands` 1、`editor-tools` 1、`xref` 1）。
- 验证：`check-caret-point` 仍 16/16、surface-direct=6；`make test` 383/0；
  `make smoke` 22/0。isearch 的真实按键回合未手试（交互 loop 读 gesture），
  改动只换写入点，搜索匹配/高亮逻辑未动。

### CM2.1 第二片：eval / xref / editor-tools（2026-12-08，完成）

- `document-unit-motion.lisp` 新增 `GOTO-BUFFER-LINE-COLUMN`：buffer 显示在当前
  document surface 上时写 `SESSION-SET-CARET`，否则才写 point；回退标 `CM2-ALLOW`。
- `eval-commands.lisp`（`%GOTO-BUFFER-OFFSET`）、`editor-tools.lisp`
  （`REPLACE-TEXT-VIA-DOCUMENT`）、`xref.lisp`（`XREF-POP`）改走它。
- `eval-repl.lisp` 两处“先 show-buffer 再挪 point”改成“先挪 point 再 show-buffer”
  （`SHOW-BUFFER` 用 buffer 的 point 建 session caret）；插入历史那条不 show-buffer，
  直接走 `GOTO-BUFFER-LINE-COLUMN`。
- 静态 surface 直写 **6 → 0**；`CHECK_CARET_POINT_STRICT=1` 通过。
- 验证：`check-caret-point` 16/16、surface-direct=0；`check-cursor-motion` 39/0；
  `make test` 383/0；`make smoke` 22/0；`EIKONAL_RUN=0 ./run.sh` BUILD-OK
  （own warnings 8，未增加）。

### CM2.2 公式 kill / 段落协议（2026-12-08，完成）

- 语义按 §2.2.1 定稿：C-k 清当前格内容、保留槽（C-c C-k 仍删格）；C-↑/C-↓ 先退出公式
  再按文档段落移动；不新增键位。
- `code/gui/clim-esa/base/inline-object-keys.lisp`：新增 `inline-object-kill` /
  `inline-object-paragraph` 泛型（默认 NIL）；`code/api/editor/packages.lisp` 经
  editor API 导出（不影响 `eikonal.api` 的 80 项稳定面基线）。
- `document-surface-object-input.lisp`：`DOCUMENT-SURFACE-TRY-INLINE-OBJECT-KILL/-PARAGRAPH`。
  C-k 先查光标处对象，光标停在公式右侧时补看“紧挨着的对象”，但只有对象正在结构编辑
  （`inline-object-caret-p`）才吃；段落移动对焦点公式返回 NIL，让文档继续走。
- `document-editor-kill.lisp` 与 `document-surface-motion.lisp` 在写文档 range / 移动段落
  之前先问对象。
- `eikonal.math/structure.lisp`：`formula-editor-clear-cell`（清当前格、一步 undo）+
  两个 `api:inline-object-*` 方法。
- 模型测试（`eikonal.math/tests/check-formula-caret-selection.lisp`）：24/0，覆盖清格后
  表达式、焦点仍在原路径、一步 undo 回原式、空槽 no-op。
- 真实 surface 测试（`eikonal.eikon/tests/check-eikon-surface.lisp`）：33/0，新增 5 项——
  C-k 清格且文档节点数不变、焦点仍在公式、空槽再按 C-k 不删节点、段落移动后公式状态
  清空、文档光标确实移动。
- 验证：`make test` 383/0；`make smoke` 22/0；`EIKONAL_RUN=0 ./run.sh` BUILD-OK。

## 5. 结果

CM2 完成：位置真相仍是 `view-state-caret`，buffer point 只是投影，surface 直写点
**11 → 0**；公式的 C-k 与段落移动有了明确协议和两层测试（模型 24/0、真实 surface
33/0）。改动的拥有文件：`dev/probes/check-caret-point.lisp`、
`code/gui/clim-esa/{isearch,isearch-query-replace,eval-commands,eval-repl,xref,
editor-tools,document-unit-motion,document-editor-kill,document-surface-motion,
document-surface-object-input,base/inline-object-keys,base/packages,
surface-packages}.lisp`、`code/api/editor/packages.lisp`、
`eikonal.math/{structure.lisp,tests/check-formula-caret-selection.lisp}`、
`eikonal.eikon/tests/check-eikon-surface.lisp`、文档与 CHANGELOG。

遗留：isearch 的真实按键回合仍只做了静态/模型验证（交互 loop 读 gesture）；公式
C-k 的“清当前格”是产品语义决定，若以后要“杀到公式末尾”属于新切片。
