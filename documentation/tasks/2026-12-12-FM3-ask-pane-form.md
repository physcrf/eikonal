# FM3 ASK-PANE 自绘垂直表单（字段 cursor + 焦点 / 输入 / 校验）

> 状态：**completed（带偏差，2026-12-12）**。F3.0–F3.6 落地：字段模型、自绘
> 垂直表单、键盘/点击/提交/校验、调用方审计、Wayland 活窗 smoke + 截图。偏差见
> §F3.6。本文件是 FM1.7.7 的替代入口。
>
> 来源：FM1 §9.6 决策 A —— ASK-PANE 的 CLIM `accept-values` 表单在活窗不可用，
> 从 FM1 收口中移出，单独做一条线；FM1 收口不再把表单可用性当门槛
> （[FM1](2026-12-12-FM1-focus-pointer-model.md) §9.6/§9.7）。
>
> 目标：用一张**自绘的垂直表单**替换 `ask-pane` 的 CLIM `accept-values` 内容：
> 字段列表有稳定的 `form-cursor`、Tab/Shift-Tab/M-n/M-p/点击切换、Enter 提交、
> Esc/C-g 取消、必填/类型校验、IME 锚点跟随字段；非阻塞、仍然走焦点 binding 与
> 浮层生命周期，不再触发 `stream-accept` 崩溃。
>
> 非目标：通用 CLIM 表单库；完整 IME composition/候选窗；富文本/文件选择器等
> 复杂字段（先保留字符串/整数/布尔/路径的现有 `ASK-FIELDS` 子集）；把 CLIM
> `accept-values` 修好（不修，替换）。

---

## 0. 为什么另立

2026-12-12 的活窗 L3 实测（[FM1 §8](2026-12-12-FM1-focus-pointer-model.md)）：
ASK-PANE 打开后

- 只注册 1 个 query（`Name: `），多字段挤在一行；
- TAB 提示 “TAB is not bound”，M-n 被全局 help-link 绑定吃掉；
- 点击/输入不把焦点交给字段；取消时在 `stream-accept` 里崩溃；
- 重画时报 `output-record-count ... = 1` assertion。

这是 CLIM `accept-values-pane` 在非阻塞浮层+自管 port focus 组合下的结构问题，
不是再加一个 `:after` 能修的。FM2 S3 已决定「ASK-PANE 换自绘垂直表单，
`form-cursor` 由 manager 驱动」（见
[FM2](2026-12-12-FM2-global-focus-manager.md) §7.4）。FM1.7.7 已移出为本文。

## 1. 现状事实（2026-12-12 核对）

| 对象 | 位置 | 现状 |
| --- | --- | --- |
| `ask-pane` 类 | `code/gui/clim-esa/gui-layout.lisp:785` | 继承 `sheet-overlay-mixin` + `extensions:accept-values-pane`；表单内容由 `ask-pane-display` 调 `accept-values-pane-displayer` |
| 字段绘制 | `gui-layout.lisp:503` `%accept-field` / `:510` `ask-field-prompt` / `ask-field-value` | 每个字段走 `eikonal.clim:accept`（`stream-accept` 路径）；布尔/路径有特例 |
| 状态机 | `ask-pane-state`（`gui-layout.lisp:797`） | fields/done/result/cancelled/invalid/callback/timeout/displayer；非阻塞，`ask-pane-finish` 收值、关浮层、回调 |
| 焦点 | `ask-pane-focus-open/close`（`gui-layout.lisp:831+`） | modal binding 只拥有 port focus；字段序列已建 `list-navigable` + `form-cursor`（`code/focus/types.lisp:133`），但 Tab/字段切换没接 |
| 入口/API | `ask-pane`、`ask-pane-submit`、`ask-pane-close`、`ask-pane-result/cancelled/done-p` | 对外 API 稳定；`check-ask-pane` 12/0 覆盖打开/提交/取消/超时/校验/焦点 |
| 调用方 | `code/gui/clim-esa/chat/questions-ask.lisp`、`ask-pane` 的命令路径 | 单选/多选问题框走自定义 `displayer`（可点选项），不依赖字段 input；字段路径只用于自由文本/多字段表单 |

