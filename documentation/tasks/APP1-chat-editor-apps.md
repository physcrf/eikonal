# APP1 顶层 Chat / Editor App

> 状态：`completed`（待效果确认）（2026-12-27 立案；同日实现并离屏验证）。
> 来源：作者 2026-12-27 在讨论 Nyxt 的 buffer / window 模型后提出：聊天面板和编辑面板
> 应分开属于两个大类，各自只有一个实例。复核时作者纠正：这里说的是**每类 app 各只有
> 一个实例**——Chat 只能激活一个、Editor 也只能激活一个，**不是**两者只能激活一个；
> Chat 与 Editor 可以同时激活/显示。
> 范围：frame 内 Chat / Editor 两个顶层 app 类型的单例化；把各自的界面、状态、焦点
> 记忆、root-pane 收进 app 对象；保证分窗、标签、聊天会话等内部对象不会创建第二个
> app；保留当前并排行为和现有快捷键/可见性语义。
> 不做：把两者做成互斥的 app 切换器；去掉聊天/编辑并排；重写 `C-x e`、Escape、
> M-左右的语义；限制 Editor 多标签/多分窗；限制 Chat 多会话；改聊天后端、文档/树
> 模型或全局命令循环；多 OS window / 多 frame；把一个聊天清单或帮助页变成第三个
> app。
> 相关：[architecture.md](../architecture.md)、[TB1 标签页系统](TB1-tab-system.md)、
> [gui-layout.lisp](../../code/gui/clim-esa/gui-layout.lisp)、
> [gui-frame.lisp](../../code/gui/clim-esa/gui-frame.lisp)、
> [windows-tree.lisp](../../code/gui/clim-esa/windows-tree.lisp)、
> [windows-layout.lisp](../../code/gui/clim-esa/windows-layout.lisp)、
> [focus-target.lisp](../../code/gui/clim-esa/focus-target.lisp)、
> [chat-layout-state.lisp](../../code/gui/clim-esa/chat/chat-layout-state.lisp)、
> [chat-page.lisp](../../code/gui/clim-esa/chat/chat-page.lisp)、
> [temporary-window.lisp](../../code/gui/clim-esa/temporary-window.lisp)、
> [tabs.lisp](../../code/gui/clim-esa/tabs.lisp)、
> [tab-bar.lisp](../../code/gui/clim-esa/tab-bar.lisp)。
>
> 立案时本页先给方案，生产代码未改；实现与离屏验证见 §9。§1 是作者已确认的模型；
> 其余按「两 app 均可同时存在，行为保持」推导。先前版本里「同一时刻只显示一个 app」、
> `frame-active-app`、去掉并排、改 `C-x e` 为 app 切换、异步提问强制切 Chat 等结论
> 已全部撤回。

## 0. 一句话

frame 内恰有两个顶层 app 类型：一个 `chat-app`、一个 `editor-app`；每类各一个实例，
不能出现第二个。它们可以同时打开/显示，也可以分别收起。分窗和标签是同一个
`editor-app` 的内部结构，多会话是同一个 `chat-app` 的内部结构；app 不是 pane，
也不是 tab；顶层不再有一个 `main-buffer`。

## 1. 已确认的决定

- 顶层类别只有 Chat、Editor 两个；每个都是 app。
- **每类各一个实例**：frame 内只有一个 Chat app 实例、一个 Editor app 实例；不能创建
  第二个同类 app。`split window` 不创建第二个 Editor app，`new chat` / 切会话不创建
  第二个 Chat app。
- **两类不是互斥的**：Chat 和 Editor 可以同时激活/显示，也可以其中一个隐藏；这保留
  当前「打开文件后聊天列和编辑区并排」的行为。不存在 `frame-active-app` 这种二选一
  的单值。
- 「一个」指 app 实例，不是内部对象数量：Editor 保留多标签、多分窗、每窗格独立
  session；Chat 保留多会话、一个输入卡片和转录区。
- 命名：
  - `frame`：Eikonal 的顶层窗口 / CLIM application-frame。
  - `app`：frame 内的单例顶层功能域。不是独立进程，不是 OS 窗口。
  - `pane`：CLIM 的窗格/控件层。Chat app 内部有多个 pane，Editor app 内部也有多个
    pane，因此不能用 `pane` 命名 app。
