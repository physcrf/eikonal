# MD1 统一详情组件与协议（上列表、下详情）

> 状态：`completed`（待效果确认）（2026-12-21 立案、同日待定点按推荐确认并完成
> MD1.1/MD1.2；MD1.3 仍为未承诺后续）。
> 来源：作者 2026-12-21 指出「上面是选项、下面显示详情」在思考、dired、list-chats 等多处反复出现，问这些部件是否应该统一；讨论后拍板「统一组件和协议」，要求把详细规划写进 tasks。
> 决策（2026-12-21，按推荐）：dired 高度保持当前 0.40；list-chats 保留 TAB 展开、底部只放概览；思考步骤列表不承诺，现有任务卡/实时窗不动。
> 范围：抽出共享的详情宿主与选择/详情协议，统一详情面板的挂载、高度/布局、重画、关闭与视觉卡片；dired 先迁移为第一个客户（界面不变），list-chats 第二个客户；思考步骤列表留作未承诺后续。列表本体（dired document surface、`*Chats*` 缓冲区、聊天转录投影）保持各自实现。
> 不做：把三类列表合成一个控件、用模态 chooser 替换页面列表、合并临时页的两套壳、改 document/排版/滚动热路径。
> 相关：[dired-info.lisp](../../code/gui/clim-esa/dired-info.lisp)、
> [dired.lisp](../../code/gui/clim-esa/dired.lisp)、
> [gui-layout.lisp](../../code/gui/clim-esa/gui-layout.lisp)、
> [windows-layout.lisp](../../code/gui/clim-esa/windows-layout.lisp)、
> [temporary-window.lisp](../../code/gui/clim-esa/temporary-window.lisp)、
> [chat-list.lisp](../../code/gui/clim-esa/chat/chat-list.lisp)、
> [chat-list-fold.lisp](../../code/gui/clim-esa/chat/chat-list-fold.lisp)、
> [chat-task-header.lisp](../../code/gui/clim-esa/chat/chat-task-header.lisp)、
> [chat-live-pane.lisp](../../code/gui/clim-esa/chat/chat-live-pane.lisp)、
> [chat-fold-state.lisp](../../code/gui/clim-esa/chat/chat-fold-state.lisp)、
> [fold.lisp](../../code/chat/fold.lisp)、
> [chooser-card.lisp](../../code/gui/clim-esa/chooser-card.lisp)、
> [chooser-pane.lisp](../../code/gui/clim-esa/chooser-pane.lisp)、
> [dired.md](../dired.md)、[chat.md](../chat.md)。
>
> 待定点已定（见 §2）；实现与验证记录见 §5。

## 0. 一句话

「上列表、下详情」共用的是**详情宿主、协议与视觉**，不是列表：列表照旧各用 dired document surface / `*Chats*` 缓冲区 / 聊天投影；详情只做一份 `detail-source` 协议和一个可挂到编辑列底部的宿主。先无损迁 dired，再让 list-chats 用上；思考步骤列表不在本任务承诺内。

## 1. 现状（2026-12-21）

### 1.1 dired：已有一份宿主 + 详情，但接线散在四处

- 详情画在 [dired-info.lisp](../../code/gui/clim-esa/dired-info.lisp) 的 `dired-info-pane`/`display-dired-info`：目录统计、选中条目的权限/大小/时间/类型、目录内容预览（最多先取 400 个名字，按目录 mtime 缓存）。
- frame 槽 `frame-dired-info-pane` 在 [gui-layout.lisp](../../code/gui/clim-esa/gui-layout.lisp)；布局在 [windows-layout.lisp](../../code/gui/clim-esa/windows-layout.lisp) 多处特判（预摆 surface 的高度、改空间要求、放置）；关闭临时 document 页时 [temporary-window.lisp](../../code/gui/clim-esa/temporary-window.lisp) 直接调 `dired-info-teardown`；打开/刷新由 [dired.lisp](../../code/gui/clim-esa/dired.lisp) 调 `dired-info-ensure` / `dired-info-refresh`。
- 高度策略在 `dired-info-height-for`；文件头/函数文档串写 32%，实现是 0.40，上下限注释与当前常量也不一致。已定：迁移保持现行为（0.40 与现有上下限），修正注释/文档，不改比例。
- 选择来自 dired session 的光标加 `entry-spans`（`dired-info-selected-entry`）；稳定 key 可用条目路径（或名字+路径）。
- `dev/probes` 没有直接引用 `dired-info` 的探针；dired 的导航/命令另有 [check-cursor-motion.lisp](../../dev/probes/check-cursor-motion.lisp)、[check-dired-confirm.lisp](../../dev/probes/check-dired-confirm.lisp)、[check-dired-paths.lisp](../../dev/probes/check-dired-paths.lisp)。

