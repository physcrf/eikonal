# GM2 选择框统一与身份选择器

> 状态：`completed（待效果确认）`（2026-12-15，GM2.0–GM2.5 已收口；GM2.6 评估后 dropped）。
> 来源：作者 2026-12-15「给个规划，还有选择框也考虑一下（包括 lisp master 那个身份选择框）」。
> 前置：GM1 的阅读版式/选择框卡片，2026-12-15 的问题选择框（`15781173`）与自绘
> ASK 表单卡片。本任务只做「从列表里选」的界面；M-x 搜索语义、表单语义、
> persona 前缀与持久化格式都不改。
> 视觉基准：[问题选择框](../../code/gui/clim-esa/chat/questions-ask.lisp) 与
> [ASK 表单](../../code/gui/clim-esa/gui-layout.lisp) 的圆角卡片。

## 0. 一句话

用一套 **chooser card**（同一套卡片几何、主题颜色、键盘/鼠标和焦点规则）收口
「从列表里选一个/多个」：Agent 问题已有卡片，剩下的身份（顶栏的 `Lisp master`）、
主题、包、debugger restart 也走它。短动作/确认（如「保存/放弃/取消」）仍用
`menu-choose`，只修标签和阴影；不把所有场景硬塞进同一张卡。

## 1. 现状（2026-12-15，代码事实）

| 场景 | 入口 / 命令 | 当前机制 | 现状与缺口 |
| :--- | :--- | :--- | :--- |
| Agent 提问选项 | `%open-question-overlay` | 聊天 surface 的 overlay painter，`eikonal.focus` 的 list cursor + picker | 2026-12-15 已做成圆角卡、序号徽标/复选框、推荐 chip、选项说明、指针 hover；本任务的视觉基准 |
| 自由文本/字段表单 | `ask-pane` / `ask-pane-draw` | 自绘 overlay pane | 圆角卡、输入框、聚焦强调边、主/次按钮；不是「列表选择」，不动语义 |
| 身份（顶栏） | `ai-status-choose-persona` | `eikonal.clim:menu-choose`，`:label "身份"` | 菜单内容已是扁平圆角 + 悬停药丸；但 label 走 `labelling` → `label-pane` 的 `:groove` 边框，仍是旧方角描边；无卡片阴影、无身份说明、当前项只靠默认高亮 |
| 身份（M-x） | `com-chat-persona` | minibuffer + `:completions` | 同一份 persona 数据有第二套入口/外观；与顶栏菜单的行为和可发现性不一致 |
| 主题 | `read-theme-name`（`themes.lisp`） | `choose-one` → `accepting-values` | 仍是旧 inline 表单，不是 chooser card |
| 包安装/管理 | `read-package-name`（`packages.lisp`） | `choose-one` | 同上；仍是旧表单，长包名列表没有统一的卡片筛选布局 |
| debugger restart | `read-debugger-choice`（`debugger.lisp`） | `choose-one` | 同上；短列表也走旧表单 |
| 短动作/确认 | `ask-kill-modified-buffer`（`buffer-switch.lisp`） | `menu-choose` | 内容扁平淡入胶囊，但 label 同样经过 `labelling` 的 `:groove`；没有阴影 |
| 命令搜索 | smex 浮层 | `eikonal.smex` 独立浮层 | 已是现代圆角卡片；保留，后续只对齐视觉 token |
| 补全候选 | `complete-input` / minibuffer | CLIM `complete-input` | 不在本任务第一波；是否做成卡片另议 |

相关代码位置：

- 问题选择框：[questions-ask.lisp](../../code/gui/clim-esa/chat/questions-ask.lisp)；
  选项数据：[questions.lisp](../../code/gui/clim-esa/chat/questions.lisp)。
- ASK 表单：[gui-layout.lisp](../../code/gui/clim-esa/gui-layout.lisp)
  （`ask-pane-draw`、`choose-one`、`choose-many`）。
- 身份：[ai-status-bar.lisp](../../code/gui/clim-esa/ai-status-bar.lisp)
  （`ai-status-persona-menu-items` / `ai-status-choose-persona`）、
  [chat-persona-commands.lisp](../../code/gui/clim-esa/chat/chat-persona-commands.lisp)、
  [persona.lisp](../../code/chat/persona.lisp)。