- 不再设一个全局 `main-buffer`。各 app 只有一个「当前主状态」：Editor 是活动编辑
  窗格的当前页，Chat 是当前聊天会话；它们都不一定是 buffer。
- Chat 和 Editor 不是标签：Chat 不进标签表、不能由关标签关掉；Editor 的标签表继续
  只管理编辑器页面。

「激活/打开」在本页里指该 app 当前是否展开/参与界面；两个 app 的可见状态彼此独立，
可以**同时为真**。键盘焦点仍是任一时刻只有一个；焦点在哪个 app 不等于另一个 app
被关闭。

## 2. 现状与规模

### 2.1 目前已经是「一个聊天面板 + 一个编辑区」

- 一个 frame 里当前只有一块聊天 rack 和一块编辑区 split rack；左右并排，各自有
  可独立的可见性：
  - `FRAME-CHAT-VISIBLE-P` / `SET-CHAT-VISIBLE`；
  - `FRAME-EDITOR-VISIBLE-P` / `SET-EDITOR-VISIBLE`。
  两个标志可以同时为真；只禁止「两个都为假」。`eikonal FILE` 启动时当前会把两个
  标志都置真（见 [gui-commands.lisp](../../code/gui/clim-esa/gui-commands.lisp)）。
- 两列都有各自正确的收放机制：聊天列收起时摘掉聊天列及左段 info；编辑区收起时用
  0 宽/放置逻辑隐藏。现有的并排、启动默认、`C-x e`、Escape、M-左右都应该保留。
- 所以当前**界面层面**已经满足「每类一个」；缺的是显式的 app 类型、app 实例和
  所有权边界，以及「不能创建第二个同类 app」这个可由代码检查的不变量。

### 2.2 当前状态的归属

**Chat 界面**：当前会话、转录 document/session、输入缓冲区与草稿、composer 展开状态、
聊天焦点（`:input` / `:transcript`）、实时思考窗格、聊天状态/任务条、AI 状态栏、chat
info、聊天浮层、聊天时钟线程等。

**Editor 界面**：标签表、标签历史、标签条、split rack、活动主窗格与 session、额外
分窗、line view/fallback buffer、editor info、列表详情宿主、页面位置等。

**frame / 共享服务**：命令循环、焦点管理器、minibuffer、补全、用户提问队列、编辑器
bridge、自动保存定时器、输入追踪、全局命令表、页面上下文接口。

**辅助页/临时页（不是 app）**：

- 帮助页在 Editor 里作为只读页面；帮助整窗会临时压掉聊天列；
- dired 临时 document、buffer list、`*Tabs*` 清单走编辑区的临时窗口/临时 document；
- `*Chats*` 清单虽然属于聊天功能，目前通过编辑区的临时窗口打开
  （[chat-list.lisp](../../code/gui/clim-esa/chat/chat-list.lisp)）；
- `FRAME:BUFFERS` 是给编辑器/聊天编辑桥用的 buffer 投影，不是「整帧所有 UI 的内容」。

这些临时页/清单都不创建第二个 Chat 或 Editor app；本任务不把它们做成 app，也不
把「*Chats* 现在由编辑区展示」误算成第二个 Chat app。是否要把它们迁进各自 app，
列入 §8 的后续项，不作为单例模型的前置条件。

### 2.3 现在的焦点、命令与可见性

- `C-x e` 是「Toggle the editor area」；`Escape` 根据焦点/输入卡片状态在聊天和编辑之间
  开合、搬焦点；`M-左`/`M-右` 也在搬「字交给谁」。
- `CHAT-LAYOUT-INTENT` 是聊天布局的唯一入口；它把可见性、输入卡片展开、焦点和转录区
  状态一起推进（见 [chat-layout-state.lisp](../../code/gui/clim-esa/chat/chat-layout-state.lisp)
  文件头的七意图表）。它操作的是一张「两列可同时存在」的状态，不是 app 互斥开关。