### 1.2 list-chats：有列表、无底部详情

- `*Chats*` 是只读缓冲区的整页临时窗口（[chat-list.lisp](../../code/gui/clim-esa/chat/chat-list.lisp) 的 `chats-render` / `chats-show`），当前行→会话由 `chats-current-session` 与渲染时记下的 `:chats-line-sessions` 给出。
- 目前没有底部详情，只有 TAB 行内展开（[chat-list-fold.lisp](../../code/gui/clim-esa/chat/chat-list-fold.lisp) 的 `chats-expanded-p` / `chats-child-lines`），子行是消息预览（`chats-message-preview-lines`）。
- 若做「上列表、下详情」，挂载/高度/卸下会再抄一遍 dired 的接线；这正是需要通用宿主的地方。列表键位（`:heading`）与折叠状态原样保留。
- 已有 [check-chats-navigation.lisp](../../dev/probes/check-chats-navigation.lisp) 覆盖清单导航；没有详情覆盖。

### 1.3 思考：现在是 live 组合，不是选择器

- 现在聊天列上方是任务卡（[chat-task-header.lisp](../../code/gui/clim-esa/chat/chat-task-header.lisp)，随回合状态显示当前任务/思考中），下方是实时思考/回答窗（[chat-live-pane.lisp](../../code/gui/clim-esa/chat/chat-live-pane.lisp)，只画最新几行，流式期间直画 + 节流）。两者都由 live 状态驱动，没有「选中项」，不属于本协议的详情客户。
- 过程组（思考 + 工具调用/结果）在转录里是可折叠块（[chat-fold-state.lisp](../../code/gui/clim-esa/chat/chat-fold-state.lisp)），投影见 [fold.lisp](../../code/chat/fold.lisp) 的 `chat-transcript-items`；若要做「本回合步骤列表 + 选中步骤详情」，它才是第三种 master-detail 客户。
- 关键差别：选择需要稳定 key（消息对象 `eq`，过程组用首条消息；不能用显示下标/节点下标）；流式时默认跟随最新、用户一主动移动就钉住；与过程组折叠、`CHAT-LIVE-PANE` 的分工需要先定。
- 本次决定：保留现状（任务卡 + 实时窗），不把当前状态硬套详情宿主；步骤列表只留在「未承诺后续」，等前两个客户落地后再确认。

### 1.4 可复用的边界

- 视觉：dired/chats 已共用 `choice-card` / `choice-card-border` / `choice-selected` / `list-chip` / `surface-1` 等 theme token（见 [dired.md](../dired.md) 的「现代卡片」）；dired-info 的圆角卡壳可抽成共享绘制。
- [chooser-card.lisp](../../code/gui/clim-esa/chooser-card.lisp) 是「从闭集里选」的行模型/几何/绘制；[chooser-pane.lisp](../../code/gui/clim-esa/chooser-pane.lisp) 是带回调的模态浮层宿主。页面列表要光标/滚动/搜索/保留上下文，不走模态浮层；只共享视觉与 token。
- 临时页有两套壳：[temporary-window.lisp](../../code/gui/clim-esa/temporary-window.lisp) 的 buffer 临时窗口（chats）与临时 document 页（dired）；本任务只要求详情宿主经通用入口挂载/卸下，暂不合并壳本身。

