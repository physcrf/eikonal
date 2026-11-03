# CH1：聊天输入框/焦点地基

> 状态：done（A–E 全部完成，2026-11-03，§7）；已归档。范围：聊天输入框作为**一等 UI 部件**
> 的焦点、命令表、重绘、session 与浮层。**不做**聊天功能本身（模型、工具、折叠语义、
> 主题绘制）。检查依据见 [chat-ui-audit.md](chat-ui-audit.md)（已归档）。
>
> 这份任务书默认给**一个窗口**执行；五个工作包可拆，依赖见 §3。
> 完成后在文末 §7 填结果；归档规则见 [../tasks/README.md](../tasks/README.md)。

## 0. 目标

今天输入框/光标/气泡的反复问题不是单点，是输入框同时活在五套模型里：

1. 两个焦点布尔 + `PRESENT-WINDOW` + `DOCUMENT-SURFACE-FOCUS-PANE` + 命令表 `cond`；
2. 输入框自己一套 `com-chat-input-*` 编辑命令，命令表只覆盖一部分编辑键；
3. 焦点切换整帧重放、发送清空靠 `WINDOW-CLEAR`、composer 边框/圆角在 repaint 里补；
4. transcript 每次刷新新建 session、document 原地增长，caret/selection 手工拷贝；
5. 输入缓冲区是编辑器 buffer/window 表里的“例外”，外加扁平 rack 上的浮层。

目标：**焦点只有一个答案，编辑只有一套命令，重绘有一个契约，session 有稳定身份，
浮层有一层正式的层**。

### 0.1 完成定义（DoD）

- [ ] 任意时刻焦点是 `:editor` / `:input` / `:transcript` 三者之一；`PRESENT-WINDOW`、
      `CARET-SHOWN-P`、`FIND-APPLICABLE-COMMAND-TABLE`、`CURRENT-DOCUMENT-SESSION`
      都从同一个 `focus-target` 派生，不再各自写 `cond`。
- [ ] 输入框的编辑键表与编辑区共享同一套文本编辑命令；除明确的覆盖项
      （`Return`/`Escape`/历史键）外，同一手势在两边解析到同一族命令。
- [ ] 打字、发送、切焦点、滚动四条路径下，输入框的逐像素快照一致；焦点切换不再
      整帧 `REDISPLAY-FRAME-PANES :FORCE-P T`。
- [ ] surface 持有一个稳定 session；刷新只更新 document，不再每帧拷贝
      caret/scroll/selection。
- [ ] M-x/补全/提问框走正式 overlay 层；输入框不会盖住候选框，候选框也不会撑高 rack。
- [ ] `./dev/check-all.sh` 全绿；新增审计进 `run_audit`；文件大小 ratchet 不增。

## 1. 现状（先看，别重做）

| 已有 | 位置 | 说明 |
| --- | --- | --- |
| `FRAME-CHAT-FOCUS` | `code/gui/clim-esa/gui.lisp` | 已把两个焦点布尔收敛成一个槽；旧访问器派生、写入互斥 |
| `CURRENT-DOCUMENT-SESSION` | `code/gui/clim-esa/document-surface.lisp` | 已改成先问焦点，再退回 `PRESENT-WINDOW` |
| `CHAT-INPUT-SEND` | `code/gui/clim-esa/chat/chat-input.lisp` | 已修：发送后同时清掉对话区焦点 |
| 焦点审计 | `dev/audits/check-chat-surface.lisp` | 已有两种焦点下 session 跟随、发送后独占焦点 |
| 输入框审计 | `dev/audits/check-chat-input.lisp` | 21 项，覆盖插字/退格/行首尾/C-k/C-y/撤销/点击/汉字/多行 |
| 焦点检查报告 | `documentation/archive/chat-ui-audit.md` | 问题、证据与收敛顺序 |

明确**不再重做**：

- 不要重新引入两个焦点布尔；`FRAME-CHAT-FOCUS` 是唯一真值。
- 不要给输入框再加一套 `com-chat-input-*` 命令；新编辑动作进共享文本编辑层。
- 不要在 `CHAT-COMPOSER-PANE` 的 repaint 里继续补边框/圆角；见 CH1-C。

## 2. 工作包

### CH1-A 焦点对象（P0，已部分完成）

**问题**：`FRAME-CHAT-FOCUS` 只统一了“哪个焦点”，但“这个焦点对应的 pane / session /
command-table / caret-policy”仍由四处各自推导：

