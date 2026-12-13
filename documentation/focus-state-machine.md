# 焦点与可见性状态机（D5 审计）

> 状态：audit；最后核对：2026-12-12。焦点 target 只有 **一个** 写点
> （`FOCUS-FRAME-ON`），聊天/编辑/帮助可见性也只有三个 flag setter（同在
> `focus-target.lisp`）。数字用 `python3 dev/probes/check-focus-writes.py [--list]`
> 复核；当前 **4 处**（原 28）。窗口逐条验收仍归人工。
>
> **本文只管输入/可见性状态机与写点审计**；通用指针/绑定/投影模型、C1–C31、
> OS/frame 焦点合同归 [focus-model.md](focus-model.md)。FM1.0 只在这里加 OS 焦点
> 输入项，不改现有写点；FM1.2/FM1.3 起 `FOCUS-FRAME-ON` 与三个 setter 逐步由
> `activate-binding`/`with-focus-transition` 取代。**2026-12-13：FM4 已完成，
> focus target/owner 由 active path 与 UI flags 派生；§5 的“未开工”保留为当时
> 审计顺序，现行实现见 focus-model 与 FM4 任务页（batch11）。**

## 1. 现在的状态变量

| 状态 | 位置 | 值 | 谁读 |
| --- | --- | --- | --- |
| `focus-target` | eikonal frame | `:input` / `:transcript` / `:editor` | 命令表选择、光标绘制、`PRESENT-WINDOW` |
| `focus-target-overlays` | focus-target.lisp | 叠加层（帮助/临时页）栈 | 覆盖 `focus-target` 的判定 |
| `chat-input-active` | eikonal frame | 布尔 | 聊天输入框按键归属 |
| `frame-chat-visible-p` | eikonal frame | 布尔 | 布局/命令表 |
| `frame-editor-visible-p` | eikonal frame | 布尔 | 布局/命令表 |
| `frame-help-full-window-p` | eikonal frame | 布尔 | 帮助整窗（槽压 0，不拆树） |
| `frame-focus-state`（FM1.3） | frame / port | `:active` / `:inactive` / `:hidden` | 键盘路由、IME、blink、异步会话 |

### 1.1 OS/frame 焦点输入（FM1.0 合同）

`frame-focus-state` 是**新的状态源**，只经 `handle-frame-focus` 写（FM1.3 落地）：

- 只有 OS-active frame 的 binding 收键盘；非 active frame 保留 binding，但不收键、
  不闪、不更新 IME（[focus-model.md](focus-model.md) §5.0）。
- 来源：CLIM 的 `window-manager-focus-event`、port activate/deactivate、
  minimize/restore、被其它窗口遮挡、应用切后台。
- 失焦/恢复是 `with-focus-transition` 之外的两条状态转换；它们**不**搬焦点，只改
  `frame-focus-state` 与 IME/blink/输入开关；恢复时不重放整帧、不跳 pane。
- 多 frame 时键盘路由按 OS 焦点，不按 `*application-frame*` 猜；每个 frame 的
  binding 栈独立。

FM1.0 不改现有 `FOCUS-FRAME-ON`/三个 setter 的写点；FM1.3 再把它们并进 binding
转移，并把 `check-focus-writes.py` 的基线按实际收敛情况更新（只降不升）。

## 2. 唯一意图入口

`chat-layout-intent`（`chat/chat-layout-state.lisp`）声明为「聊天面板状态的唯一
写入口」，七个意图：

`:type`、`:to-chat`、`:to-transcript`、`:to-editor`、`:toggle-editor`、
`:toggle-chat`、`:turn-end`。

它只覆盖**聊天/编辑两栏**的意图；帮助整窗、临时页、覆盖层不在它的 ecase 里。

## 3. 直接写点（28 处）

| 文件 | 数量 | 性质 | 是否应迁到意图入口 |
| --- | --- | --- | --- |
| `windows-tree.lisp` | 7 | `set-chat-visible` / `set-editor-visible` 的**实现**（含焦点交回） | 否：这是机器自身的写点 |
| `windows-layout.lisp` | 2 | 帮助整窗 push/pop | 否：帮助专用槽，保留 |
| `chat-layout-state.lisp` | 2 | 意图实现的内部写点 | 否：唯一入口内部 |
| `help-document.lisp` | 5 | 帮助页抢焦点/还原 | **是**：应走覆盖层 owner push/pop |
| `temporary-window.lisp` | 5 | 临时页抢焦点/还原 | **是**：同上 |
| `overlay-layer.lisp` | 1 | 覆盖层切换焦点 | 部分：它是 owner 栈实现 |
| `chat/chat-surface-support.lisp` | 1 | 聊天 surface 直接设 `:transcript` | **是**：走 `:to-transcript` |
| `chat/chat-live-refresh.lisp` | 1 | 同上 | **是** |
| `chat/chat-input.lisp` | 1 | 输入框直接设 `:editor` | **是**：走 `:to-editor` |
| `chat/chat-input-history.lisp` | 1 | 历史导航设 `:input` | **是**：走 `:type` |
| `gui-commands.lisp` | 1 | 打开文件时露编辑区 | **是**：应复用 `set-editor-visible` |
| `focus-target.lisp` | 1 | `focus-target-overlays` 槽本身 | 否：覆盖层机制 |

P2a 之后合计：**focus-target=1（只有 `FOCUS-FRAME-ON` 自己）、editor-visible=3、
chat-visible=3、help-full-window=2**；原 28 → 9。

## 4. 应成立的不变量（建议）

1. **至少一个编辑面可见**：`chat-visible = NIL` ⇒ `editor-visible = T`；
   两个都 NIL 是整窗空白（`SET-EDITOR-VISIBLE` 已防）。
