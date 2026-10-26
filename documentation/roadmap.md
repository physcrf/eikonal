# eikonal 骨架与 document-first 路线图

> 状态：design；最后核对：2026-10-26。
>
> 本文回答一个架构问题：**eikonal 的每个面板都是 document，txt / md / eik 只是
> 不同能力的 document mode。** 目标、阶段、验收和风险都写在这里；当前能力状态仍只在
> [status.md](status.md) 维护，不复制到本文。
>
> 相关：[architecture.md](architecture.md)、[document-model.md](document-model.md)、
> [mode-system.md](mode-system.md)、[command-layer.md](command-layer.md)、
> [extending.md](extending.md)。

## 0. 一句话

**Document 是编辑面，mode 是能力层，buffer/Cluffer 只是一个存储后端。**

- 面板（主编辑区、帮助、聊天、包列表、document 窗口）都显示一个 document；
- mode 决定这个 document 允许哪些节点、哪些编辑操作、如何解析/序列化、用哪个 surface；
- txt / md / eik 不是三套架构，而是同一个 document surface 上的三档能力；
- 主编辑区最终也走 document surface；Cluffer 退到 txt / md 的文本存储与 undo 后端。

## 1. 现状核对（2026-10-26）

### 1.1 已经成立的

| 层 | 现状 | 证据 |
| --- | --- | --- |
| 节点协议 | 文本、line-break、inline-object、block；位置、范围、注解、片段、事务、undo | `code/document/` |
| 缓冲区投影 | `standard-buffer` 实现 document 协议，读时投影成节点，写时落回 Cluffer | [`document-adapter.lisp`](../code/base/document-adapter.lisp) |
| 注解 | buffer decoration 投影成 annotation；Markdown 行内样式已经走这条路 | [`document-adapter.lisp`](../code/base/document-adapter.lisp) |
| 渲染 | `node-metrics` / `render-node` / `draw-document`；只读 document 窗口、帮助、包列表、Markdown 预览都能用 | [`renderer.lisp`](../code/gui/clim-esa/base/renderer.lisp) |
| 节点布局 | `layout-document` 量文本框/对象框/块框，做像素 ↔ `(节点下标, run 内偏移)` | [`document-layout.lisp`](../code/gui/clim-esa/base/document-layout.lisp) |
| 可编辑 surface | `M-x show-document-editor`：节点布局、点击、光标、文本 run 写回 buffer、document undo | [`document-editor.lisp`](../code/gui/clim-esa/document-editor.lisp) |
| 模式系统 | major/minor/global minor；命令表、变量、钩子、每缓冲区状态、视图工厂 | [`mode.lisp`](../code/base/mode.lisp)、[`mode-system.md`](mode-system.md) |
| 文件格式 | `.eik` 是可运行的页面形式；纯文本是退化 document | [`file-io.lisp`](../code/base/file-io.lisp) |

### 1.2 还不成立的

1. **主编辑区不是 document surface。** 主窗格仍按 Cluffer 行布局；document 布局只在
   独立窗口里。编辑命令仍直接改 Cluffer item。
2. **mode 不是能力层。** mode 目前决定命令表、变量和视图类；它不声明“允许哪些节点、
   允许哪些操作”。所以 txt 没有“只能纯文本”的约束。
3. **txt 没有 mode。** 没有 `text-mode`，也没有 `.txt` 文件类型；默认 fundamental 视图
   对 inline object 没有限制。
4. **eik 没有 mode。** `.eik` 只是文件格式；打开时把页面元素插进缓冲区，走默认视图。
   没有 `eik-mode`，也没有“全量 document 操作”的入口。
5. **Markdown 只有显示语法，没有编辑语法。** `markdown-mode` 用行级 view + decoration
   显示标题/代码/引用；没有加粗、章节、列表等结构命令。唯一的 document codec 是
   预览/规范化用的 `markdown-document`，缓存从 buffer 文本重新解析，不是可编辑树。
6. **可编辑 document 窗口没有接进 mode。** 它绕过 `make-view-for-buffer`，任何缓冲区
   都能开；不检查能力，也还不是主 surface。