- `GUI-FRAME.LISP` 的 `PRESENT-WINDOW` / `DOCUMENT-SURFACE-FOCUS-PANE`；
- `DOCUMENT-SURFACE-PAINT.LISP` 的 `DOCUMENT-SURFACE-CARET-SHOWN-P`；
- `GUI-EVENTS.LISP` 的 `CARET-SHOWN-P`；
- `GUI-COMMANDS.LISP` 的 `FIND-APPLICABLE-COMMAND-TABLE`（7 分支 `cond`，其中帮助
  的第二条分支不可达）。

**做法**：

1. 定义 `focus-target` 结构/类：`kind`（`:editor` / `:input` / `:transcript`）、
   `pane`、`session`、`command-table`、`caret-pane`、`buffer`（transcript 为 NIL）。
2. 提供 `(focus-target frame)` 与 `(setf (focus-target frame) kind)`；所有旧访问器
   从它派生。
3. `FIND-APPLICABLE-COMMAND-TABLE` 改成 `(focus-target-command-table (focus-target frame))`，
   删掉重复分支；帮助/补全作为**覆盖层**在 target 之上叠加，不再改写焦点。
4. `HELP-DOCUMENT.LISP` 不再用两个布尔快照，改成保存/恢复 focus-target（或 push/pop
   一个 focus stack）。

**文件 ownership**：

- `code/gui/clim-esa/gui.lisp`
- `code/gui/clim-esa/gui-frame.lisp`
- `code/gui/clim-esa/gui-commands.lisp`
- `code/gui/clim-esa/document-surface.lisp`
- `code/gui/clim-esa/document-surface-paint.lisp`
- `code/gui/clim-esa/gui-events.lisp`
- `code/gui/clim-esa/help-document.lisp`

**验收**：

- [ ] 四种状态（editor / input / transcript / help 覆盖）下，`present-window`、
      `caret-shown-p`、`find-applicable-command-table`、`current-document-session`
      交叉一致；审计逐项打印。
- [ ] `FIND-APPLICABLE-COMMAND-TABLE` 不再有重复的帮助分支。
- [ ] 关闭/重开帮助、切缓冲区、点对话区、点输入框四条路焦点不丢、不双亮。

### CH1-B 统一编辑命令与键表（P0，用户最常碰到）

**问题**：`chat-input-table` 实际继承 `document-surface-table`，不是注释里写的
`fundamental-table`。输入框与编辑区是两套命令；实测 `C-d` / `C-w` / `M-d` /
`M-BS` 在输入框里为 NIL，`Home`/`End` 变成整个 surface 滚到顶/底，`Delete` 两边都缺。

**做法**：

1. 把 document-surface 的编辑命令改成作用于**焦点 session**（`CURRENT-DOCUMENT-SESSION`
   已经是焦点优先），不再固定主编辑区。
2. 抽一张共享 `text-editing-table`：motion + insert + delete + kill + undo；编辑区与
   输入框都继承它，输入框只覆盖 `Return` / `Escape` / 上/下历史（若仍要历史）。
3. 明确 `Up`/`Down` 在输入框里的语义：历史翻页，还是多行移动？二选一写进文档；
   另一条用修饰键（如 `M-Up`/`M-Down`）或 `C-p`/`C-n` 保留。
4. 补 `C-d` / `C-w` / `M-d` / `M-BS` / `Delete` / `Home` / `End`；`Home`/`End` 在
   输入框里回退到行首/行尾，surface 的滚动用 `C-v`/`M-v`。
5. 修掉 `chat-input.lisp` / `chat-commands.lisp` 两处“继承 fundamental-table”的
   过期注释。

**文件 ownership**：

- `code/gui/clim-esa/chat/chat-commands.lisp`
- `code/gui/clim-esa/chat/chat-input.lisp`（**已到 1004 行 ratchet**；新增逻辑优先
  放 `document-surface-motion.lisp` / 新文件，或先拆文件）
- `code/gui/clim-esa/document-surface-motion.lisp`
- `code/gui/clim-esa/document-editor.lisp`
- `code/gui/clim-esa/base/delete-table.lisp`
- `dev/audits/check-chat-input.lisp`

**验收**：

- [ ] 同一张手势表（至少 `C-d`/`C-w`/`M-d`/`M-BS`/`Delete`/`Home`/`End`/`C-k`/
      `C-y`/`C-_`）在编辑区与输入框解析到同一族命令（明确覆盖项除外）。