- 主题/包/debugger：[themes.lisp](../../code/gui/clim-esa/themes.lisp)、
  [packages.lisp](../../code/gui/clim-esa/packages.lisp)、
  [debugger.lisp](../../code/gui/clim-esa/debugger.lisp)。
- 菜单 label 与旧边框：[menu-choose.lisp](../../../eikonal.clim/toolkits/clim/dialogs/menu-choose.lisp)
  （`invoke-with-menu` 的 `labelling` 分支）、
  [composition.lisp](../../../eikonal.clim/toolkits/clim/panes/composition.lisp)
  （`label-pane` 的 `:groove`）。

### 1.1 已知的暗色底问题（先钉住）

2026-12-15 的离屏暗色截图里：空聊天区打开再关掉选择框后，原本卡片所在的矩形
会留下白块；卡片开着时外侧 3px 阴影边也变成白边。排查时
`pane-background` / `medium-background` 都已经是暗色（`#0f1115`），所以不是
「主题没设到窗格」；问题在 surface 的局部重画/清除路径。任何新浮层都会踩到，
GM2.0 先做一个离屏暗色场景把它钉住并修掉，再往下做卡片。

## 2. 场景分工（不是所有东西都做成 chooser card）

| 意图 | 用什么 | 例子 | 备注 |
| :--- | :--- | :--- | :--- |
| 搜索命令/动作 | smex 浮层 | M-x | 保留当前行为；不并入选择框 |
| 从闭集里选一个/多个 | **chooser card** | 身份、Agent 选项、主题、包、debugger restart | 有说明/当前项/默认项/多选时用卡片 |
| 短动作或确认 | `menu-choose` | 保存/放弃/取消、后续短菜单 | 两项三项目不做大卡，但去掉旧 label 边框 |
| 字段/校验/自由输入 | ASK 表单 / accepting-values | 名字、数量、路径、校验 | 不是列表选择 |
| 只读一行输入 | minibuffer | 搜索词、命令参数 | 保持现状 |

判断规则：**「列表里有当前项/说明，并且选完返回一个值」→ 卡片；「当场执行一个
动作」→ 菜单；「填一组字段」→ 表单。** 不允许为了视觉统一把菜单/表单改成语义不同的卡。

## 3. 目标与非目标

### 目标

- 身份选择框（顶栏 `Lisp master` 与 `M-x chat-persona`）使用同一张卡片：当前身份有
  清晰标记，`auto（按页面）` 有说明，每个 persona 有一行摘要；键盘/鼠标结果和
  持久化语义不变。
- 主题、包、debugger restart 的列表选择走同一张卡；长列表能滚动/筛选。
- 卡片的外观只读主题语义名：`choice-card*` / `overlay-shadow` / 文字、强调色；
  浅色/深色都成立。
- 焦点、输入上下文与画布规则沿用现有：modal binding、`eikonal.focus` 的
  list cursor/picker、`open-overlay`/`close-overlay`、局部重画；打开不冻结 frame，
  关闭恢复原焦点。
- 每个切片有离屏图与探针证据；不新增门禁。

### 非目标

- 不改 persona 前缀、`chat-persona-names`、`chat-persona-from-name` 的解析与
  持久化格式；不开放自由文本 persona（闭集）。
- 不改问题选择框的答案值/键盘语义，不重写 M-x、ASK 表单和 minibuffer。
- 不做 tab/侧栏、不做 HiDPI/动画/毛玻璃（GM1 已定的边界继续有效）。
- 不把 CLIM 的通用 gadget 调色板/滚动条一并重做；那是另一条显示收口，见 §8。
- 不为选择框新增「确定/取消」大按钮：eikonal 继续键盘优先。

## 4. 设计

### 4.1 条目模型

卡片的输入是条目 plist 列表（具体访问器在 GM2.1 定），最小字段：

```lisp
(:label "Lisp master"                 ; 必有，显示用
 :value :lisp-master                  ; 返回给调用方的值
 :description "Eikonal 开发：先读约定，再直接查/改/跑" ; 可无
 :current-p t                         ; 当前选中项；画勾/标记
 :disabled-p nil
 :badge nil :chip nil :recommended nil) ; 复用问题框的徽标/chip 语义
```