7. **面板的读侧统一、写侧不统一。** 帮助/包列表/主题/预览走 document 窗口；聊天是
   “document 坐标 + 行渲染”的过渡；主编辑区和聊天输入仍各有自己的编辑模型。

### 1.3 一句话判断

> 现在：**document 是读/渲染模型，buffer 是编辑真相。**
>
> 目标：**document 是编辑面，buffer 是 txt/md 的存储后端。**

## 2. 目标骨架

```text
┌─────────────────────────────────────────────────────────────┐
│ Frame / 面板                                                 │
│  主编辑区 · 帮助 · 聊天 · 包列表 · document 窗口             │
└───────────────────────────┬─────────────────────────────────┘
                            │ 一个面板显示一个 document session
┌───────────────────────────▼─────────────────────────────────┐
│ Document surface                                             │
│  layout · caret · selection · hit test · scroll · edit ops   │
│  read-only / editable                                       │
└───────────────────────────┬─────────────────────────────────┘
                            │ 所有写操作走同一套事务
┌───────────────────────────▼─────────────────────────────────┐
│ document session                                             │
│  document + mode + undo/transaction + backend + view state   │
└───────────────┬───────────────────────────┬─────────────────┘
                │                           │
┌───────────────▼───────────────┐ ┌─────────▼─────────────────┐
│ Buffer backend（txt / md）     │ │ Tree backend（eik）       │
│ Cluffer 行/item + decorations │ │ simple-document / blocks  │
│ 源码是 truth；document 是投影  │ │ document 是 truth          │
└───────────────────────────────┘ └───────────────────────────┘
                            │
┌───────────────────────────▼─────────────────────────────────┐
│ Mode capability                                              │
│  允许的节点 + 允许的操作 + parser/serializer + surface class  │
└─────────────────────────────────────────────────────────────┘
```

### 2.1 四条不变量

1. **Document 是编辑面。** 对 editable surface，命令只通过 document 操作改内容；
   buffer/Cluffer 只是后端，不能被命令层直接当成第二套编辑 API。
2. **View state 不进 document。** 光标、选区、滚动、折叠、焦点在 surface/session 上。
3. **所有编辑是事务。** 插入、删除、替换、结构操作、对象修改都进同一个事务/undo 路径。
4. **Mode 是能力边界。** 一个 mode 不能做它没有声明的事情；不能靠“命令表里没绑键”
   来充当安全/一致性边界。

### 2.2 数据真相的分配

| 场景 | 内容真相 | document 的角色 | 保存 |
| --- | --- | --- | --- |
| `.txt` | buffer 文本 | text-run + line-break 投影 | 纯文本 |
| `.md` | buffer 源码 | 源码 + annotation 投影；结构命令改源码 span | Markdown 源码，未改区域逐字保留 |
| `.eik` | document tree | 节点/块/对象的真实序列 | `.eik` 页面（v2 支持块） |
| 只读面板 | builder / 会话 document | 直接 document | 不保存 |

**Markdown 为什么选“源码真相”**：`.md` 的 round-trip 要求高，表格、HTML、引用式链接等
不可能全部无损树化。结构命令应该改源码 span（插入/包裹标记），未编辑区域保持原样；
document 投影负责显示和光标。等 Markdown 有完整的源码映射后，再评估是否升级为
source-preserving tree。

**`.eik` 为什么选“document tree 真相”**：`.eik` 是 eikonal 自己的页面格式，本来就允许
对象、块和注解；它不需要保持“用户手写的 Lisp 源码”逐字不变。打开时构造 document，
保存时序列化；Cluffer 只用于纯文本/兼容路径。

## 3. Mode 能力模型

### 3.1 能力词汇

能力用关键字集合表示，surface 和命令只问关键字，不认具体 mode 类。