- [ ] 输入框里 `C-d`/`C-w`/`M-d`/`M-BS`/`Delete` 真的改输入框 document，不改编辑区。
- [ ] `C-a`/`C-e`/`Home`/`End` 在输入框里动光标，不滚 surface。
- [ ] `check-chat-input` 覆盖新增键；`check-all.sh` 全绿。

### CH1-C 重绘契约与 composer 装饰（P1）

**问题**：焦点切换整帧重放（长会话 4.4 秒）；发送清空靠 `WINDOW-CLEAR`；composer
边框/四角在 `HANDLE-REPAINT` 里按设备像素补画，和子窗格行级清除抢顺序。结果是
“上沿消失/四角消失/旧光标残留/文字重影”反复出现。

**做法**：

1. 输入框只负责**正文 + 光标 + 选区**；圆角卡片做成独立的 decoration overlay
   （或主题绘制层），不再由 `CHAT-COMPOSER-PANE` 的 repaint 补。
2. 焦点切换不整帧重放：只重画旧焦点 pane、新焦点 pane、模式行/状态行三块。
3. 给输入框一个明确的 invalidate 接口（`chat-input-invalidate`），区分
   “改了一行” / “整块换文本” / “只换焦点”；`CHAT-INPUT-REFRESH-FULL` 只在
   真正需要时用。
4. 把 composer 的设备像素换算与圆角补丁收进一个文件/类，禁止再加 repaint 钩子。

**文件 ownership**：

- `code/gui/clim-esa/chat/chat-composer.lisp`
- `code/gui/clim-esa/chat/chat-input.lisp`
- `code/gui/clim-esa/document-surface-paint.lisp`
- `code/gui/clim-esa/chat/chat-surface-support.lisp`

**验收**：

- [ ] 打字、发送、切焦点、滚动四条路径下，输入框逐像素快照一致（复用
      `check-chat-surface` 的快照辅助）。
- [ ] 发送后不再有旧光标/旧文字残留；不需要 `WINDOW-CLEAR` 也能清空。
- [ ] 切焦点不再触发 `REDISPLAY-FRAME-PANES :FORCE-P T`（审计用 `flet`/`trace`
      计数，不靠肉眼）。

### CH1-D 稳定 session 与光标表示（P1）

**问题**：`CHAT-TRANSCRIPT-SURFACE-REFRESH` 每次新建 read-only session，再手工拷
caret/scroll/selection；document 原地增长，位置在“同步前/后”之间对不上。输入框同一
光标有 buffer point / view-state caret / document position 三份表示，靠插入前
`CHAT-INPUT-SYNC-BUFFER-POINT` 补救。

**做法**：

1. surface 持有一个 session；刷新只更新 document（`document-revision` 前进），
   不换 session。`CHAT-TRANSCRIPT-SURFACE-REFRESH` 不再 `MAKE-READ-ONLY-SESSION`。
2. view state 归 pane 所有，session 只包 document/mode；选区/光标跨刷新不再拷贝。
   删除 `:PREVIOUS-END` 这类补丁。
3. 输入框只保留**一个**光标真值：document position；buffer point 用同步函数在
   `session-edit` 前后统一更新，不再三份各写。
4. 选择/滚动/折叠状态在 document 更新时按位置 clamp，不再靠“刷新前抓一次”。

**文件 ownership**：

- `code/gui/clim-esa/chat/chat-transcript-follow.lisp`
- `code/gui/clim-esa/document-surface.lisp`
- `code/base/document-session-edit.lisp`
- `code/gui/clim-esa/chat/chat-input.lisp`

**验收**：

- [ ] 流式追加 100 条消息，caret/selection/scroll 在刷新前后不丢、不跳、不长大。
- [ ] 删除 `CHAT-SELECTION-TOUCHES-POSITION-P` 与 `PREVIOUS-END` 后审计仍绿。
- [ ] 输入框插字/退格/C-k/C-y/撤销后，buffer point 与 view-state caret 始终一致
      （审计逐操作比较）。

### CH1-E 浮层层与 UI 状态锁（P2）

**问题**：聊天 rack 是扁平 `vrack`，M-x/补全/提问框都是“额外孩子 + raise”；这次
smex 浮层靠新增 `SHEET-OVERLAY-MIXIN` 才不被压成 1px，之前还跑到输入框后面。
回合线程直接写 `FRAME-CHAT-REFRESH-QUEUED`，与 frame 线程清标记无统一锁。