`check-ask-pane` 现在是离屏探针，**没有**覆盖“真实字段输入/切换”。活窗证据是
三张截图（`fm1-live-ask-pane.png` 等），没有入库的 L3 脚本。

## 2. 设计决定（先定，再实现）

### 2.1 表单模型

- 新增 `ask-form` 值对象：字段向量（name/prompt/type/default/value/error/
  required/validate）+ 当前字段 index + 状态。
- 字段类型先收 `string` / `integer` / `:boolean` / `:pathname`；其他类型仍可
  回落到现有 `accept` 单字段路径，但不作为本任务验收项。
- `form-cursor` 继续用 `eikonal.focus` 的 cursor（`code/focus/types.lisp`），
  navigable 是字段列表；移动 = `:field` 单位前后 + 首尾边界 `:exit`。

### 2.2 渲染与输入

- 自绘 pane：`display-function` 只画 label/value/焦点环/错误行/OK/Cancel；
  字段纵向一行一个，宽度按 pane 宽 clamp，超出截断（CJK 安全）。
- 输入：字段编辑不调用 `stream-accept`。用 pane 自己持有的行编辑状态
  （字符串 + caret index），键盘事件在 binding 的事件目标上处理；打印字符/
  Backspace/Delete/Left/Right/Home/End 走同一套。
- 焦点：`Tab`/`Shift-Tab`/`M-n`/`M-p`/点击字段 → `form-cursor` 移动 + 重画
  旧/新字段；`Enter` 提交（最后一个字段也提交），`Esc`/`C-g` 取消；
  `M-n`/`M-p` 优先于全局 help-link（binding 的 command table 要截住）。
- IME：port input context 的锚点跟随当前字段的 caret 矩形；失焦/关闭时 flush
  并清锚点（沿用 FM1.2 的 IME 锚点清理规则）。
- 重画：打开/关闭必须保持非阻塞浮层；字段切换只重画旧/新行 + 错误行，不整块
  `redisplay-frame-pane :force-p t`（做不到就记偏差）。

### 2.3 提交 / 校验 / 取消

- `Enter`/OK：收集字段值 → `:validate`（及 required）→ 失败则把错误写进字段
  状态、保持打开、焦点到第一个错误字段；成功调 `ask-pane-finish`。
- `Esc`/C-g/Cancel：`ask-pane-finish :cancel t`；**不得**进入
  `stream-accept` / `accept-values` 的 modal 循环，取消后 port focus 恢复。
- 超时/关闭 frame：沿用 `ask-pane-submit :cancel t`；回调只跑一次，done 之后
  不再接受输入。

### 2.4 与既有 API / displayer 的关系

- `ask-pane` 的签名、返回的 state、`ask-pane-submit`/`ask-pane-close`/
  `ask-pane-result`/`ask-pane-cancelled`/`ask-pane-done-p` 不变。
- 自定义 `displayer`（问题框单选/多选的可点选项）保持现有路径：整张表单由
  displayer 画，不走字段编辑；本任务只替换**字段表单**的默认 displayer。
- 不再 `(defclass ask-pane ... accept-values-pane)`；改为普通 pane +
  `sheet-overlay-mixin`（或保留类名、换父类），由 `handle-repaint`/显示函数
  自绘。

### F3.0 结果（2026-12-12，决定输入路径）

现状复核（沿用 FM1 §8 的活窗证据 + 本轮代码核对）：`ask-pane` 仍是
`accept-values-pane`，表单内容走 `accept-values-pane-displayer`；字段
提示/值由 `%accept-field`（`stream-accept`）绘制，字段序列已建
`list-navigable` + `form-cursor` 但没有 Tab/字段切换。活窗失败点：只注册
1 个 query、字段挤行、TAB 未绑定、M-n 被 help-link 吃掉、取消在
`stream-accept` 崩溃。

**决定**（F3.1 起按此实现）：

1. **不用 CLIM `input-editing-stream`，也不修 `stream-accept`**：字段输入走
   `ask-form` 自己的字符串编辑（F3.1 已提供 insert/backspace/delete/caret），
   渲染 pane 只读模型值。这样不会再触发 `stream-accept` 崩溃，也不与
   port focus 的单一写者冲突。