2. **焦点必须落在可见面**：`focus-target` 指向的窗格不可见时，必须回落到
   可见的那一栏；帮助/临时页覆盖层例外（它们有 owner 栈）。
3. **覆盖层用同一套 owner 栈**：帮助、临时页、inspector 都走
   `push-focus-owner` / `pop-focus-owner`；pop 必须还原到 push 前的
   `focus-target`，而不是硬编码 `:editor`。
4. **意图单调**：一个用户动作只调一次 `chat-layout-intent`；实现内部的写点
   不向上暴露。

## 5. 收口顺序（历史；FM4 已完成）

1. **P1（done）**：审计 + `check-focus-writes.py`，数字可复核。
2. **P2a（done）**：新增 `FOCUS-FRAME-ON` 作为焦点 target 的唯一写点；19 处
   直接 `(setf (focus-target frame) …)` 全部改为调它。语义逐字不变。
3. **P2b（done，2026-12-04）**：新增三个 `SET-…-FLAG` 作为聊天/编辑/帮助可见性的
   唯一写点；`chat/*`、`gui-commands`、`windows-tree`、`windows-layout` 全部改走它们，
   布局刷新仍由 `relayout-frame` 负责。刷新时机未变（纯替换）。
4. **P3（done，2026-12-04）**：帮助/临时页的 owner push/pop 统一；帮助快速路径的
   几何恢复走 `relayout-frame :reflow-p nil`；`overlay-layer` 只留栈实现。
5. **P4（静态部分 done）**：`dev/focus-writes.json` 记录基线 **4**；
   `make focus-writes-check` 只降不升；改少了用 `--update` 重写。FM4 的 context
   写点另有 `dev/focus-context-writes.json`（基线 45），两个脚本不要共用一个
   基线文件。窗口验收仍待。

## 6. 验证

- 静态：`python3 dev/probes/check-focus-writes.py --list`（报告，不是门禁）。
- 窗口（D5 真正出口）：Esc 进出聊天、帮助整窗开关、临时页打开/关闭、
  `M-x` 命令表归属、编辑器/聊天切换后光标是否在字该在的地方。
- 没有窗口验证前，不把直接写点改到会让「命令表选错/光标不画」的位置。

## 7. 风险

- `focus-target` 同时影响命令表查找与光标绘制；改错的表现是「字被面板吞掉」，
  不是崩溃（见 `set-editor-visible` 的注释）。
- 帮助整窗靠「槽 0 宽」保持聊天树不重排；不要为了统一入口把它改成拆树。
- 临时页的 `old-focus` 还原是它自己的语义；owner 栈要能表达「压入时快照」。

## 8. P2a 结果（2026-12-04）

- `code/gui/clim-esa/focus-target.lisp` 新增 `FOCUS-FRAME-ON`；
- 9 个文件里的 19 处直接写 `(setf (focus-target frame) …)` 改为调它；
- 静态数字：**28 → 9**（focus-target 20 → 1）。

**验证**：`EIKONAL_RUN=0 ./run.sh` BUILD-OK（改动文件无新增 warning）；
`make test` TEST-OK；`make smoke` **5/5 通过**；`eikonal.eikon make test` 17/17。
**没有开窗逐条验收** P2b/P3 的行为变化；P2a 本身是纯替换。

## 9. P4 静态棘轮（2026-12-04；2026-12-13 基线拆分）

`python3 dev/probes/check-focus-writes.py --strict` 对比 `dev/focus-writes.json`
（当前 total **4**、按文件/类别）；增长则 exit 1。`make focus-writes-check` 是入口，
`make focus-writes` 仍只报告。

**2026-12-13**：FM4 的 `check-focus-context-writes.py` 原先也把基线写进
`dev/focus-writes.json`（用 `total`/`by_file`/`categories` schema），后跑的
`--update` 会让 `check-focus-writes.py --strict` 读不到 `files` 而 KeyError。
现在 context 写点用 `dev/focus-context-writes.json`（当前 total 45），D5 的
`dev/focus-writes.json` 恢复为 4；两个脚本各自 `--update`、各自 `--strict`。
窗口逐条验收（Esc/帮助/临时页/M-x）未做。

## 10. P2b/P3 结果（2026-12-04）

**改动**：

- `focus-target.lisp` 新增 `SET-CHAT-VISIBLE-FLAG` / `SET-EDITOR-VISIBLE-FLAG` /
  `SET-HELP-FULL-WINDOW-FLAG`，作为三个可见性槽的唯一写点（和 `FOCUS-FRAME-ON`
  并列）。它们只写标志，布局/重画仍由 `relayout-frame` 负责。
- `windows-tree.lisp`（显/隐聊天列、显/隐编辑区、回滚）、`windows-layout.lisp`
  （帮助整窗/恢复）、`gui-commands.lisp`（`EIKONAL_OPEN_FILE` 启动只显示编辑区）
  改走这三个 setter。
- 回滚路径原先把旧的 `focus-target` **对象**直接写回 setf（`(setf (focus-target
  frame) focus)`）；现在经 `focus-target-kind` 归一成 `:editor/:input/:transcript`
  再走 `FOCUS-FRAME-ON`，与唯一写点一致。
- `dev/focus-writes.json` 基线 9 → **4**。

**验证**：`make focus-writes` 4（全部在 `focus-target.lisp`）；
`EIKONAL_RUN=0 ./run.sh` BUILD-OK；`make test` / `make smoke` 见本轮提交；
`eikonal.eikon make test` 见本轮提交。

**未做**：窗口里逐条按 Esc/帮助整窗/临时页/M-x 的用眼验收；agent 只证明静态写点
收口与离屏冒烟，不等价于交互验收。