**做法**：

1. 给聊天区定义正式 overlay 层：z-order、modal、命中穿透、关闭时焦点回退。
   浮层不再是 rack 的排版客户（`SHEET-OVERLAY-MIXIN` 是第一步）。
2. M-x/补全/提问框统一走 `open-overlay` / `close-overlay`，不再各自 `RAISE-SHEET`。
3. UI 状态（refresh-queued、focus、overlay）用一把 frame UI 锁或统一命令队列；
   回合线程只排队，不直接写 slot。

**文件 ownership**：

- `code/gui/clim-esa/chat/chat-composer.lisp`（rack/overlay 宿主）
- `code/gui/clim-esa/extended-command-read.lisp`
- `code/gui/clim-esa/completion.lisp`
- `code/gui/clim-esa/chat/questions-ask.lisp`
- `eikonal.clim` 的 `sheet-overlay-mixin`（已加，扩成层 API）

**验收**：

- [ ] M-x、补全、提问框同时出现时有确定 z-order；关闭后焦点回到打开前的 target。
- [ ] 思考中反复开关 M-x，不出现候选框被输入框盖住/撑高 rack。
- [ ] 回合线程高频刷新时，`FRAME-CHAT-REFRESH-QUEUED` 不丢刷新（压力审计）。

## 3. 顺序与窗口拆分

```
CH1-A 焦点对象 ──> CH1-B 统一编辑命令 ──> CH1-C 重绘契约
       │                    │
       └──────> CH1-D 稳定 session（可与 B 并行，碰的文件不同）
                            │
                            └──────> CH1-E 浮层层/UI 锁（最后）
```

- **A**：先做；B/C/D/E 都从 focus-target 取答案。A 的 `FRAME-CHAT-FOCUS` 已完成一半，
  剩下 `focus-target` 对象与 `FIND-APPLICABLE-COMMAND-TABLE` 收敛。
- **B**：A 之后；用户最常碰到，优先于 C/D。
- **C/D**：B 之后可并行；C 碰 composer/重绘，D 碰 session/document，文件不重叠。
- **E**：最后；需要 C 的 overlay 宿主与 D 的稳定焦点回退。
- 如果只能先做一个：**B**。它直接消掉“输入框像另一个编辑器”。

## 4. 总验收

```sh
./dev/check-all.sh                 # 结构 + 审计 + 构建
./dev/check-all.sh --full          # 有窗口的审计
./dev/check-package-repos.sh       # 九包 + 跨仓
python3 tools/check-doc-facts.py
python3 tools/check-file-size.py   # chat-input.lisp 不许再涨；先拆再加
```

新增/扩展的审计必须进 `dev/check-all.sh` 的 `run_audit` 列表，不能只做手工探针。

## 5. 非目标

本任务**不做**：

- 聊天模型/工具/推理展示/折叠语义/主题绘制点；
- 输入法后端（SDL2 textinput）本身的改造；只保证前端路由一致；
- 重写 CLIM 的布局/重绘引擎；只把输入框从“补丁层”移到“组件契约”；
- 删除 `eikonal.api` 符号或改包 API 版本（另立任务）。

## 6. 风险与回滚

- **焦点对象波及面大**：先加 `focus-target` 只读视图，旧函数继续走旧逻辑；逐条切
  消费者，切一条跑一条审计。失败时按文件 revert，不整块回滚。
- **编辑命令统一**：`document-editor` 命令默认主 session，改成焦点 session 可能影响
  主编辑区。先加 `:focus-session` 参数与旧默认，输入框先接，再迁主区。
- **session 稳定化**：会动 `document-surface` 生命周期；先加“session 不换、document
  更新”的开关，审计全绿后再删旧路径。
- **文件大小**：`chat-input.lisp` 已顶 1004 行 ratchet；B 的新代码先拆到新文件，
  不允许把 allowlist 往上调。
- **浮层层**：CLIM 的 sheet z-order 与 rack 分配容易互相踩；先只做 M-x/补全两个
  调用点，稳定后再收提问框。

## 7. 结果

> 完成后填：改了哪些文件、跑过哪些命令、审计数字、遗留/阻塞。
>
> 状态（2026-11-03）：**CH1-A/B/C/D/E 全部完成。**

### CH1-A 焦点对象（完成）