- `:current-p` 表达「现在是什么」，不改变默认焦点；默认焦点仍由调用方给
  （身份默认聚焦当前项，主题/包默认聚焦当前项或第一项）。
- `:value` 与显示 label 分离：`auto`、`（推荐）` 这类显示加工不改返回值。
- 多选复用一个 `:chosen-p`/marks 模型；`choose-many` 的答案顺序保持现有规则。

### 4.2 卡片解剖与 token

沿用已经落地的选择框视觉，抽成一套 token/绘制：

| 部分 | 规则 | 主题语义名 |
| :--- | :--- | :--- |
| 卡片 | 圆角 12，表面色填充，1px 细边；右下 3px 预混合阴影 | `choice-card` / `choice-card-border` / `overlay-shadow` |
| header | 可选 eyebrow（`身份`/`主题`）+ 粗体标题；不显示长文案 | `default` / `shadow` |
| 行 | 高 34；带说明的行 48；选中/悬停为圆角 pill | `choice-selected` / `choice-selected-border` |
| 徽标/复选 | 20px 方徽标或 16px 复选框；多选打勾 | `choice-badge*` / `accent` |
| 推荐 chip | 标签旁小号 chip；放不下不画 | `choice-chip*` |
| 底部 | 键盘提示一行；多选多「空格 勾选」 | `shadow` |
| 字体 | UI 字族；标题粗体；说明/提示小一号 | 现有 UI text style |

几何/字号从问题选择框的常量和函数抽出，不在每个调用点重写。卡片绘制
不主持焦点和事件；由宿主管。绘制接口至少接收
`(stream rect items selection scroll &key filter)` 这类数据，返回/更新由宿主决定。

### 4.3 交互

- 单选：↑/↓/Home/End 移动，Enter 确认，Esc/C-g 取消；指针经过移动高亮，点击确认。
- 多选：Space 勾选，Enter 确认，Esc 取消；答案顺序按条目顺序（与现有 `choose-many` 一致）。
- 数字键 `1-9` 可选（问题框已有；身份/主题也适用），但超过 9 项时不假装有直选。
- 长列表（包）需要滚动；GM2.3 再加**类型筛选**（输入字符缩小列表），不改变回车选中
  的语义；筛选为空的提示一行。
- 当前项用 `✓` 或徽标标记；不把「当前」当成「推荐」。
- 关闭后焦点回到打开前的 pane；不把焦点锁死在浮层上。沿用
  `:question`/`:mx` 的 modal binding 方案，kind 建议新增 `:chooser`（新增时同步
  `eikonal.focus` 的 modal 列表与相关探针）。

### 4.4 入口与数据

**身份**：

- 一个函数（建议 `choose-chat-persona`）供两处调用：顶栏身份 label 的 translator
  与 `com-chat-persona`。两者都先打开卡片，选完调用同一条
  `setf (chat-session-persona …)` + `chat-store-note-change` + 刷新顶栏路径。
- 条目：`auto`（说明：按当前页面推断；推不出用部署默认）+ 全部登记 identity；
  每项一行摘要。摘要是 UI 文案，不进入 system prompt；若放进 persona 注册表，
  增加只读 accessor，不改现有五元组的前三格与持久化格式。
- 当前项来自 `chat-session-persona`（NIL 对应 `auto`）；默认焦点放在当前项。
- `com-chat-persona` 仍保留命令名/键位；不再在 minibuffer 里敲名字（或保留
  `read-minibuffer-line` 作为无 frame/脚本调用时的回退，由 GM2.2 拍板）。

**主题/包/debugger**：

- 不直接让旧 `choose-one` 改变返回值/校验语义；新增
  `choose-from-list`（名字可在 GM2.3 定）给这三处调用，内部可选走卡片；
  `choose-one`/`choose-many` 继续留给 typed `accepting-values` 和离屏探针。
- 主题条目显示名称 + 状态/说明；包条目至少名称，长列表可筛选；restart 条目保持
  `debugger-choice-options` 的标签/返回值映射。

**短动作菜单**：