| 能力 | 含义 |
| --- | --- |
| `:text.edit` | 插入/删除文本字符，移动文本光标 |
| `:text.markup` | 粗体、斜体、行内代码、删除线等行内属性 |
| `:inline.link` | 链接对象/链接文本 |
| `:inline.image` | 行内图片 |
| `:inline.object` | 任意行内对象（公式、图片……） |
| `:object.edit` | 进入对象内部编辑（公式结构编辑器、图片属性） |
| `:block.heading` | 标题级别 |
| `:block.list` | 有序/无序/任务列表 |
| `:block.quote` | 引用块 |
| `:block.code` | 代码块/围栏 |
| `:block.table` | 表格 |
| `:block.edit` | 块内部结构编辑（嵌套） |
| `:document.read-only` | 只读 surface（帮助、包列表、聊天转录） |
| `:selection` / `:copy` | 选区与复制；只读面板也需要 |

mode 的能力是**允许集合**，不是 UI 提示：`session-edit` 在执行前检查，不满足就报
`document-operation-not-allowed`，不产生半截事务。

### 3.2 三档 mode

| mode | 文件 | 能力 | codec | surface | backend |
| --- | --- | --- | --- | --- | --- |
| `text-mode` | `.txt` | `:text.edit`，最多 `:selection` / `:copy` | plain text ↔ text/line-break | document surface，只显示文本 | buffer |
| `markdown-mode` | `.md` | `:text.edit` + `:text.markup` + `:inline.link` + `:inline.image` + `:block.heading/list/quote/code/table` | Markdown source span（未改区域逐字保留） | document surface；annotation 提供样式 | buffer |
| `eik-mode` | `.eik` | 全部，包括 `:inline.object` / `:object.edit` / `:block.edit` | `.eik` page v2（块 + 对象） | document surface；对象可命中 | tree |
| 只读 document | 帮助/包列表/聊天/主题 | `:document.read-only` + `:selection` + `:copy` + 链接打开 | 不写 | document surface | builder/document |

**注意**：`text-mode` 不是“fundamental 视图换个名字”。它必须真的拒绝 inline object、
block、结构命令；打开一个含对象的旧文件时，要么只读显示，要么显式提示“需要 eik mode”。

### 3.3 Mode API

先不加宏参数，避免 `define-mode` 的宏面继续膨胀；用 CLOS 泛型，扩展可以按类特化。

```lisp
;; 能力：返回关键字列表
(defgeneric mode-document-capabilities (mode))

;; 编辑/只读
(defgeneric mode-document-editable-p (mode))

;; surface：默认沿用 :view-class；需要 session 的 mode 可以覆盖
(defgeneric mode-document-surface-class (mode))

;; 解析/序列化；默认纯文本，markdown/eik 特化
(defgeneric mode-parse-document (mode source &key path))
(defgeneric mode-serialize-document (mode document &key path))

;; 操作检查：session-edit 调用
(defgeneric mode-allows-operation-p (mode operation &key node))
```

默认方法：

```lisp
(defmethod mode-document-capabilities ((mode mode))
  '(:text.edit :selection :copy))

(defmethod mode-document-editable-p ((mode mode))
  t)

(defmethod mode-document-surface-class ((mode mode))
  ;; base 不认识 GUI 的 surface 类；NIL 交给 MAKE-MODE-VIEW 选默认
  ;; document surface，同时仍兼容旧的 :view-class。
  (mode-view-class mode))
```

以后如果扩展作者强烈需要声明式写法，再给 `define-mode` 加
`:document-capabilities` / `:document-codec`，内部仍落到这些泛型上。

### 3.4 Session API

`document-session` 是 surface 和 backend 之间唯一的一层：

```lisp
(defclass document-session ()
  ((document :initarg :document :reader session-document)
   (mode :initarg :mode :reader session-mode)
   (backend :initarg :backend :reader session-backend) ; :buffer / :tree / :builder
   (undo :initform nil :accessor session-undo)
   (view-state :initform (make-view-state) :reader session-view-state)))

(defgeneric session-edit (session operation &key range nodes attributes))
(defgeneric session-undo (session))
(defgeneric session-redo (session))
(defgeneric session-parse (session source))
(defgeneric session-serialize (session))
```

`session-edit` 的顺序固定：

1. `mode-allows-operation-p` 检查；
2. 打开 document 事务；
3. 通过 document 协议插入/删除/替换/改节点；
4. 记录 object edit（如果有）；
5. 提交，通知 surface 重布；
6. 更新 caret/selection（view state，不进 document）。