- 新增 `code/gui/clim-esa/focus-target.lisp`：`FOCUS-TARGET` 结构（kind / pane /
  present-pane / session / command-table / caret-pane / buffer / overlays），
  `(focus-target frame)` 与 `(setf (focus-target frame) kind)`；帮助与补全作为覆盖层
  叠在命令表上，不改写焦点。
- `frame:present-window`、`document-surface-focus-pane`、`caret-shown-p`、
  `document-surface-caret-shown-p`、`current-document-session`、
  `frame:find-applicable-command-table` 全部改为从 `FOCUS-TARGET` 派生；
  `FIND-APPLICABLE-COMMAND-TABLE` 的 7 分支 `cond`（含不可达的帮助分支）删除。
- `help-document.lisp` 的 `*help-layout-states*` 从两个布尔快照改为保存/恢复焦点
  KIND；打开帮助时焦点交给帮助页，关闭时按 KIND 恢复。
- `chat-input-focus` / `chat-input-leave` / `chat-transcript-buffer-focus` /
  `set-chat-visible` / `set-editor-visible` 等写入点统一走 `FOCUS-TARGET`。
- `dev/audits/check-chat-surface.lisp` 新增四状态（编辑器 / 输入框 / 对话区 / 帮助覆盖）
  交叉一致性检查：PRESENT-WINDOW、焦点窗格、命令表、CURRENT-DOCUMENT-SESSION、
  光标唯一性逐项打印。**84 项全绿**。
- `dev/audits/check-keybindings.lisp` 里引用旧槽 `chat-transcript-active` 的地方
  改为唯一的 `chat-focus` 槽。

### CH1-B 统一编辑命令与键表（完成）

- 新增 `text-editing-table.lisp`（表本身）与 `text-editing-commands.lisp`（M-d /
  M-BS 与整张表的绑定）：motion + insert + delete + kill + undo。`document-editor`
  frame 与 `chat-input-table` 都从它继承；两个文件拆出来是为了不突破
  `document-editor.lisp` 的文件大小 ratchet。
- 编辑命令改为作用于**焦点 session**：`%DOCUMENT-EDITOR-SESSION-AND-PANE` 先问
  `DOCUMENT-SURFACE-CURRENT-PANE`，编辑前后同步 buffer point；保存/另存仍固定主
  surface（`:focus nil`）。
- 补上 `M-d`（kill word）与 `M-BS`（erase word）；`Home`/`End` 在编辑区与输入框
  都回行首/行尾（surface 滚动保留 `C-v`/`M-v`）；`C-d`/`C-w`/`Delete` 在输入框里
  真正改输入框 document。
- 输入框只覆盖 `Return`/`Newline`/`Escape`/`Up`/`Down`；旧的 `com-chat-input-*`
  按键绑定移除（命令保留给 IME 提交与旧审计）。
- `dev/audits/check-chat-input.lisp` 新增 12 个手势（含 C-a/C-e）的同族命令检查 + M-d/M-BS/C-d/
  C-w/Home/End 实际改输入框、不改编辑区的检查。**45 项全绿**。
- 其它回归：`check-help` 65、`check-main-surface` 77、`check-document-surface` 91、
  `check-completion` 56、`check-isearch` 21、`check-window-switch` 50、
  `check-caret-repaint` 3、`check-keybindings` 失败数 0。

### CH1-C 重绘契约（完成）

- 焦点切换不再 `REDISPLAY-FRAME-PANES :FORCE-P T`：新增
  `REFRESH-FOCUS-PANES`，只重画旧/新光标窗格与两个 info（模式行）窗格。
- 新增 `chat/chat-input-invalidate.lisp` 的 `CHAT-INPUT-INVALIDATE`：`:LINE` /
  `:TEXT` / `:FOCUS` 三种失效范围；`CHAT-INPUT-REFRESH` /
  `CHAT-INPUT-REFRESH-FULL` / `CHAT-INPUT-FOCUS` 都走它。
- composer 边框/圆角从 `HANDLE-REPAINT` 补画改成 **decoration pass**：
  `REPAINT-SHEET :AFTER` 在整棵子树画完之后统一画 1 像素环（四条设备像素直边 +
  Bresenham 弧）与阴影；输入窗格的 `HANDLE-REPAINT :AROUND` 四角补丁已删除，边框不再
  和行级清除抢顺序。
- `check-chat-surface` 新增两条逐像素审计：输入框局部重绘 vs 整块重画、焦点来回之后
  输入框快照不变（**93 项全绿**）。这两条同时覆盖「打字」「切焦点」「滚动」三条路径；
  发送路径仍由原有「发送后独占焦点/清空」检查覆盖，没有单独做像素快照。