2. 表单状态仍是 `ask-pane` 的状态机（非阻塞、callback、timeout）；`ask-pane`
   对外 API 不变。
3. 键盘：Tab/Shift-Tab/M-n/M-p/点击 → `ask-form` 字段焦点；Enter 提交、
   Esc/C-g 取消；IME 锚点只对当前字段的输入行上报。
4. 旧 `accept-values` 字段路径保留给非默认 displayer/兼容路径，默认字段表单
   在 F3.5 迁移后不再走它。

### F3.1 结果（2026-12-12，字段模型 + FORM-CURSOR）

- 新 `code/gui/clim-esa/ask-form.lisp`（eikonal.editor.base，纯层无 CLIM）：
  - `ask-field`：name/prompt/type/default/value/caret/error/required/validate；
    构造时 caret 在默认值末尾。
  - 类型：`:string` / `:integer` / `:boolean` / `:pathname`（其它回落字符串）；
    解析、必填、整数合法性、`validate` 回调。
  - 编辑：`ask-form-insert-character` / `-backspace` / `-delete` /
    `-move-caret` / `-toggle-boolean`。
  - 焦点：`form-navigable`（capabilities :field、首/末边界 `:exit`）、
    `ask-form-goto-field/next/previous`、`ask-form-cursor`（form-cursor 的
    position = 字段下标）。
  - 校验/收集：`ask-form-validate`、`ask-form-result`、`ask-form-submit`
    （失败时焦点到第一个错误字段）、`ask-form-cancel`。
- 新探针 `dev/probes/check-ask-form.lisp`（**29/0**，纯层）：构造/编辑/
  布尔/字段切换/边界/cursor/校验/收集/取消。
- 注册 `run-all.sh` 与 README。
- 未做（F3.2 起）：自绘 pane/垂直布局、真实键盘/点击/IME 接线、提交/取消/
  超时接到 `ask-pane-finish`、调用方迁移、活窗 L3。


### F3.2 结果（2026-12-12，自绘 pane 与垂直布局）

- `ask-pane` 的父类从 `accept-values-pane` 改为
  `(sheet-overlay-mixin application-pane)`；`display-function` 是
  `ask-pane-display`（自定义 `:displayer` 仍可整张接管，兼容路径保留）。
- `ask-pane-draw`：背景、每个字段一行（提示 + 值、焦点环、文本 caret 线）、
  CJK 按像素宽度截断（`ask-pane-fit-text`，末尾 …）、第一条错误行、OK/Cancel
  两个按钮；`ask-pane-field-rows` / `ask-pane-button-rects` 同时供绘制与命中共用。
  `note-frame-ime-anchor` + `note-text-input-position` 跟随当前字段的 caret。
- 高度仍按字段数估算（每行 30px，与 `+ask-pane-row-height+` 一致）。

### F3.3 结果（2026-12-12，键盘/点击/IME 接线）

- **线程边界**：SDL 把键/指针事件分发到 port focus（ask-pane）的 **port 线程**；
  `dispatch-event` 的 ask-pane 方法只把事件包成 frame 的 function event
  （`QUEUE-FUNCTION-EVENT`），真正的编辑/重画在 frame 线程做。
- 键：可打印字符插入当前字段；Tab 下一个（SDL 合成的 Tab 带 SHIFT 位，按
  key-name 处理）；`ISO_Left_Tab`/`Backtab` 上一个；M-n/M-p；Backspace/Delete；
  Left/Right；Enter 提交；Esc 取消。SDL 的已提交文本在进入分发前已被翻译成
  带 `key-character` 的 key-press（本 fork 没有独立的 text-input 事件类），
  所以 `:TEXTINPUT` 走同一条 key-press 路径。
- 点击：字段行 → 字段焦点；OK/Cancel 命中矩形 → 提交/取消（坐标用
  `pointer-event-x/y`，合成事件时注意 native/sheet 变换）。

### F3.4 结果（2026-12-12，提交/校验/取消/超时）

- `ask-pane-finish` 改走 `ask-form-submit`：成功 → 结果 alist、关闭浮层、恢复
  输入焦点、回调、最后置 `done`；`enforce-validation` 为真且非法 → 留在表单，
  `display-message` 报错、焦点到第一个错误字段；不强制时按原始/解析值收集。