命令层只调 `session-edit`；不再直接调 `document-insert` / `edit:insert-items`。

## 4. 具体阶段

### Phase A — 契约层（不改 UI）

**目标**：把“能力 + codec + session”定义下来，现有行为不变。

任务：

- 在 `code/base/mode.lisp` 加 §3.3 的泛型与默认方法。
- 加 `mode-document-capabilities` 的关键字常量（或导出关键字）。
- 在 `code/base` 或 `code/gui/clim-esa/base` 加 `document-session` 与 `session-edit` 骨架。
- 加 `document-operation-not-allowed` 条件。
- 现有 mode（markdown）补方法；text/eik 先不注册文件类型。
- 新增 `check-document-capabilities.lisp`：默认能力、markdown 能力、拒绝操作不产生编辑。
- 更新 [mode-system.md](mode-system.md) 的 API 一节。

退出条件：

- `make check` 通过；
- 现有全量审计不回归；
- `check-document-capabilities` 全过。

### Phase B — Surface 基座

**目标**：把 `document-editor` 从“演示窗口”变成可复用的 document surface。

任务：

- 抽出 `document-surface-pane`，接收 `document-session`，不再直接接收 buffer。
- 保留 `show-document-editor` 作为兼容入口：为 buffer 建一个 `:buffer` session。
- 补滚动、选区、可视区布局缓存；光标/点击仍走 `layout-document`。
- 命令表按 session 的 mode 动态选择；只读 session 不绑编辑命令。
- 对象命中：click 先走 `session-object-at`；有 `:object.edit` 能力时交给
  `inline-object-click`，否则只选对象。
- 新增 `check-document-surface.lisp`：buffer session 的文本编辑、只读 session、
  对象命中、滚动/选区基础。

退出条件：

- `check-document-editor` / `check-document-editor-window` 迁移到 surface 后仍全过；
- 只读 session 无法写入；
- 模式能力拒绝时没有半截修改。

### Phase C — `text-mode`

**目标**：txt 真的是纯文本 document，而不是“默认视图碰巧只打字”。

任务：

- 在 core 里定义 `text-mode`（纯文本是核心能力，不需要语言包）。
- `define-file-type ("txt" "text") 'text-mode`；没有后缀的纯文本也回落到它。
- `mode-document-capabilities` 只给 `:text.edit :selection :copy`。
- `mode-parse-document` / `serialize`：纯文本 ↔ text-run + line-break。
- surface 使用 buffer backend；拒绝 inline object / block。
- 打开含对象的旧文件时给显式诊断，不静默降级。
- 新增 `check-text-mode.lisp`：打开/编辑/保存、对象拒绝、undo、只读。

退出条件：

- `.txt` 打开/编辑/保存 round-trip；
- 插入对象/块被 `document-operation-not-allowed` 拒绝；
- 主编辑区仍可用旧路径（Phase F 前不强制切换）。

### Phase D — `eik-mode`

**目标**：`.eik` 成为真正的全量 document mode。

任务：

- 定义 `eik-mode`；`define-file-type ("eik") 'eik-mode`。
- 新建 tree backend：`simple-document`（或 `eik-document`）作为内容真相；surface 直接
  读 document，不再把页面元素插进 Cluffer。
- `mode-parse-document`：`.eik` 页面 → document；保留 read-only 头。
- `mode-serialize-document`：document → `.eik`；先支持现有 flat page，再加 block v2。
- 能力：`:text.edit`、`:inline.object`、`:object.edit`、`:block.heading/list/quote/code/table`、
  `:block.edit`、`:selection`、`:copy`。
- 对象：formula 走现有 `inline-object-click` / 结构编辑器；image/link 先支持选中、
  复制、打开。
- 主编辑区的 `.eik` 入口先走 document surface；Cluffer 只作为纯文本兜底。
- 新增 `check-eik-mode.lisp`：打开/保存 round-trip、文本编辑、对象保留、块、undo、
  read-only 头。

退出条件：