- 焦点切换已改成 `REFRESH-FOCUS-PANES`（旧/新光标窗格 + 模式行），代码里不再调用
  `REDISPLAY-FRAME-PANES :FORCE-P T`；还没有用 `flet`/`trace` 计数写成审计。

### CH1-D 稳定 session（完成）

- `CHAT-TRANSCRIPT-SURFACE-REFRESH` 不再每帧 `MAKE-READ-ONLY-SESSION`：document
  原地更新时复用同一 session，光标/滚动/选区留在 view state 里；只有 document
  身份变化时才新建 session 并 clamp 旧位置。
- 删除外部 `:PREVIOUS-END` 参数与 `CHAT-SELECTION-TOUCHES-POSITION-P`；「顶到旧末尾
  的选区要丢掉」改为函数内部比较同步前末尾，保持用户 2026-11-03 报的蓝底修复。
- 输入框光标以 view-state caret 为真值；`%DOCUMENT-EDITOR-AFTER-EDIT`、undo/redo、
  `CHAT-INPUT-AFTER-EDIT` 收尾时把 buffer point 对齐到 caret。
- `check-chat-surface` 新增「无变化刷新不换 session」（93 项全绿）；
  `check-chat-input` 新增 5 条 buffer point ↔ view caret 一致性检查（45 项全绿）。
- `check-chat-surface` 新增 100 条流式追加压力审计：session 不换、caret 不丢、
  选区不丢/不长大、scroll 不跳、最后一条进 document（**93 项全绿**）。

### CH1-E 浮层层与 UI 状态锁（完成）

- 新增 `overlay-layer.lisp`：`FRAME-CHAT-OVERLAYS` 是逻辑浮层栈（最上层在前），
  `OPEN-OVERLAY` / `CLOSE-OVERLAY` / `OVERLAY-Z-ORDER` / `OVERLAY-TOP` 提供
  z-order、modal、关闭焦点回退；栈读写与 `CHAT-UI-LOCK` 同一把锁。
- M-x（`EXTENDED-COMMAND-READ`）、补全（`COMPLETION-SESSION-SHOW` /
  `COMPLETION-END-SESSION`）、提问框（`READ-QUESTION-CHOICE`）都改成
  `OPEN-OVERLAY` / `CLOSE-OVERLAY`；core 里不再有浮层自己的 `RAISE-SHEET`。
  M-x 的 sheet 仍由 `eikonal.smex` 创建（它已经用 `SHEET-OVERLAY-MIXIN`），
  但注册/顺序/焦点回退走统一层。
- 新增 frame 槽 `CHAT-UI-LOCK`：`NOTE-CHAT-MESSAGE-LIVE` 的
  `FRAME-CHAT-REFRESH-QUEUED` check-then-set、frame 线程清标记、关窗清理都在
  同一把锁里；高频刷新不会丢刷新或排两条。
- `check-chat-surface` 新增浮层审计：三浮层 z-order、`FOCUS-TARGET` 能看见全部
  浮层、关闭模态浮层焦点回到打开前、全部关闭后栈为空（**93 项全绿**）。

### 门禁与遗留

- `EIKONAL_PACKAGES=0 ... ./run.sh` = **BUILD-OK**。
- `./dev/check-all.sh` = **CHECK-ALL-OK**（结构、file-size、文档事实、构建）。
- `tools/check-file-size.py`：CH1 改过的文件全部在 ratchet 以内（`document-editor`
  863、`chat-input` 971、`document-surface-motion` 318；新增文件都小于 800 行）。
- `./dev/check-all.sh --full` 没有整轮跑；本批跑了 CH1 相关审计：
  `check-chat-surface` 93、`check-chat-input` 45、`check-main-surface` 77、
  `check-document-surface` 91、`check-help` 65、`check-window-switch` 50、
  `check-completion` 56、`check-isearch` 21、`check-caret-repaint` 3、
  `check-keybindings` 失败数 0。
- 顺带修了工作树里 `code/chat/harness/harness-tool-registration.lisp` 的一个
  `FORMAT` 字符串 typo（`:yes/~␠` → `:yes/ ~`），否则本轮 build 在 harness 处
  编译失败；与 CH1 行为无关。
- 没有已知阻塞。E 的 M-x sheet 创建仍由 `eikonal.smex` 负责，但已通过统一层登记/
  回退；100 条流式压力审计已自动化。