- 取消/超时仍走同一个 finish（`ask-pane-submit :cancel t`），回调语义与旧
  `accept-values` 路径一致；`ask-pane-close`（自定义 displayer 路径）不变。
- 新探针 `dev/probes/check-ask-form-pane.lisp`（**18/0**，离屏真 frame）：
  三字段垂直布局/按钮几何；SDL `Tab` + `:TEXTINPUT` 进字段；点击字段/OK；
  Enter 提交结果 name/count/note；Esc 取消；整数校验失败留在表单且焦点到错误
  字段；回调收到同一结果。注册 `run-all.sh`/README。

**偏差**

- **没有真实窗口 L3**（F3.6）：探针是离屏 frame；没有截图/像素断言，也没有
  WM 缩放、真实 IME composition、点击浮层外区域的验证。
- `ask-fields`（eikon 页面 inline 表单，`%ask-fields-once`）仍走
  `accept-values`/`stream-accept`；F3.5 只迁移了默认 `ask-pane` 字段表单。
- 自定义 `:displayer` 路径仍保留但没有生产调用方，未做像素验证。
- 没有 hover/焦点环动画；错误行只显示第一条错误。


### F3.5 结果（2026-12-12，调用方审计完成；accept-values 兼容路径保留）

- **所有 `ask-pane` 调用方都走默认字段表单**：`questions-ask.lisp` 的自由文本
  （`%open-question-pane` 无选项分支）与「自己写…」（`%open-custom-question-pane`）
  都只传 `:fields`，displayer 为 NIL → 新自绘路径；没有生产调用方用
  `:displayer`（兼容参数保留）。
- **ask-pane 内没有第二套字段绘制**：`%accept-field` / `ask-field-value` 只剩
  `%ask-fields-once`（eikon 页面 inline 表单）与 `ask`（单字符串）在用，它们不是
  ask-pane；`ask-pane-display` 只分派到 displayer 或 `ask-pane-draw`。
- `check-ask-pane` 12/0（提交/取消/超时/校验失败全过）；`check-ask-form-pane`
  18/0（自绘字段/键/点击/提交）。
- 偏差：`ask-fields` / `choose-one` / `choose-many` / `ask` **仍是同步
  accept-values/`stream-accept` 路径**（eikon 页面表单需要阻塞返回值）；没有
  迁移成 ask-pane 的异步回调形态。`:displayer` 兼容路径无生产调用方、未做
  像素验证。


### F3.6 结果（2026-12-12，Wayland 活窗 smoke + 截图；OS 键注入受阻）

**可复跑 harness（入库）**

- `dev/tools/live-ask.py`：连编辑器 dev eval socket（`repl.sock`），用
  `(:op :eval-frame)` 在活 frame 上打开 ASK-PANE（回调写结果文件），再通过
  `ASK-PANE-KEY-PRESS` 走**真实 key-press 处理**输入 Tab/字符/Enter，用
  `(:op :screenshot)` 抓 frame mirror。
- `dev/tools/live-ask.sh`：冷启动 `SDL_VIDEODRIVER=wayland` + 隔离
  `EIKONAL_STATE_DIR` 的真实窗口，等 socket，跑上面的脚本，`convert` PPM→PNG，
  退出时关窗。用法 `dev/tools/live-ask.sh [OUTDIR]`。

**实测（2026-12-12，GNOME Wayland 会话）**

- 冷启动窗口 1600×1300（日志 `Window shown`）；`EIKONAL_STATE_DIR` 完全隔离。
- 表单可见：Name（默认 `pane`，焦点环、caret）/ Note / OK/Cancel；
  截图 `2026-12-12-FM3-ask-pane-live-open.png`（Note 里是键入的 `hello`）。
- 键入 `hello`（Tab 到 Note + 5 个字符）→ Enter 提交，回调结果
  `(((:NAME . "pane") (:NOTE . "hello")) NIL NIL)`；提交后截图
  `2026-12-12-FM3-ask-pane-live-submitted.png`。