- 身份改为卡片后，`menu-choose` 仍服务「保存/放弃/取消」等确认；给 label 一条
  不经过 `labelling` groove 的现代写法（label 画在卡片 header 内或作为卡片标题），
  加上 `overlay-shadow`，并保证默认项高亮仍存在。`menu-choose` 不承担说明/
  多选/筛选，那些是 chooser card 的职责。

### 4.5 宿主与重画

- 问题选择框继续用聊天 surface 的 overlay painter（它需要和转录同一次绘制、
  防闪）；身份/主题/包走现有 `ask-pane` 同类的 overlay host（rack 上方的非阻塞
  overlay），不新造第二套模态栈。共享的是**绘制与几何**，不是宿主生命周期。
- 打开：`open-overlay` 登记生命周期 + modal binding；关闭：`close-overlay`
  恢复焦点；重画只做卡片矩形（沿用问题框 `%question-overlay-repaint` 的口径），
  不能因为卡片变化整段重画转录区。
- 暗色 backdrop 见 GM2.0；卡片绘制/清除都必须覆盖阴影外沿，不露白。

## 5. 切片与顺序

| 切片 | 优先级 | 内容 | 验收 / 证据 |
| :--- | :--- | :--- | :--- |
| GM2.0 暗色空区局部重画 | P0（深色主题的前置） | 先复现空聊天区打开/关闭卡片后白块；查 surface 局部重画/清除路径的底色；加离屏暗色场景并修掉 | 暗色离屏：开/关后原卡片矩形无白块、无 3px 白边；仍只重画卡片矩形，不整段重画 |
| GM2.1 共用 chooser 卡片壳 | P0 | 抽出条目模型、几何/绘制 token、行/徽标/chip/说明/底部提示；先不改现有界面的值/焦点语义；问题选择框作为视觉金标 | 新卡片离屏组件图浅/深色；与问题框同几何；探针验证不改变 `eikonal.focus` 的 cursor 行为 |
| GM2.2 身份选择框（含 Lisp master） | P0 | 顶栏身份 label 与 `M-x chat-persona` 合并到同一卡片；当前项标记、auto 说明、persona 摘要；保留持久化/下一回合生效 | 身份 light/dark 图；点击/键盘选择、Esc、焦点恢复、persona 写回；`chat-persona` 探针 |
| GM2.3 choose-one 调用点迁移 | P1 | 主题/包/debugger restart 改走 chooser card；长列表滚动/筛选；保留旧 `choose-one` 回退 | 主题/包/restart 记录图；返回值和取消语义探针；长列表滚动/筛选 |
| GM2.4 menu-choose 标签/短动作菜单 | P1 | 去掉 `labelling` → `label-pane :groove` 的旧方框；label 画进卡片；补阴影；保留默认项高亮 | save/discard/cancel 截图；菜单 label 没有旧 groove；现状长 label 不破版 |
| GM2.5 视觉收口 | P2 | 问题框/身份卡/M-x/ASK 共用的 token 对齐；问题框按 GM2.1 壳迁移；若 M-x 可复用则只换壳不改模型 | 三处浅/深色并排图；无行为 diff；问题框重画范围不退化 |
| GM2.6 补全候选 | P2 / 可 dropped | 评估 minibuffer `complete-input` 候选是否做成紧凑卡片；不做也不算未完成 | 一张评估记录；没有结果就 dropped 留档 |

顺序建议：**GM2.0 → GM2.1 → GM2.2** 先开窗；GM2.2 是作者点名的身份选择框。
GM2.3/GM2.4 可在 GM2.1 后并行（文件边界见 §6），但开窗前先约定共享 token 和
绘制协议。GM2.5 放在最后，避免先重构问题框再返工。

### 5.1 已落切片记录

#### GM2.0 暗色空区局部重画（2026-12-15）

- 根因：主题应用只改了 pane 的槽和输出流的颜色访问器；窗格真正的永久 CLIM medium
  仍是创建时的白底。damage 队列擦底用的是这个永久 medium，于是选择框矩形外侧
  3px 阴影边发白，关闭后整块卡片区域被擦成白底。