- `FOCUS-TARGET` 直接读两个可见标志：没有聊天列就回编辑区；聊天列可见时在输入框/
  转录区/编辑区之间按优先级选。两列都可能存在，这是当前正确的前提，本任务保留。
- `C-x C-f`、`C-x b`、帮助、dired、列表命令会按既有规则打开编辑区并搬焦点；聊天清单
  也会顺手开编辑区。这些都是可见性/焦点行为，不是 app 创建。

2026-12-27 用 grep 扫 `code/gui/clim-esa`：`frame-chat-visible-p` / `set-chat-visible`
约 49 处，`frame-editor-visible-p` / `set-editor-visible` 约 72 处，
`chat-layout-intent` 26 处，含 `toggle-chat` / `toggle-editor` 的代码 35 处。数字只作
规模参考：这是 state ownership 的重构，不是新增一个互斥开关。

### 2.4 想解决什么

1. 明确「Chat app 和 Editor app 是两类、每类各一个实例」；让重复创建同类 app 在
   结构上不可能。
2. 把今天散在 frame 上的聊天/编辑器界面状态收进各自 app，frame 只留共享服务。
3. 保持现有并排、可见性、快捷键、焦点和启动行为不变。
4. 让「当前主状态」清楚：Editor 是当前页，Chat 是当前会话；不再需要全局 main
   buffer。
5. 把分窗/标签/多会话与「app 实例」区分开，避免把多个 pane 误算成多个 app。

## 3. 目标模型

### 3.1 术语

| 术语 | 含义 | 备注 |
| :--- | :--- | :--- |
| `frame` | Eikonal 的顶层窗口 / CLIM application-frame | 当前一个 |
| `app` | frame 内的 Chat 或 Editor 单例 | 每类恰一个；两类可同时存在 |
| `root-pane` | 某个 app 自己的根容器/根窗格树 | 是 pane，但 pane 不是 app |
| `pane` | CLIM 的窗格/控件 | tab bar、聊天输入框、surface 等 |
| `window` | 现有代码里 `FRAME:WINDOWS` 所指的编辑分窗 | 不是 OS 窗口，也不是 app |
| `tab` | Editor app 内的页面索引 | 不含 Chat / Editor app |
| `page` / `buffer` / `document` / `session` | 页面、内容对象、树文档、窗格视图 | 页面本体仍是现有模型 |
| `mode` | major/minor mode | 与 app 无关 |
| `workspace` / `view` | 现有聊天工作区/文件工作区与 view state | 不拿来做 app 名词 |

`app` 的边界是「拥有哪些顶层界面状态、root-pane、焦点记忆和内部辅助页」；不是
「拥有自己的进程」。这是一层逻辑 app 对象，不新增 CLIM application-frame，也不把
Eikonal 拆成两个进程。

### 3.2 对象与归属

示意（最终类名/文件位置按现有加载顺序落）：

```lisp
(defclass top-level-app ()
  ((kind :initarg :kind :reader app-kind)
   (root-pane :accessor app-root-pane)
   (visible-p :accessor app-visible-p :initform nil)
   (focus-memory :accessor app-focus-memory :initform nil)))

(defclass chat-app (top-level-app) ...)
(defclass editor-app (top-level-app) ...)
```

frame 增加：

- `chat-app`、`editor-app`：每 frame 各构造一次的实例；
- **不**增加一个 `frame-active-app` 单值。两类可以同时 active/visible；焦点另由
  `FOCUS-TARGET` 等在两者之间选择。

每个 app 至少持有：

- 自己的 root-pane；
- 自己的可见/打开状态（两个 app 可以同时为真；隐藏不销毁 app）；
- 自己的焦点记忆和内部状态；
- 自己的界面组件（见下表）。

建议的归属表：