- 一次运行观察到 `重画窗格 ASK-PANE 出错 … DejaVuSans.ttf … is closed` 的
  **瞬态字体流 flake**（表单仍提交成功；重跑 harness 干净）。与 AGENTS.md 记录的
  frame/font 并发 flake 同类，未归因到表单逻辑。

**偏差**

- **OS 级键注入未成功**：`dev/tools/mutter-keys` 建 RemoteDesktop session 时
  `CreateSession` 返回 `Session creation inhibited`（同一天早先还能注入
  `Return`），所以本次没有物理键盘/鼠标矩阵。上面的键仍走 ASK-PANE 的真实
  key-press 处理与 frame 事件路径，但入口是 eval socket，不是合成器。
- 活窗未逐项跑 Esc/校验失败/超时/点击字段与按钮；这些由离屏探针
  `check-ask-form-pane`（SDL 键/指针事件）覆盖，不写成已活窗验证。
- 截图来自 `frame-screenshot`（mirror 拷贝），不是桌面 portal 截图。


## 3. 切片（每个切片一个提交，先红后绿）

### F3.0 可行性与现状探针（1 天）

- 写 `dev/probes/check-ask-form.lisp`：纯层/离屏断言现有 `ask-pane` 的字段
  count、`form-cursor`、Tab 焦点、提交结果；在旧代码上应能红（当前字段只有一个
  query / Tab 不切换）。
- Spike：在活窗里用最小自绘 pane 画 2 个字段、Tab 切换、输入字符，确认
  - 键盘事件在非阻塞 pane 上由谁收（frame command loop / pane handle-event）；
  - 需要哪些 port input-context/IME API；
  - `handle-repaint` 的坐标/裁剪。
- 退出：写清输入路径选择（自管行编辑 vs CLIM input-editing-stream）和风险；
  不改产品行为，或只加探针。

### F3.1 字段模型 + form-cursor（1 天）

- 新增 `ask-form.lisp`：字段 struct/构造、字符串/整数/布尔/路径的 edit/validate、
  `form-navigable`（`:field` 单位，move/activate/exit）、当前字段/错误状态。
- 纯层单测（`eikonal.focus/tests` 或 `dev/probes/check-ask-form.lisp`）：
  移动/边界/校验/值收集，不依赖 GUI。
- 退出：字段模型和 cursor 全绿；`ask-pane` 还没换渲染。

### F3.2 自绘 pane + 垂直布局（1–2 天）

- `ask-pane` 换父类/显示函数：纵向字段、label/value、焦点环、错误行、OK/Cancel；
  高度按字段数、宽度按 pane；CJK 截断。
- `check-ask-positive`：离屏 frame 打开 2–3 字段，断言绘制矩形/字段纵向排列/
  焦点环一屏只有一个。
- 退出：字段不挤行；旧 `accept-values` 路径不再被默认字段表单调用。

### F3.3 输入与焦点（2 天）

- 键盘：打印字符/Backspace/Delete/Left/Right/Home/End；Tab/Shift-Tab/M-n/M-p；
  点击字段；焦点事件只通过 binding 的 event-target 路由。
- IME 锚点跟随当前字段；失焦/关闭清锚点。
- 探针：`check-ask-form` 加 Tab/Shift-Tab/M-n/点击/输入/退格；活窗最小验证。
- 退出：字段输入/切换可用；`focus-port-writes` 不新增直写。

### F3.4 提交 / 校验 / 取消 / 超时（1 天）

- `Enter`/OK 收集 + validate + required；错误留在表单、焦点到第一个错误字段；
  成功 `ask-pane-finish`；`Esc`/C-g/Cancel 不崩、port focus 恢复；超时/关 frame
  回调只跑一次。
- 探针：`check-ask-pane` 的 invalid/cancel/timeout 组扩到自绘表单；活窗验证。
- 退出：取消/校验/超时全绿；`stream-accept` 不出现在字段路径。

### F3.5 调用方迁移与旧路径清理（1 天）

- `questions-ask.lisp` 的字段表单改走新默认；自定义 displayer 的选择框路径不回归；
  `ask-field-value`/`%accept-field` 只保留给非默认 displayer/兼容路径（或删除并
  记录）。
- 更新 `check-ask-pane` 12/0 基线到新路径仍 12/0（或按实际加项）。
- 退出：已有调用方全绿；没有第二套字段绘制。