## 2. 目标与非目标

目标：

- MD1.1 抽出 `detail-source` 协议与 `detail-pane` 宿主，dired 作为第一个客户无损迁移；布局、关闭路径不再出现 `dired-*` 特判。
- MD1.2 list-chats 用同一宿主显示选中会话详情；列表键位/折叠行为不变。
- 思考步骤列表（原 MD1.3）是未承诺后续，不在本任务交付范围；协议为它保留 `:live` 与稳定 key 约束。
- 一份高度策略、一份关闭/重挂逻辑、一份卡片壳；选择 key 稳定；无选中给空态不报错；focus 不被详情抢走。
- 每个切片有探针或离屏证据；dired 迁移像素/几何不变。

非目标：

- 不把列表合为一个控件；不改 dired 的 `:entry`/`:entry-row`、chats 的 `:heading` 与折叠、聊天投影接口。
- 不用 `chooser-pane` 替换页面列表，不把模态回调式选择混进页面。
- 不合并 `open-temporary-window` 与 `open-temporary-document` 两套壳。
- 不改 document 模型、排版、滚动/呈现热路径（RD5 的范围）；详情刷新不引起转录整篇重投影。
- 不在没有作者确认时删 TAB 展开、改 dired 高度比例、加新键位或新主题。

### 已定待定点（2026-12-21，按推荐）

- dired 高度：保持当前行为（0.40 与现有上下限），不为统一改比例；只修正注释/文档里过时的 32% 与上下限说法。
- list-chats：保留 TAB 行内展开看消息；底部详情只放选中会话概览（会话元数据 + 最近消息预览）；内容重复再另行决定，不先删键。
- 思考：现有任务卡 + 实时窗不变（它们不是选择器），只共享卡片视觉；本任务不承诺步骤列表。原 MD1.3 留作未承诺的条件后续，等 MD1.1/MD1.2 落地后另行确认；协议为它保留 `:live` 与稳定 key 约束。

## 3. 协议与不变量（拟）

### 3.1 形状

详情源是一个数据和回调的小结构（不是新的 CLOS 层）：

```lisp
(defstruct detail-source
  ;; (frame) -> (values item key)；没选中给 NIL。KEY 必须稳定
  ;; （条目路径 / 会话 id / 消息对象）。
  selected
  ;; (pane item inner-x inner-y inner-width inner-height)；卡片壳由宿主画。
  render
  ;; :selection（选中变化时重画）或 :live（由源定时/直画，宿主只收脏标记）。
  (mode :selection)
  ;; 缺省复刻当前 dired 数值；可覆盖。
  (height-policy 'default-detail-height)
  (empty-text "（未选中）"))
```

宿主（`eikonal.editor.base`，新文件 `detail-pane.lisp`）：

```lisp
(detail-pane-ensure frame source &key container) ; 挂上/换源；幂等
(detail-pane-detach frame)                      ; 卸下；幂等
(detail-pane-refresh frame &key force)          ; selection 模式：key 变了才重画
(detail-pane-attached-p frame)
```

- 宿主拥有 pane（一张圆角卡壳 + 内边距），source 只画内区内容；`render` 不创建 pane、不管理布局。
- 选择变化由列表侧显式通知（dired 的刷新路径、chats 的光标移动）调 `detail-pane-refresh`；宿主比较 key，相同则跳过重画。
- `:live` 源由自己复用已有节流/直画机制（如 chat-live），宿主不新起定时线程；`detail-pane-refresh` 只接受 key/脏标记，避免每片全窗重画。
- 高度策略集中一处：复刻当前 dired 的 `0.40` 与上下限；没有源/没有页面时高度 0；窄窗单列是 source 的 render 责任。`windows-layout` 只问通用的 `frame-detail-pane` 与策略。

### 3.2 不变量