- 改法：
  - `eikonal.clim/toolkits/clim/panes/construction.lisp`：`pane-foreground` 改为
    accessor；`(setf pane-background/pane-foreground)` 后同步窗格的真实 sheet medium
    （不是输出录制流的临时 context medium）。
  - `code/gui/clim-esa/theme.lisp`：主题换色同时写 `pane-foreground`，让默认文字墨色
    与底色一起跟主题。
- 证据：
  - 新增 `dev/probes/check-dark-card-repaint.lisp`（7 检查）：暗色离屏 frame 打开／
    关闭提问卡片，检查永久 medium 底色、damage 擦底色、关闭后底色。
  - 父提交（本切片改法反向应用）：4/7 失败（doc/chat medium 白、开关卡片擦底色
    `(1.0 1.0 1.0)`、关闭后仍白）；修复后 7/0，`@@@ 检查：检查数 = 7，失败数 = 0`。
  - 回归：`check-question-overlay-repaint` 13/0、`check-question-focus` 48/0、
    `check-theme-fonts` 26/0、`check-ask-form-pane` 18/0；`make test-fast` 539/0。
  - 暗色实窗截图（修复后）：`.dsh-scratch/gm2-debug-open.png`、
    `.dsh-scratch/gm2-debug-closed.png`（卡片外无白边、关闭后无白块）。
- 未做：切片的截图证据当前在 `.dsh-scratch`，未入库；GM2.1 继续抽共用卡片壳。

#### GM2.1 共用选择卡壳（2026-12-15）

- 新文件 `code/gui/clim-esa/chooser-card.lisp`（`eikonal.editor.base`）：条目 plist
  访问器、行高/卡片高/行矩形/可见区间/ensure-visible、主题色与字体、行/徽标/复选框/
  说明/当前与推荐 chip/底部提示的绘制；`DRAW-CHOOSER-CARD` 自己不碰焦点和状态。
- `questions-ask.lisp` 的 `%QUESTION-OVERLAY-DRAW-CARD` 改为把 cursor/marks/picker
  投影给共用壳；问题框的焦点、按键、答案值语义未动，视觉金标现在直接由共用壳绘制。
- `dev/probes/check-chooser-card.lisp`：17 检查 0 失败（与问题框常量一致、行高、
  卡片高、行矩形/命中互逆、可见区间、ensure-visible、访问器、chips 顺序、空列表、
  问题行直接投影）。
- 问题框回归：`check-question-overlay-repaint` 13/0、`check-question-focus` 48/0、
  `check-question-ask` 2/0、`check-question-choice` 6/0；`check-dark-card-repaint` 7/0。
- 组件图（离屏，明/暗）：`.dsh-scratch/gm21-card-light.png`、
  `.dsh-scratch/gm21-card-dark.png`（title/说明/当前+推荐 chip/禁用项）。
- 注意：占位行高与问题框旧常量数值相同；以后改金标要同时跑问题框探针。

#### GM2.2 身份选择卡（顶栏 + M-x）（2026-12-15）

- 新文件 `code/gui/clim-esa/chooser-pane.lisp`：非阻塞 `chooser-pane` overlay（挂在
  迷你缓冲上方 rack，沿用 ask-pane 的 modal focus 宿主）、list cursor/picker 选中与
  滚动、回车/Esc/空格/数字/Home/End、指针 hover/点击、输入筛选、禁用项不提交，
  `CHOOSE-FROM-LIST` 统一入口（回调 `(value cancelled)`；多选按条目顺序）。
- `eikonal.focus` 的 modal kind 表加入 `:chooser`；身份选择 binding 用
  `:kind :chooser`。
- `persona.lisp`：新增只读 `CHAT-PERSONA-SUMMARY`（独立表，不改 `+CHAT-PERSONAS+`
  前三格与持久化；摘要不进入 prompt）；`eikonal.chat` 导出。
- `ai-status-bar.lisp`：`chat-persona-choice-items` / `choose-chat-persona`；顶栏菜单
  改为身份卡（无 overlay rack 时保留旧 menu-choose 回退）；当前项带“当前”chip，
  默认高亮当前项；选完写回 `chat-session-persona`、调用
  `chat-store-note-change`、刷顶栏、下一回合生效。
- `chat-persona-commands.lisp`：M-x chat-persona 先走同一张卡；无 frame/rack 时保留
  minibuffer 名称输入回退（含中文别名解析）。