- `.eik` 打开/编辑/保存不丢对象；
- 块结构可序列化（v2）；
- 公式能点入编辑；
- 不再用 Cluffer 作为 `.eik` 内容真相。

**Phase D 的两个子步**：

1. **D1 flat page**：字符串、`:line`、行内对象；等价于现在的 `.eik`，先接 tree backend。
2. **D2 block page**：block 节点、嵌套、页面 v2；同时保留读 v1 的兼容。

### Phase E — `markdown-mode` 结构编辑

**目标**：Markdown 不只是显示标题/粗体，而是能执行结构命令。

任务：

- 明确选择：**源码 span 为 truth**（见 §2.2）。
- 解析结果保留每个 block 的 source span；编辑只改被操作的 span。
- 能力：`:text.edit`、`:text.markup`、`:inline.link`、`:inline.image`、
  `:block.heading/list/quote/code/table`。
- 命令：
  - 粗体/斜体/行内代码：选区包裹/去包裹；
  - 标题级别：设置/提升/降低；
  - 列表/任务列表：切换；
  - 引用/代码围栏：包裹；
  - 链接：插入/编辑；
  - 表格：先只做“识别 + 单元格编辑”，不在第一版做复杂表格结构编辑。
- 所有命令走 `session-edit`，改源码 span；未编辑区域逐字保留。
- 预览仍走现有 `markdown-document` / `document-serialize`；编辑后重新解析。
- 新增 `check-markdown-structure.lisp`：命令、源码保留、undo、round-trip。

退出条件：

- 加粗/标题/列表/引用/代码围栏命令可用；
- 未编辑区域逐字不变；
- Markdown 审计与预览不回归。

### Phase F — 主编辑区切换

**目标**：主编辑区默认走 document surface；Cluffer 行视图退为 fallback。

任务：

- `make-mode-view` / `make-view-for-buffer` 支持返回 document surface（或它的包装）。
- `set-buffer-mode` 切换 surface 时保留光标/滚动/选区（view state 迁移）。
- 命令表、按键、IME、搜索、kill ring、分窗、窗口位置全部接 surface。
- fundamental line view 保留为 `:legacy-line-view` 逃生口；默认不再使用。
- 性能预算：首帧、滚动、输入延迟不超过现有基线的可接受范围；用现有 benchmark
  记录，不写死数字。
- 新增 `check-main-surface.lisp` + 现有全量审计。

退出条件：

- txt / md / eik 三种 mode 在主编辑区都走 document surface；
- 现有全量审计全过；
- IME、搜索、kill ring、分窗回归通过；
- 可以一键切回 line view 做对照。

### Phase G — 面板统一（可选，最后）

- 帮助、包列表、主题页、聊天转录改成 read-only document session；
- 聊天流式 document 直接进 surface，删除“document 坐标 + 行渲染”的过渡层；
- 聊天输入框仍是单独的文本编辑 surface（它不是 document 正文）。

## 5. 接口草图

### 5.1 能力检查

```lisp
(defun ensure-document-operation (session operation &key node)
  (let ((mode (session-mode session)))
    (unless (mode-allows-operation-p mode operation :node node)
      (error 'document-operation-not-allowed
             :mode mode :operation operation :node node))))
```

### 5.2 一次结构编辑

```lisp
(defun markdown-toggle-bold (session range)
  (ensure-document-operation session :text.markup)
  (session-edit session :wrap-inline
                :range range
                :attributes '(:bold t)))
```

Markdown 的 `session-edit` 在 `:buffer` backend 上把 `:wrap-inline` 翻译成源码 span
的 `**...**` 包裹；eik 的 `:tree` backend 直接改 text-run 的 `:bold` 属性。**上层命令
不关心 backend 差异。**

### 5.3 Codec

```lisp
(defmethod mode-parse-document ((mode text-mode) source &key path)
  (declare (ignore path))
  (make-text-document source))

(defmethod mode-serialize-document ((mode text-mode) document &key path)
  (declare (ignore path))
  (document-plain-text document))
```

`.eik` 的 codec 是页面序列化；Markdown 的 codec 是源码序列化 + span 重写。

## 6. 验收与审计