- focus：详情窗格是被动窗格，不进入焦点管理器、不接键；方向键/搜索仍在列表。
- 生命周期：`ensure`/`detach` 幂等；临时页关闭时先按原顺序恢复旧 session/布局再卸详情；buffer/session 死亡不能留下悬挂 pane 或 source。
- 布局：保持现有 `SYNC → LAYOUT → PLACE` 顺序与 `seed-surfaces` 的高度预摆（`dired-info-relayout` 的注释已经踩过坑）；只有一处高度计算。
- 重画：selection 模式只在 key 变化时 `redisplay-frame-pane`；live 模式沿用节流/直画；详情刷新不能触发转录重投影或整页重排。
- 错误与空态：无选中、文件不存在、读目录失败都给稳定空态/片段，不往错误收件箱冒红字；I/O 回退沿用 `swallow-ok:` 注释惯例。
- 视觉：只读主题 face 与现有 token；缺省回退色保留；不在 source 里写死新颜色。详情壳的圆角/边距/内边距与 dired 现状一致。

## 4. 切片与验收（默认一次一个）

### MD1.1 抽宿主与协议，迁移 dired（中，先做；界面不变）

**现状**：§1.1；pane 的挂载/高度/放置/关闭与 frame 槽都写死在 dired 名下。

**做法**：

1. 新增 `code/gui/clim-esa/detail-pane.lisp`（base 包），放进 `eikonal.editor/windows`，排在 `windows-tree` 之后、`dired-info` 之前（`relayout-frame` 已可用）。`dired.lisp` 仍在运行时调用后加载的挂载/刷新函数（必要时像 `dired-info-refresh` 那样用 `fboundp` 查符号）。定义 `detail-source`、宿主函数、pane 类、卡片壳、默认高度策略。
2. [gui-layout.lisp](../../code/gui/clim-esa/gui-layout.lisp) 的 `frame-dired-info-pane` 改为通用的 `frame-detail-pane` + `frame-detail-source`；[windows-layout.lisp](../../code/gui/clim-esa/windows-layout.lisp) 的全部 dired 特判改用通用访问器与策略（含预摆 surface 的高度计算）；[temporary-window.lisp](../../code/gui/clim-esa/temporary-window.lisp) 的关闭路径调通用 `detail-pane-detach`。
3. [dired-info.lisp](../../code/gui/clim-esa/dired-info.lisp) 只保留 dired source：选中条目、摘要/权限/预览缓存与它的 render；删掉 pane 类、ensure/teardown/relayout/redisplay 与高度常量（或改为薄封装，但只留一条路径）。[dired.lisp](../../code/gui/clim-esa/dired.lisp) 的打开页处挂 source、刷新处调通用 refresh。
4. 卡片壳与原 dired-info 卡片同参数（`choice-card`/`choice-card-border`、圆角、边距）；dired 的视觉与文案不变。
5. 更新 [dired.md](../dired.md) 的「摘要面板」句；新增详情协议文档并在文档索引登记（名字随 MD1.1 定）；ASDF 组件顺序写进 [eikonal.editor.asd](../../code/gui/clim-esa/eikonal.editor.asd)。

**验收**：

- dired 临时页的上半列表/下半摘要几何、高度、文案不变（同尺寸 offscreen/真实窗口截图对照；至少覆盖一个目录、选中文件、选中目录、空目录、窄窗）。
- 新探针 `dev/probes/check-detail-pane.lisp`：attach/detach（及幂等）、无源高度 0、有源高度随策略变化、key 不变不重画、key 变化重画、关闭临时页无残留、重开仍能挂上；dired 选中条目变化同步到详情。
- [check-cursor-motion.lisp](../../dev/probes/check-cursor-motion.lisp)、[check-dired-confirm.lisp](../../dev/probes/check-dired-confirm.lisp)、[check-dired-paths.lisp](../../dev/probes/check-dired-paths.lisp)、[check-chats-navigation.lisp](../../dev/probes/check-chats-navigation.lisp) 与 [check-page-reuse.lisp](../../dev/probes/check-page-reuse.lisp) 通过；`make test` / `make doc-refs` 通过。
- 真实窗口至少一次：打开/关闭 dired 临时页、在列表与详情之间看布局无闪跳；不改其他窗口。