| 归属 | 内容 |
| :--- | :--- |
| Chat app | 当前 chat session、聊天转录 document/session、输入缓冲区/草稿、composer 展开与输入意图、聊天焦点、聊天实时窗格、聊天状态/任务条、聊天浮层、AI 状态栏、chat info |
| Editor app | 标签表/历史/计数、标签条、split rack、活动主窗格/session、额外分窗、line view 与 fallback、editor info、detail 宿主、页面位置等编辑器界面状态 |
| frame / 共享服务 | 两个 app 实例、minibuffer、补全、全局命令循环、焦点管理器、用户提问队列、编辑器 bridge、自动保存、输入追踪、全局命令表 |
| 核心内容层 | buffer / document / tree / chat session 等数据模型，不属于 app 的 UI 状态，Chat 和 Editor 都通过既有接口访问 |

重点：app 不拥有文档本体；Editor app 拥有「哪些页面显示在哪个窗格、哪个是当前页」
这类界面状态，聊天 bridge 仍可读 Editor 当前页作为上下文。Chat app 隐藏时 Editor
的当前页仍在；Editor 隐藏时聊天上下文也不变。

### 3.3 物理布局与 app chrome

目标不是把两个 app 合成一个二选一视图，而是明确两个 app root：

- frame 的常规布局仍保留当前并排形态：
  `Chat root | 分界线 | Editor root`
  两个 app root 都可以同时可见；隐藏其中一个时，另一个铺满（沿用现有几何规则）。
- Chat root 包含聊天列自己的 chrome：AI 状态栏 + chat rack + chat info；
- Editor root 包含标签条 + split rack + editor info；
- 当前共享的 minibuffer 不归任何一个 app；
- 当前可拖分界线、`chat-column-width`、底部 info 的左右分栏都保留。**不去掉并排**；
- 现成的摘树/0 宽机制继续负责隐藏单个 app；隐藏不等于销毁，也不等于创建/关闭 app。

首次落地可以把现有聊天列/编辑区按 app 包一层 root-pane，或先让 app 对象引用现有
窗格；两种都必须在视觉和窗格树上保持「两个 app 均可同时存在」。

### 3.4 当前主状态（不是 main buffer）

- **Editor app 的当前主状态**：活动编辑窗格的当前页，即
  `EDITOR-PAGE-SESSION` / `EDITOR-PAGE-DOCUMENT`；不一定是 buffer，可能是 tree/builder。
  对应的标签由 `FRAME-CURRENT-TAB` 反查。
- **Chat app 的当前主状态**：`FRAME-CHAT-SESSION`；输入缓冲区、转录 buffer 是它的
  内部辅助对象，不是「主 buffer」。
- frame 上不再新增、也不应出现一个 `main-buffer` 槽。现有 `frame-main-surface-*` 名字
  属于 Editor 内部（活动编辑窗格/line view fallback），不是全局主 buffer；清理时
  可以再改名为 editor-active-*，但不是本任务的先决条件。
- `FRAME:CURRENT-BUFFER` / ESCLADOS 的 `PRESENT-BUFFER` 仍是「字现在打给哪个
  buffer」的查询：焦点在 Chat 时它可能指向聊天输入框；它不是主页面。

### 3.5 单例与共存不变量

实现完成后，以下必须始终成立：

1. 每 frame 恰好一个 Chat app、一个 Editor app；没有构造第二个的代码路径或命令。
2. 两个 app 的可见/打开状态彼此独立，**可以同时为真**，也可以一个隐藏；至少一个
   可见（沿用现状）。
3. `split-window`、新建标签、切标签、新建聊天会话、切聊天会话只创建内部 pane/页面/
   会话，不创建第二个 app。
4. 同一时刻只有一处键盘焦点/一个 `PRESENT-WINDOW`；焦点在哪个 app 不影响另一个
   app 的可见性，也不销毁另一个 app。
5. app 隐藏后再显示，页面、标签、分窗、会话、输入草稿、滚动位置和未保存修改都还在。
6. Editor 的当前页在 Chat 活动时仍是它的当前页；Chat 的上下文仍读这一页。
7. Chat app 不会出现在标签表/标签条，也不能被关标签命令关掉。
8. 不引入 `frame-active-app` 或 `switch-app` 这类二选一状态；临时清单/帮助不是第三
   app。

## 4. 行为与控制

本任务默认**行为保持**，不是一次界面模式切换。下表是必须保留的行为。

### 4.1 启动与可见性