- 证据：
  - `dev/probes/check-chooser-pane.lisp` 17/0（打开/默认项/:chooser overlay 与 binding/
    port 焦点/↓/Enter/Esc/焦点恢复/多选空格/筛选/禁用项）。
  - `dev/probes/check-chat-persona.lisp` 12/0（M-x 与顶栏同一张卡、当前项、写回、
    `chat-store-note-change` 计数桩、取消不改、焦点恢复；临时 session，不落盘）。
  - `check-focus-manager` 33/0、`check-overlay-adapter` 3/0；`make test-fast` 539/0。
  - `check-chooser-mouse` 5/0：混合行高（34/48）悬停/点击命中 row-rect；顶栏身份卡贴在
    状态栏下方左侧（anchor）；连续 motion 合并；暗色卡外白圈已在 graft 后重设主题底色修掉。
  - 身份卡明/暗图：`.dsh-scratch/gm22-identity-light.png`、
    `.dsh-scratch/gm22-identity-dark.png`。
- 后续：GM2.3 主题/包/debugger 调用点、GM2.4 menu-choose label、GM2.5 视觉收口与 GM2.6 评估见下。

#### GM2.3 choose-one 调用点迁移（主题/包/debugger，2026-12-15）

- `themes.lisp`：`theme-choice-items` / `choose-theme-and`；load/disable/describe 三个命令
  在有 overlay host 时打开共用卡片（带筛选、状态+说明、当前主题标记），回调执行原动作；
  `read-theme-name` 与旧 choose-one 保留给无 host/探针回退。
- `packages.lisp`：`package-choice-items` / `choose-package-and`；install/load/unload/delete/
  upgrade/describe 六个命令迁到卡片（长列表筛选），`read-package-name`/choose-one 保留回退。
- `debugger.lisp`：`read-debugger-choice` 从 worker 线程走新增的
  `choose-from-list-sync`（frame 线程开卡、worker 等结果）；返回值/取消映射保持旧语义
  （索引、:ABORT、:RETRY）；`auto-submit` 探针与无 frame 仍走 choose-one。
- `chooser-pane.lisp`：补同步适配、筛选模式下数字键走筛选（不再直选）、建卡后重设主题
  底色；同批工作树还加了 pointer-motion 合并与 anchor 定位支撑（身份入口使用）。
- 证据：
  - 新增 `dev/probes/check-chooser-migration.lisp` 18/0：主题卡片条目/筛选/回调/取消；
    100 项包列表 viewport 截断、End 滚动、筛选、取消；debugger worker 选出 restart 1、
    Esc 返回 :abort。
  - `check-debugger-choice` 4/0；`check-menu-filter` 6/0；`check-chooser-pane` 17/0；
    `check-chat-persona` 12/0；`make test-fast` 539/0。
  - 注意：`dev/probes/check-ask.lisp` 在本 checkout 因 `ASK-FIELD-PROMPT` 不在
    `EIKONAL.EDITOR.BASE` 导出面里停在加载，属既有缺口，与 GM2.3 改动无关。

#### GM2.4 menu-choose 标签/短动作菜单（2026-12-15）

- `eikonal.clim/toolkits/clim/dialogs/menu-choose.lisp`：
  - `menu-pane` 加 `label`；标题用粗体画进卡片 header（与条目同字号），标题区占行高；
    `invoke-with-menu` 不再用 `labelling`/`label-pane` 包容器，旧 `:groove` 方框消失。
  - 卡片右下加 3px 预混合伪阴影（按背景明暗取黑/浅混合，对应 overlay-shadow 语义）。
  - 顺带修掉默认项高亮的旧坐标问题：presentation record 在 item-list 布局前读到的是
    局部包围盒，highlight 药丸画在菜单左上角；现在在 drawer 完成后用最终 record 坐标。
- 证据：
  - 新增 `dev/probes/check-menu-label.lisp` 12/0：菜单层级无 label-pane；label 绑定在
    menu-pane；默认项 bbox = Cancel 条目位置；阴影色不同于底色；长 label/无 label 不退化；
    有标题时默认项整体下移（header 占位）；Esc 返回 NIL。
  - `check-menu-filter` 6/0；`make test-fast` 539/0。
  - 明/暗/长 label 图：`.dsh-scratch/gm24-menu.png`、`gm24-menu-dark.png`、
    `gm24-menu-long.png`。