**风险**：layout 顺序与 `seed-surfaces`（dired-info 注释的坑）；关闭时恢复与卸下的先后；重画 key 比较导致 dired 不更新；卡片壳抽错尺寸导致 1–2px 偏移。

### MD1.2 list-chats 下方详情（中）

**现状**：§1.2；清单是整页临时窗口，底部没有详情；TAB 行内展开保留。

**做法**：

1. 新增 chat source（放 `chat/chat-list-detail.lisp` 或在 `chat-list.lisp` 尾部，按文件大小 ratchet 决定）：`selected` 取 `chats-current-session`（key 用 `chat-session-id`，无 id 退回对象本身）；`render` 画会话标题/工作区/归档或运行状态/消息条数/最后活动时间 + 最近消息预览（复用 `chats-message-preview-lines`）；不复制完整消息流。
2. `chats-show` 挂 source，`close-temporary-window` 卸下（通用 `detail-pane-detach` 已幂等）；清单光标移动/重命名/归档/删除/范围切换后调 `detail-pane-refresh`。
3. 与 TAB 展开分工：默认 TAB 仍是「展开看消息子行」，底部详情是「选中会话概览」；如果实际内容重复，再请作者决定是否取消一侧，不先删键。
4. 更新 [chat.md](../chat.md)；探针 [check-chats-navigation.lisp](../../dev/probes/check-chats-navigation.lisp) 加选中变化→详情更新，另建 `dev/probes/check-chats-detail.lisp` 或合并。

**验收**：

- 清单方向键/PageUp/PageDown/Home/End/折叠键不变；底部详情随选中行更新；表头/空行给空态；重命名/归档/运行状态变化后刷新；关闭清单后详情消失、布局还原。
- 新详情不把清单可用高度挤到不可用（高度策略与列表最小高度）；窄窗单列；现有 [check-chats-navigation.lisp](../../dev/probes/check-chats-navigation.lisp) 通过。
- 真实窗口与 offscreen 证据；`make test` / `make doc-refs`。

**风险**：清单是 `:heading` 单位，折叠后一条会话占多行（`chats-current-session` 已按行表偏移），详情刷新需随 `chats-render` 后的行表更新；会话集合变化时缓存失效；清单关闭与布局还原顺序。

### 未承诺后续：思考步骤列表 + 详情（原 MD1.3）

**状态**：不在本任务当前范围，未承诺。只有在作者另行确认步骤列表交互后才转正式切片或另立任务；本任务当前只交付 MD1.1 与 MD1.2。

**原触发条件**：作者确认要「本回合思考/工具步骤列表（上）+ 选中步骤完整内容（下）」。若「上面」仍是当前任务卡/单行状态，继续用任务卡 + 实时窗，只共享卡片视觉，不开本切片。

**做法**（确认后细化）：

- 选择源取本回合过程投影（`chat-transcript-items` / 过程组成员）；key 用消息对象 `eq`，过程组用首条消息；运行中拆开、收尾并组时保持选择落到等价项，不丢也不跳。禁止用显示下标/节点下标。
- 流式：默认跟随最新；用户移动即钉住（状态属于会话或 frame，不写进消息）；定义回到底部/新回合时的恢复跟随。详情为当前步骤正文/工具参数/结果；与 `CHAT-LIVE-PANE`、过程组折叠的分工与键位先确认，不叠加两份相同内容。
- 重画：沿用 live 模式的直画 + 节流；选择变化只重画详情；不重投影整篇转录、不抢光标焦点。

**验收**（确认后定）：

- 流式时步骤列表不因每片重排跳动；钉住后新消息不改变选中；重投影（fold/unfold、收尾并组）保持选择 key；详情内容与转录一致。
- 性能无回归（对照现有 [check-chat-live.lisp](../../dev/probes/check-chat-live.lisp)、[check-chat-task-header.lisp](../../dev/probes/check-chat-task-header.lisp) 与滚动/光标探针）；真实窗口验收与键位冲突检查。