| 阶段 | 新增审计 | 还必须跑 |
| --- | --- | --- |
| A | `check-document-capabilities` | `check-modes`、`check-document-model`、`make check` |
| B | `check-document-surface` | `check-document-editor*`、`check-document-layout`、`check-undo` |
| C | `check-text-mode` | `check-file-io`、`check-document-transaction` |
| D | `check-eik-mode` | `check-document-eik`、`check-formula-click`、`check-kill-ring` |
| E | `check-markdown-structure` | `check-markdown`、`check-chat-document` |
| F | `check-main-surface` | 全量 `make audit`、`make workspace` |
| G | 面板回归 | 聊天/帮助/包列表全量审计 |

每个新模式至少覆盖：

- 打开 → 编辑 → 保存 → 重开；
- 不允许的操作被拒绝且无半截修改；
- undo/redo；
- 只读/可编辑边界；
- 光标、点击、选区；
- 对象/块不丢失。

## 7. 风险与决策

### 7.1 必须避免的

1. **两套真相**：buffer 字节和 document 节点同时可写，必然分叉。txt/md 选 buffer 为
   源码真相，eik 选 document 为真相；同一时刻只有一个写入口。
2. **undo 双记**：document 事务和 Cluffer 原始编辑不能同时成为主历史；Phase A 起
   `session-edit` 只走 document 事务，buffer 的 primitive undo 只作 backend 内部回滚。
3. **Markdown 全树化**：表格、HTML、引用式链接很难无损；先源码 span，等有完整映射
   再升级。
4. **能力靠“没绑键”**：必须 `mode-allows-operation-p` 拒绝，不能只靠命令表。
5. **主编辑区一次性切换**：先 surface 基座 + 独立窗口，再切主编辑区；保留 line view
   逃生口。
6. **块结构硬塞进 Cluffer 行**：eik 的块必须有 tree backend 或 block item；不要用
   line-break 模拟块。

### 7.2 需要定的开放问题

1. **Markdown 是否最终也树化？** 建议先源码 span；只有在结构命令需要跨块/嵌套编辑
   时才升级。
2. **eik 的 tree backend 是 `simple-document` 还是新的 `eik-document`？** 建议先
   `eik-document` 包 `simple-document`，带块/对象编辑状态；格式 v2 再加块。
3. **text-mode 遇到含对象的旧文件怎么办？** 建议显式只读 + 提示切 eik mode；不静默
   丢对象。
4. **对象编辑的焦点模型**：document surface 把“对象内部编辑”交给对象自己的编辑器
   （公式已有），surface 只负责进入/退出和事务边界。
5. **API 版本**：新增 mode/session/codec 公共符号时升 API 到 v4；内置包同步声明。
   Phase A 可以先加内部泛型，稳定后再导出。

## 8. 骨架不变 / 会变

| 不变 | 会变 |
| --- | --- |
| `eikonal.document` 节点/位置/事务协议 | 编辑命令从 Cluffer 直写改为 `session-edit` |
| buffer ↔ document 适配器 | `.eik` 从“插入 buffer”改为 tree backend |
| renderer / `draw-document` / node metrics | 主编辑区 view 从 line view 换成 document surface |
| mode 注册表、命令表、命令可见性 | mode 增加 document 能力/codec/surface |
| 包/API 边界、主题、聊天后端 | Markdown 结构命令、面板 read-only surface |
| 现有全量审计的 gate | 新增 capability/surface/mode 审计 |

## 9. 下一轮的具体起点

按依赖，下一轮只做 **Phase A**：

1. 在 `code/base/mode.lisp` 定义 §3.3 的泛型和默认方法；
2. 在 `code/gui/clim-esa/base` 加 `document-session` + `session-edit` 骨架（先只支持
   text 操作，不接 UI）；
3. 给 `markdown-mode` 补能力方法，给默认 fundamental 补 `:text.edit`；
4. 写 `check-document-capabilities`，验证“允许的操作走事务、不允许的拒绝且无修改”；
5. 更新 `mode-system.md`，只记录新 API，不改状态表。

Phase A 不改用户可见行为；它把后面 B–F 的接口钉死，避免每个 mode 再各写一套编辑路径。