| 场景 | 行为（保持不变） |
| :--- | :--- |
| 无文件启动 | Chat 可见，Editor 隐藏；两个 app 实例都存在 |
| `eikonal FILE` 启动 | Chat 与 Editor 都可见；文件成为 Editor 当前页 |
| 在 Chat 里打开文件/`C-x C-f` | 打开成功则显 Editor，Chat 保持当前可见状态 |
| `C-x e` | 只切换 Editor 可见性，不动 Chat |
| 隐藏 Editor | Chat 继续显示；Editor app 和标签/分窗继续存在 |
| 隐藏 Chat | Editor 继续显示；Chat app 和会话/草稿继续存在 |
| 两个都不可见 | 继续禁止（当前不变量） |

### 4.2 切换命令与键

- 不新增强制性的 app 切换命令；`C-x e` 仍是「Toggle the editor area」。
- `Escape` 继续按当前上下文（取消、补全、问题框、帮助、临时页等）处理；显隐聊天/
  编辑区、搬焦点的现有分支保留。
- `M-左`/`M-右` 继续负责两列之间的焦点移动；它们不隐藏另一个 app。
- `C-x C-f`、`C-x b`、帮助、dired、列表命令继续按既有规则显示/聚焦 Editor；不把
  这解释成「关闭 Chat app」。
- `*Chats*` 清单继续走它当前的辅助页宿主（见 §8）；从清单切会话不等于创建第二个
  Chat app。
- 现有聊天焦点/卡片规则保持：导航不展开输入卡片；停在输入框/转录区都是 Chat
  app 内部焦点，不是 app 级开关。

### 4.3 焦点与状态记忆

- 两个 app 可以同时可见；键盘焦点仍只能在一处。焦点选择由现有 `FOCUS-TARGET`
  规则在 Chat（输入框/转录区）与 Editor（活动窗格）之间决定。
- 每个 app 保存自己的焦点记忆：Chat 是输入框/转录区，Editor 是活动分窗窗格。
  切换/隐藏再回来时恢复；输入/焦点不能落进隐藏的 app。
- Chat 隐藏时只抑制聊天 UI 重画；后台回合、session、草稿和输入历史继续存在。
  切回时按新宽度重画/同步滚动。
- Editor 隐藏时页面/标签/分窗继续存在；自动保存、文档监听、页面位置和聊天上下文
  读取不依赖 Editor 是否可见。
- `FRAME:CURRENT-BUFFER` 的「字现在打给谁」语义保持；Chat 焦点时它可以是聊天输入
  buffer，不能据此推断 Editor 当前页。

### 4.4 辅助页、临时页与全局浮层

这些都不是 app 实例：

- 当前列表/临时页（`*Chats*`、`*Tabs*`、buffer list、dired、帮助页、帮助整窗）继续
  按各自现有入口和可见性规则工作；它们不创建第二个 app；
- 全局浮层（M-x、补全、chooser、minibuffer）继续覆盖当前可见 app，完成/取消后回原
  焦点；
- 帮助/临时页的归属是否从 Editor 迁到 Chat app，是独立的产品决定，不是单例模型的
  前置条件（见 §8）；
- 聊天提问/选项框在当前模型里继续属于聊天界面，不因本任务改变可见性/焦点规则。

### 4.5 异步聊天与后台操作

- 聊天回合在 Chat app 隐藏或焦点不在 Chat 时继续；没有新的强制切 app 规则。
- 后台线程/agent 对 Editor 页面的读写、自动保存、编辑器桥沿用现有入口和权限；
  「操作 Editor 当前页」不等同于「激活/显示 Editor app」。
- Editor 当前页仍是聊天上下文；后台编辑不会因为 app 的可见性而停止或被复制。
- 提问到达时的可见性沿用现有行为；本任务不新增自动切换。若现有隐藏 Chat 时提问
  不可见，这是既有行为，应在另行决定注意力策略时处理。

## 5. 与现有系统的接线

### 5.1 TB1 标签系统

- 标签表、标签历史、当前标签仍属于 Editor app；Chat 不新增标签，也不能关掉 Chat。
- 标签条的显示条件仍由 Editor 可见性和标签条策略决定（默认 `:always`、单标签也
  显示）；Chat 与 Editor 并排时标签条照常显示在编辑区顶部。