#### GM2.5 视觉收口（2026-12-15）

- 问题选择框已在 GM2.1 改为共用卡片壳绘制；身份卡、ASK 表单与共用壳都从同一组主题
  语义脸取色（choice-card / choice-selected / choice-badge / choice-chip / accent /
  overlay-shadow 等）和 UI 字体 token；ASK 表单行为与字段语义未改。
- M-x（smex）保留自己的增量绘制浮层与 `completion-overlay` 语义脸：它的高频局部重画
  与候选模型独立，强套 chooser card 会改模型/性能；只做评估，不改壳。
- 证据：
  - 问题框 `check-question-overlay-repaint` 13/0、`check-question-focus` 48/0；
    身份卡 `check-chat-persona` 12/0；ASK `check-ask-form-pane` 18/0；smex
    `check-smex-core` 33/0、`check-smex-provider` 26/0、`check-smex-focus` 11/0。
  - 明/暗并排素材：`.dsh-scratch/gm25-question-open-eikonal-light.png` /
    `gm25-question-open-eikonal-dark.png`、`gm22-identity-light.png` /
    `gm22-identity-dark.png`、`gm25-ask-light.png` / `gm25-ask-dark.png`。
- 未做：未把 smex 的 completion-overlay token 强迁到 choice-card；保留其现有行为与性能。

#### GM2.6 补全候选评估（dropped）

- 结论：minibuffer `complete-input` 候选是「边输入边缩小、Tab 循环」的补全语义，
  不是闭集 chooser；改成 chooser card 会复制候选模型并改变 typed-argument 的输入
  上下文。评估后 **dropped**，保留现有 CLIM complete-input；不计为未完成。

## 6. 文件与归属

| 关注点 | 文件/层 | 改什么 |
| :--- | :--- | :--- |
| 列表焦点/选择状态 | [focus/picker.lisp](../../code/focus/picker.lisp)、[focus/manager.lisp](../../code/focus/manager.lisp) | 沿用 list cursor / picker / 事务；需要新 binding kind 时才动 |
| 共用卡片绘制/几何 | GM2.1 落点：先评估 `eikonal.clim`（GUI 机制，颜色由调用方提供）或 `eikonal.editor.base`（主题感知） | chooser 绘制接口与 token；不反向依赖 eikonal |
| 问题选择框 | [questions-ask.lisp](../../code/gui/clim-esa/chat/questions-ask.lisp) | GM2.5 才迁到共用壳；GM2.2 以它为视觉参照 |
| 身份入口 | [ai-status-bar.lisp](../../code/gui/clim-esa/ai-status-bar.lisp)、[chat-persona-commands.lisp](../../code/gui/clim-esa/chat/chat-persona-commands.lisp) | 顶栏 translator + `com-chat-persona` 共用卡片入口；persona 摘要来源 |
| persona 数据 | [persona.lisp](../../code/chat/persona.lisp) | 仅加只读摘要/访问器（若采用注册表方案）；不动前缀、名字、解析 |
| 主题/包/debugger | [themes.lisp](../../code/gui/clim-esa/themes.lisp)、[packages.lisp](../../code/gui/clim-esa/packages.lisp)、[debugger.lisp](../../code/gui/clim-esa/debugger.lisp)、[gui-layout.lisp](../../code/gui/clim-esa/gui-layout.lisp) | 调用点迁到 chooser；旧 choose-one 保留 |
| 短动作菜单 | [menu-choose.lisp](../../../eikonal.clim/toolkits/clim/dialogs/menu-choose.lisp)、[composition.lisp](../../../eikonal.clim/toolkits/clim/panes/composition.lisp) | label 绘制不进 groove；菜单阴影；默认高亮不退化 |
| 主题色 | [theme.lisp](../../code/gui/clim-esa/theme.lisp)、[faces-builtin.lisp](../../code/theme/faces-builtin.lisp)、三套内置主题 | 需要新 chooser 语义 face 时在这里登记 |
| 探针/图 | `dev/probes/`、`dev/repro-shot.lisp` 或新截图脚本 | 每个切片前后图与可计数断言；不放门禁 |
| 文档 | 本页；如新增通用机制，再补 `documentation/clim-foundation.md` 的归属表 | 不把实现细节抄进 README |