### F3.6 活窗 L3 + 文档（1–2 天）

- 复用 FM1.7.6 入库的 Mutter RemoteDesktop 注入 helper：冷启动打开 ASK-PANE，
  逐字段输入、Tab/M-n/点击切换、Enter 提交、Esc 取消、校验失败、超时；截图。
- 记录 IME 锚点/字段矩形；`make focus-acceptance`/`test`/`smoke` 全绿。
- 本文件 §7 写结果；更新 tasks/README、documentation/README、CHANGELOG。
- 退出：活窗证据齐全，FM3 可 completed。

## 4. 验收判据（硬）

1. **非阻塞**：`ask-pane` 仍立即返回 state；frame 命令循环继续跑；超时/关 frame
   走 `ask-pane-submit`。
2. **字段焦点**：2+ 字段时 Tab/Shift-Tab/M-n/M-p/点击都能切换；任意时刻只有
   一个字段有焦点环；焦点切换后 IME 锚点在当前字段。
3. **输入**：打印字符/Backspace/Delete/Left/Right/Home/End 正确；CJK 宽度截断
   不越界；输入不进入 `stream-accept`。
4. **提交/校验**：Enter/OK 收集所有字段；validate/required 失败留在表单并显示
   错误；成功后 `ask-pane-result` 是 name→value alist。
5. **取消**：Esc/C-g/Cancel 不崩、不写结果、port focus 回到打开前；取消后不
   再接受输入。
6. **API 兼容**：`ask-pane`/`ask-pane-submit`/`ask-pane-close`/`ask-pane-result`/
   `ask-pane-cancelled`/`ask-pane-done-p` 行为不变；问题框自定义 displayer 不回归。
7. **静态**：字段路径不出现 `stream-accept`/`accept-values-pane-displayer`；
   port focus 只由 binding 写；无新增 `FM1-LEGACY` 直写。
8. **活窗**：冷启动 + 真实按键 + 截图通过（F3.6 矩阵）。

## 5. 风险与待决

1. **CLIM 输入路径**：自管行编辑需要自己处理字符/修饰键/IME；用 CLIM
   `input-editing-stream` 可能又把 `stream-accept` 带回来。F3.0 spike 先定。
2. **非阻塞 pane 的键盘归属**：frame command loop 与 pane `handle-event` 可能
   双重处理；必须走 FM1 的单一事件路由（binding event-target），不能另开循环。
3. **IME**：只保证锚点跟随与失焦清理，不承诺完整 composition/候选窗。
4. **字段类型**：先做 string/integer/boolean/pathname；其他类型暂走兼容回落，
   不在本任务验收。
5. **问题框 displayer**：与字段表单共用 `ask-pane` 状态机，改类/显示函数时不能
   把选择框路径改坏；`check-question-focus`/`check-ask-pane` 都要跑。
6. **活窗环境**：依赖 FM1.7.6 的 XWayland + Mutter 注入；若 helper 未入库，
   F3.6 先补。
7. **性能**：字段数通常 ≤5；只记录打开/切换延迟，不设门禁。

## 6. 拥有文件（预计）

- 新增：`code/gui/clim-esa/ask-form.lisp`（字段模型/navigable/编辑）、
  `dev/probes/check-ask-form.lisp`。
- 修改：`code/gui/clim-esa/gui-layout.lisp`（`ask-pane` 类/显示/入口/焦点接线）、
  `code/gui/clim-esa/chat/questions-ask.lisp`（如 API 需要）、
  `code/gui/clim-esa/eikonal.editor.asd`、`dev/probes/check-ask-pane.lisp`、
  `dev/probes/{README.md,run-all.sh}`、`Makefile`（按需）。
- 文档：本文件、`documentation/tasks/README.md`、`documentation/README.md`、
  `CHANGELOG.md`。
- 不碰：`code/focus/manager.lisp`（除确认 API 够用）、FM1 的 cursor 运动引擎、
  表格/数学 navigable（FM2 S4b/c）。

## 7. 结果（待填）

未开工。开工后记录：F3.0 的输入路径决定、每片提交、探针数字、活窗截图、
`stream-accept` 是否清零、偏差与阻塞。