- `FRAME-CURRENT-TAB` 继续由 Editor 活动窗格的当前页反查；Chat 活动/可见不改变它。
- `FRAME:WINDOWS`/`FRAME:BUFFERS` 保持现有协议；标签表归 Editor app 后，`FRAME:BUFFERS`
  仍为 buffer-only 投影（Editor 标签 buffer + 辅助 buffer），不是整帧 UI 对象列表。

### 5.2 聊天上下文与编辑器桥

- `EDITOR-PAGE-BUFFER` / `EDITOR-PAGE-SESSION` / `EDITOR-PAGE-DOCUMENT` 继续通过
  Editor 的活动编辑窗格回答，不以 Chat 是否可见为条件。
- `FRAME:BUFFERS` 继续供聊天编辑桥使用；`FRAME:CURRENT-BUFFER`/`PRESENT-BUFFER` 仍
  表示「字打给谁」，不是 Editor 当前页的别名。
- 编辑器 bridge 的多线程入口和 `editor-read` 队列不依赖 app 可见性。

### 5.3 自动保存、页面位置、输入追踪

- 自动保存继续按 Editor 标签表扫描后台 tree/builder 页面，不看 Chat/Editor 谁有焦点。
- 页面位置保存/恢复、文档监听、聊天引用/当前页标签继续以 Editor 页面为对象。
- 输入追踪、焦点/布局切换日志可增加 app 字段；hover/几何记录继续以实际可见窗格为准。

### 5.4 帮助、临时页、清单

- 帮助整窗/普通帮助、dired、buffer list、`*Tabs*`、`*Chats*` 继续使用现有机制；在
  单例模型中它们只是辅助视图，不是 app。
- 若以后把 `*Chats*` 收进 Chat app，需为临时窗口增加「指定 app 宿主」参数并另走
  切片；本任务不把它作为前置条件。
- 细节宿主、关闭后焦点恢复和列表页的旧快捷键行为保持。

### 5.5 命令表与 M-x

- 全局命令和 M-x 继续对两个 app 可用；默认键位不变。
- app 对象只决定状态/界面所有权，不把全局命令表拆成互斥的命令模式。
- 仍需审计并明确：哪些命令创建「内部对象」（标签、分窗、会话），哪些会创建 app。
  目标代码里**没有**创建第二个 Chat/Editor app 的命令或公开构造函数。

## 6. 实施切片

每次只推进一片；每片完成后都要保留可用状态、重跑回归并把结果写到 §5 后面。

| 切片 | 内容 | 出口 |
| :--- | :--- | :--- |
| APP1.0 | 审计与协议冻结：列出 Chat/Editor 状态与窗格的构造点、所有权、焦点/命令表、启动/`C-x e`/Escape/M-方向、帮助/临时页/聊天清单、后台线程；确认现有「两 app 可同时可见」和快捷键保持不变；写单例不变量和探针骨架。 | 不改生产行为；形成状态/构造点清单；确认没有第二个 app 的创建路径；作者复核 §8。 |
| APP1.1 | app 对象与 state ownership：新增 `top-level-app`/`chat-app`/`editor-app`，frame 持有两个单例并委托兼容访问器；把 Chat UI 状态与 Editor UI 状态收进各自对象；不增加 `frame-active-app`，不改可见性/焦点/键位。 | 行为与现有测试一致；app 是状态 owner；每 frame 一个 chat-app/editor-app；两 app 仍可同时可见。 |
| APP1.2 | app root 与 chrome 归属：按 app 收拢 root-pane/界面组件与 refs；保留当前并排布局、分界线、聊天列宽、标签条/AI 状态栏/info 分栏。 | 窗格树/所有权按 app 清楚；视觉与现有并排行为一致；不存在二选一布局。 |
| APP1.3 | 单例强制与生命周期收口：把 app 构造限制在 frame 初始化；确认分窗、标签、聊天会话、帮助/临时页都不创建 app；隐藏/显示只改状态；统一兼容访问器，删除多余的 app 级创建入口。 | 用探针证明单例；两个 app 可同时显示；所有旧键盘/焦点行为不变。 |
| APP1.4 | 清理与验证：更新文档/任务页 §5、测试夹具和探针；跑全量测试；真实窗口/离屏截图确认未改并排和快捷键；记录后续项。 | 全量回归通过；作者确认；后续清单（如 *Chats* 归属）明确。 |