## 7. 风险与回退

- **语义被卡片改掉**：身份/主题/包/restart 的返回值、取消值、默认值和 `auto`
  哨兵必须与旧路径逐项对比；身份仍写回同一个 `chat-session-persona` 并调用
  `chat-store-note-change`。
- **焦点/输入上下文竞态**：沿用现有 modal binding 与 event-target；卡片打开期间
  不受 `port-keyboard-input-focus` 的旧快照影响；关闭必须恢复原焦点。
- **性能/重画范围**：卡片只 damage 自己的矩形；不能退回整段转录区重画。
  长列表滚动/筛选不能每次整表重画（可按可见行/卡片矩形 damage）。
- **menu-choose 改动影响别的菜单**：label 改变只动 `invoke-with-menu` 的 label
  分支；保留旧行为回退，save/discard 与所有 `menu-choose` 调用都要回归。
- **暗色主题**：GM2.0 未修前，新卡片在暗色空区会出现白边；这是前置依赖，
  不要用「把卡片变回白色」掩盖。
- **数据耦合**：persona 摘要若放进 `eikonal.chat`，不能把 UI 语言写进 prompt
  前缀/持久化数据；accessor 只读。
- **不新增门禁**：探针/截图按现有手工验证模式运行。

## 8. 不在本任务、但已见到的显示债

- CLIM 自带滚动条/通用 gadget 调色板固定浅色（`*scrollbar-track-color*` 等）；深色
  主题下滚动条等仍是浅色。建议另开一条「CLIM gadget 调色板/滚动条」任务，不塞进
  GM2。
- 文档滚动条的注释写的是「4px 圆角 thumb、悬停/拖动变粗」，实际现在由
  `thin-scroll-bar-pane` 画成平直槽/方块，也没有跟主题走；`document-surface-scroll.lisp`
  目前还有未提交的改动，动手前先和那条线对齐。
- 顶栏身份 label、权限盾牌、错误计数和底栏错误数都是可点的 presentation，但没有
  hover 提示（身份 label 尤其应当看得出能点）；可考虑并进 GM2.2，或单开入口反馈切片。
- `M-x` 目前明确是键盘-only：鼠标只负责把焦点交回迷你缓冲，hover/点击选行在
  2026-12-08 因坐标来源不一致被取消。要加回鼠标选择，先修事件坐标，再决定是否确认。
- 面板分隔/抓取槽的普通与 hover 线色仍写死灰度（`windows-layout.lisp` 的
  `panel-separator-line-ink`），深色主题下 hover 反而变暗；应改为
  `border-subtle`/强调色等语义 face。`hseparator-pane` 的 `+gray+` 同样是旧写死色。
- minibuffer 的消息/提示仍是底边一整条纯文本；可考虑空闲折叠、短暂消息用浮层卡
  或轻提示，而不是永久占一行白的。
- 问题选择框的 `:detail` 文本、ASK 按钮的 hover/pressed 态、菜单阴影的完全统一
  可随 GM2.4/GM2.5 顺带评估，但不是本轮第一目标。
- HiDPI/桌面缩放继续按 GM1 的明确边界不做（环境变量手动档保留）。

## 9. 需要作者拍板

1. 第一窗就做 **GM2.0 → GM2.1 → GM2.2**（先把身份选择框做出来），还是先跳过
   暗色底只做身份卡片？（推荐前者，否则暗色下新卡片会有白边。）
2. persona 的一行摘要放 `eikonal.chat` 的 persona 注册表（加只读 accessor）还是
   放 UI 层常量表？（推荐前者/保持单一数据源；只读隔离。）
3. 主题/包/debugger 是否在同一任务窗口一起迁，还是身份做完后再开
   GM2.3？（推荐身份先验收，GM2.3 另开窗。）
4. `com-chat-persona` 迁到卡片后，是否保留 minibuffer 作为无 frame/脚本回退？
   （推荐保留回退，交互入口只留卡片。）