**风险**：过程组并组改变 key；live 刷新与滚动不同步；与转录折叠/聊天输入键位冲突；与 `CHAT-LIVE-PANE` 重复显示；列表/详情成本随回合长度增长。

### 顺序与边界

- 本任务当前顺序：MD1.1 → MD1.2，一次只开一个切片；MD1.1 协议稳定前不做 MD1.2 的挂载代码。思考步骤列表（原 MD1.3）未承诺，不在当前顺序内；要开先改任务页范围并确认。
- `gui-layout.lisp`、`windows-layout.lisp`、`temporary-window.lisp` 在 MD1.1/1.2 共享；不要并行改同一文件。RD5 正在动显示热路径：本任务不改 document-surface paint/scroll；若某切片要碰，先与 RD5 的验收边界对齐。
- 切片可逆；若 MD1.2 的详情使清单或布局明显变差，保留 MD1.1 并只关本切片，记录原因。

## 5. 记录

- 2026-12-21：立案（`design`，未开工）。只新增本任务页并在 [tasks/README.md](README.md) 当前队列登记；未改生产代码。现状按 §1 的 2026-12-21 代码摸查：dired 详情宿主接线四散、list-chats 无底部详情、思考是 task header + live pane。下一步等作者确认 MD1.1 的协议形状与 dired 高度保持/调整后开工。
- 2026-12-21：作者确认待定点「按推荐」：dired 高度保持 0.40 与现有上下限；list-chats 保留 TAB、底部只放概览；思考步骤列表不承诺（任务卡 + 实时窗不动，MD1.3 留作未承诺后续）。本页据此更新 §1.3/§2/§4；未开窗、未改生产代码，状态仍 `design`。
- 2026-12-21：MD1.1 落地。新增
  [detail-pane.lisp](../../code/gui/clim-esa/detail-pane.lisp)（`detail-source`、`detail-pane`、
  `ensure/detach/refresh/attached-p`、高度策略与共享卡片壳），ASDF 排在
  `windows-tree` 之后、`dired-info` 之前；`gui-layout.lisp` 的 dired 槽改为
  `frame-detail-pane`/`frame-detail-source`；`windows-layout.lisp` 的高度预摆、空间要求与
  放置全部改问通用宿主；`temporary-window.lisp` 关闭路径改调 `detail-pane-detach`；
  `dired-info.lisp` 收敛为 dired detail source + render；`dired.lisp` 打开/刷新走通用宿主。
  进度：`check-detail-pane.lisp` 12/12；dired 同尺寸离屏截图（选中文件/目录/空目录、640×700
  窄窗）与迁移前基线 diff=0；HiDPI 2× diff=0；真实 X11 窗口抓到 dired 截图。
- 2026-12-21：MD1.2 落地。新增 `chat/chat-list-detail.lisp`（`chats-detail-source/render/
  mount/tick`），`*Chats*` 挂到底部宿主；caret-moved hook、`chats-render`、重命名/归档/
  删除/范围切换与 `refresh-chat-status` 的运行状态变化都会刷新；`TAB` 行内展开保留。
  进度：`check-chats-detail.lisp` 11/11、`check-chats-navigation.lisp` 9/9；真实 X11
  窗口抓到 `*Chats*` 底部概览截图。
- 2026-12-21：验证与文档。`make test` 通过；`make doc-refs` 通过；
  `check-cursor-motion.lisp` 在当前 HEAD 的块内 C-k 用例上失败（基线 worktree 同样失败，
  与本任务改动无关，记录为既有问题）；`check-dired-confirm.lisp`、`check-dired-paths.lisp`、
  `check-page-reuse.lisp` 通过。新增 [detail-pane.md](../../documentation/detail-pane.md) 并在
  文档索引登记；更新 dired.md / chat.md。MD1.3（思考步骤列表）仍未承诺，未开工。