APP1.1 是行为保持的内部收拢；APP1.2/1.3 也只是所有权、单例强制和生命周期，不是
用户可见的模式切换。任何一步如果引入「两个 app 只能留一个」的状态，就偏离本页。

## 7. 验证

### 7.1 必须新增/调整的探针

- `dev/probes/check-app-singleton.lisp`：
  - 一个 frame 只有一个 chat-app、一个 editor-app，且二者是稳定实例；
  - 新建标签、分窗、聊天会话、帮助/临时页不产生第二个 app；
  - Chat/Editor 可以同时可见；`C-x e` 只改 Editor 可见性；
  - 两个都不可见仍被禁止；
  - 不存在 `frame-active-app` 式的互斥状态/切换命令。
- `dev/probes/check-app-ownership.lisp`：Chat/Editor 状态各由自己的 app 对象拥有；
  frame 兼容访问器只是委托；隐藏再显示后状态保留。
- `dev/probes/check-app-behavior.lisp`：无文件启动、`eikonal FILE` 启动、`C-x C-f`、
  `C-x e`、Escape、M-左右、聊天焦点/卡片、标签/分窗、帮助/临时页、`*Chats*` 行为
  与当前一致；两 app 并排时标签条、AI 状态栏、info 栏都正确。
- 现有探针全部重跑；与聊天布局/焦点相关者不能因为所有权迁移改出「只剩一个 app」
  的预期。

立案时基线：`make test` 388/0、`make smoke` 25/0、`make doc-refs` 0 失败；
`check-tab-bar` 25/0、`check-tabs-frame` 28/0、`check-tabs-overlays` 13/0、
`check-tabs-help-full` 6/0。app 改造后数字可以因预期变化而变化，但每一片都要记录
差异，不能静默减少覆盖。

### 7.2 真实窗口/离屏 frame

- 截图：无文件启动（Chat 可见）、`eikonal FILE`（两 app 并排）、隐藏 Chat、隐藏
  Editor、切回后的状态；应和改造前一致，没有互斥残留；
- 手试：`C-x e`、Escape、M-左右、打开文件、标签/分窗、聊天输入/转录焦点、帮助、
  临时页、`*Chats*`；确认没有创建第二个 app、没有焦点落在隐藏窗格；
- 只有离屏探针通过不等于交互完成，最终需要作者确认。

### 7.3 验收不变量

- 每 frame 恰一个 Chat app、一个 Editor app；没有第二个同类 app 的创建路径；
- Chat 与 Editor 可以同时可见；同时隐藏仍被禁止；
- 分窗/标签/会话/临时页只增加内部对象，不增加 app 实例；
- 两个 app 的可见性、焦点/命令表、启动/键位/并排几何全部保持现状；
- app 隐藏再显示不丢页面、标签、分窗、会话、输入草稿、滚动位置、未保存修改；
- Editor 当前页继续作为聊天上下文；`FRAME:BUFFERS`/`PRESENT-BUFFER` 的旧合同不变；
- 没有为满足单例而引入的 app 互斥/强制切换/焦点抢夺。

## 8. 范围边界与后续项

本页确认的是「每类 app 各一个实例、两类可同时显示」；以下是明确的边界：

1. **并排保留**：不删除聊天列/编辑区并排、可拖分界线、聊天列宽、底部 info 双段。
2. **快捷键保留**：不改 `C-x e`、Escape、M-左右的现有语义，不新增强制 app 切换。
3. **启动行为保留**：无文件 Chat；`eikonal FILE` 两 app 都可见。
4. **临时页不升级为 app**：`*Chats*`、`*Tabs*`、buffer list、dired、帮助仍是辅助页。
   是否把 `*Chats*` 移入 Chat app 是后续独立决定，不是本任务开工条件。
5. **异步行为不改**：后台聊天、提问/选项框、agent 编辑的现有可见性/焦点规则保持；
   不增加强制切换。
6. **单例范围**：当前每 frame 一对单例。若以后多 frame/多 OS window，需另定
   「每 frame 各一对」还是「全应用共享」；本轮不实现多 frame。
7. **naming**：`app` 不是 `pane`/`window`/`tab`；`window` 继续指编辑分窗，`pane` 继续
   指 CLIM 组件。新的 app 代码统一用 `chat-app`/`editor-app`/`app-root-pane` 等名字。


## 9. 实现与验证（APP1.0–APP1.4，2026-12-27）

### 9.1 实现

- 新增 [top-level-apps.lisp](../../code/gui/clim-esa/top-level-apps.lisp)，定义
  `top-level-app` / `chat-app` / `editor-app`。frame 只保留两个 app 引用与共享服务
  （焦点管理器、补全、提问队列、编辑器 bridge、布局行、窗口几何），不再有
  `chat-session` / `chat-focus` / `tabs` / `split-rack` / `main-surface-*` 等
  Chat/Editor 状态槽。
- `chat-app` 拥有聊天会话、输入草稿/意图、composer、转录 surface、AI 状态栏、聊天
  浮层、提问框、聊天列与 info 几何；`editor-app` 拥有标签表/历史/计数、标签条、
  split rack、主编辑窗格/session、额外分窗、详情宿主、editor info、辅助 buffer 顺序。
  frame 上的旧访问器保留为兼容入口，全部委托到 app 对象。
- 每类 app 在 `top-level-app` 的 `initialize-instance :after` 里注册到 frame；构造第二个
  同类 app 直接报错。正常路径只在 frame `initialize-instance :after` 里创建一对单例。
  两个 app 的
  `visible-p` 相互独立，可以同时为真；`app-root-pane` 指向聊天列槽 / 编辑区列。
- `app-focus-memory`：Chat 在写非空 `frame-chat-focus` 时记最近一次输入框/转录区
  焦点，隐藏清空当前焦点时保留记忆；Editor 在焦点落回编辑区时记当前编辑窗格。
- 没有新增 `frame-active-app`、`switch-app` 或任何二选一 app 状态/命令；`C-x e`、
  Escape、M-左右、启动可见性、并排几何和 TB1 标签行为保持原入口。
- [gui-layout.lisp](../../code/gui/clim-esa/gui-layout.lisp) 的 frame 槽列表从 Chat/Editor
  状态收窄为共享服务 + 两个 app 引用；[gui.lisp](../../code/gui/clim-esa/gui.lisp) 与
  [focus-target.lisp](../../code/gui/clim-esa/focus-target.lisp) 补上根窗格和焦点记忆接线。

### 9.2 验证

- 新增 `check-app-singleton`：21/0；覆盖两个稳定实例、根窗格、拒绝第二个同类 app、
  同时可见、`C-x e` 只切 Editor、两列都不可见仍禁止、标签/分窗/新聊天会话/dired/
  `*Chats*` 不产生第三个 app。
- 新增 `check-app-ownership`：17/0；MOP 检查 frame 槽不再持有 Chat/Editor 状态，
  app 槽齐全；frame 兼容访问器与 app 双向一致；Chat/Editor focus-memory；隐藏再显示后
  草稿、会话、标签、当前页、分窗、根窗格保留。
- 新增 `check-app-behavior`：14/0；带文件启动两 app 同时可见、`C-x e` 不动 Chat、
  在聊天里打开文件保留 Chat、M-左/右搬焦点、Escape 只开/收 Editor、帮助整窗与
  `*Chats*` 辅助页不创建第三个 app。
- 回归：`make test` 388/0、`make smoke` 25/0；既有
  `check-tabs-frame` 28/0、`check-tab-bar` 25/0、`check-chat-focus-handoff` 7/0、
  `check-focus-transition` 16/0、`check-focus-escape-owner` 6/0。
- 仍待：真实窗口手试/截图确认（APP1 §7.2）。离屏 frame 证据已覆盖行为与所有者边界，
  未把视觉/手试冒充为完成。
