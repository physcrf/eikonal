# eikonal 设计框架与路线图

> 2026-10-25。描述当前工作树的设计取舍与后续打算；插件系统 Phase 1 已落地，
> document 模型 Phase 0–5 已落地：协议/缓冲区后端、kill ring fragment、注解读写与
> `.eik`、renderer/Document 窗口、命令级事务与 document undo、帮助与聊天默认
> document 视图（聊天排版复用上一版富文本外观）与 API v2。编辑区仍按 Cluffer 行画，是过渡；公共 API 已升到
> v2（document/渲染器），细节状态以代码和审计现跑结果为准（本文不硬编码项数）。
>
> **下一阶段的目标模型**见 [document-model.md](document-model.md)：document 是唯一的
> 持久对象序列，GUI 是它的投影，kill-ring 存 fragment。本文 §6 的主线已经按这个方向
> 调整；当前 buffer/decorations 仍是过渡实现。

## 0. 一句话

eikonal 是一个用 Common Lisp 写的、类 Emacs 的编辑器。设计目标是：**document 是一个连续的
Lisp 节点序列，GUI 只是按规则把它投影出来，面板操作按规则修改这些节点**。文本、富文本、
图片、公式都是节点；语言支持、对象类型和上层功能以**插件**形式接入，核心保持语言中立。
当前实现仍以 buffer + decorations 为过渡，迁移计划见 [document-model.md](document-model.md)。

## 1. 设计目标与边界

### 1.1 要做的

- **编辑**：打字与光标、命令与键绑定、多窗口 / 分区 / 切缓冲区。
- **四类对象**：文本、富文本、图片、公式；都能在缓冲区里逐字编辑或作为整体指认。
- **两种外部表示**：纯文本（UTF-8）与 `.eik`（可运行的 Lisp 页面）。
- **聊天**：每个目录/文件对象挂一条 AI 会话；聊天是语言中立的后端协议，harness 是可选的同进程后端。
- **语言支持**：内置只有 plain text；Markdown 与以后的语言都走插件。
- **可验证**：每个能力尽量有不开窗审计；窗口/键鼠路径另有真窗口探针。

### 1.2 明确不做

- **不做沙箱**。插件就是用户权限下的 Lisp 代码，安全边界是“用户信任这个插件”。
- **不替代 ASDF / Quicklisp**。插件层只补 eikonal 自己的元数据、生命周期与公共 API。
- **不承诺完整热卸载**。ASDF 没有 unload；能撤的是注册表，代码仍在镜像里。
- **不做非 Lisp 插件**。
- **不把 dsh 的 JS workflow 引擎搬进来**。需要流程时扩原生 Lisp workflow，而不是引入 JS 运行时。
- **第一阶段不做网络包索引/应用商店**。先支持本地目录插件。

### 1.3 四条不变量

1. **核心语言中立**：`eikonal.editor` 不依赖任何语言分析器或语言插件。
2. **公共 API 是插件契约**：新插件只依赖 `eikonal.api`，不碰 `eikonal.editor.base::`
   这类内部符号；清单里的 `:API-VERSION` 对不上就拒绝加载。现有内置插件
   （math / rich-text / image）还带一些内部引用，按同一套 API 逐步迁移。
3. **Document 是唯一内容真相**：正文、对象、注解都在 document 里；view 不持有第二份
   正文，只持有光标/选区/滚动/折叠这些 view state。
4. **对象是上下文，界面是投影**：目录/文件是对象，标签页、聊天、模式行都是它的展示；
   聊天模型与 GUI 分离。

## 2. 总体架构

```
┌──────────────────────────────────────────────────────────────┐
│ 应用层   eikonal.editor（frame、窗口/分区、命令、聊天面板、帮助、插件 UI）│
├──────────────────────────────────────────────────────────────┤
│ 编辑核心 eikonal.base + eikonal.syntax.fundamental            │
│          缓冲区、视图/分析器、装饰、模式、钩子、undo、kill ring、文件 I/O │
├──────────────────────────────────────────────────────────────┤
│ 复用层   esclados（ESA）、cluffer、text-editing、print-items    │
├──────────────────────────────────────────────────────────────┤
│ 渲染层   eikonal.clim（CLIM fork）+ eikonal.sdl2               │
└──────────────────────────────────────────────────────────────┘

侧翼：
  eikonal.chat / eikonal.chat.harness   聊天模型与可选后端
  eikonal.extensions + eikonal.api      插件发现、生命周期、公共 API
  eikonal.math / rich-text / image / markdown   插件
  eikonal.typesetting                   独立 TeX 数学排版库
```

依赖方向只有一个：上层依赖下层。`eikonal.editor` 不依赖 `eikonal.extensions`；插件 UI 在
运行时按需加载插件管理器，核心镜像里没有插件也能构建。`eikonal.api` 是**公共边界层**
（facade）：依赖 editor 与 extensions，反向不成立。

**注意：`eikonal.chat` 不是可选侧翼。** `eikonal.editor.base` 直接依赖它（会话模型、消息、
锚点都在 GUI 里用），所以编辑器不能在没有聊天模型的情况下构建；真正可选的是
`eikonal.chat.harness` 后端。侧翼的意思是“不参与基础编辑循环”，不是“可以不要”。

上面是**现状**。目标模型已经在 `eikonal.base` 下面加了一层 `eikonal.document`（Phase 0
已落地：纯节点/片段/注解协议，不依赖 CLIM/Cluffer）；`standard-buffer` 既是它的投影
也是可写的 text 后端（insert/delete/replace 落到 Cluffer 编辑），编辑命令大多已改用它，
表达式结构变换等少数旧路径仍直接驱动 text.editing；迁移步骤见
[document-model.md](document-model.md) §5–§6。

### 2.1 分层职责

| 层 | 系统 | 职责 |
| --- | --- | --- |
| 渲染 | `eikonal.clim*`、`eikonal.sdl2` | 窗口、绘图、字体、事件、presentation；随 `../eikonal.clim/`（绑定在其 `sdl2/`） |
| 复用 | `eikonal.esclados.*`、`eikonal.cluffer.*`、`eikonal.text.editing`、`eikonal.utilities.print-items` | Emacs 风格框架、缓冲区协议、编辑操作协议、对象摘要 |
| 核心 | `eikonal.base` | 缓冲区、视图/分析器协议、decorations、模式、钩子、undo、kill ring、对象、文件读写 |
| 语法 | `eikonal.syntax.fundamental` | 纯文本分析器与基础视图 |
| GUI | `eikonal.editor.base`、`eikonal.editor.fundamental-view`、`eikonal.editor` | 文本窗格、布局、命令表、模式接线、文件、帮助、聊天面板、插件 UI |
| 聊天 | `eikonal.chat`、`eikonal.chat.harness` | 会话模型/后端协议（GUI 硬依赖）；harness 是可选后端 |
| 插件 | `eikonal.extensions`、`eikonal.api`、`eikonal.math/rich-text/image/markdown` | 清单发现、生命周期、公共 API、具体插件 |
| 排版 | `eikonal.typesetting` | TeX 盒树、sp 定点几何、SVG 输出 |

## 3. 核心设计

### 3.1 缓冲区、视图、分析器

> 这一段是**现状**。目标模型把“节点序列”提为 document 协议，Cluffer 只是文本后端；
> 见 [document-model.md](document-model.md)。

- 缓冲区用 **Cluffer** 的行/项协议；一个 item 可以是字符，也可以是任意 Lisp 对象。
- 视图（view）与分析器（analyzer）分离：分析器维护扫描缓存，视图负责几何与绘制。
- 布局**按行实测**：每行有自己的宽高、text style 与装饰；支持一行多段样式、行内对象和软换行。
- 几何协议统一在 `view-line-top/height/width`、`view-position-at-pixel` 等函数上；
  光标、滚动、命中测试走同一套坐标。

### 3.2 四类对象

> 现状是“字符 + decorations + 行内对象”。目标模型把它们统一成 document 节点/注解，
> 但节点粒度仍是 text-run，不是 per-character；见 [document-model.md](document-model.md)。

| 对象 | 实现 | 编辑方式 |
| --- | --- | --- |
| 文本 | 普通字符 item | 逐字编辑 |
| 富文本 | 字符 + decorations（`:text-style` / `:ink` / `:background-ink` / `:presentation`） | 文字可逐字编辑，属性随编辑移动 |
| 图片 | CLIM pattern，实现行内对象协议 | 作为整体 item，可指认 |
| 公式 | `eikonal.typesetting` 的 TeX 盒，行内对象 | 作为整体 item；公式对象可编辑/重排 |

行内对象协议只有三个方法：`inline-object-p`、`inline-object-metrics`、
`draw-inline-object`。新对象类型不需要改核心，按这个协议接进来。

### 3.3 模式与命令

- **major mode** 决定视图、基础命令表、变量默认值；一个缓冲区一个。
- **minor mode** 只叠命令表/钩子；`define-global-minor-mode` 对所有缓冲区生效。
- 命令表按“局部 minor → major → global minor”叠；命令来源进注册表，`C-h` 可查。
- 模式切换会跑 `<名字>-HOOK`；打开文件按“显式 modeline → 目录级 `.eikonal-modes` →
  精确文件名 → shebang → 后缀”自动选 major mode。

### 3.4 编辑基础设施

- **撤销/重做**：命令事务挂在 Cluffer 的四个原始编辑上，成功或出错都提交；命令级的
  document 撤销栈优先，无 document 历史时回落到 Cluffer；装饰也进历史。
- **kill ring**：整个编辑器一个环，`C-w/M-w/C-y/M-y`；环顶同步系统剪贴板。环里存
  `document-fragment`（节点 + 注解），纯文本只是它的投影；从缓冲区剪下的片段还带
  **来源**（源缓冲区、当时的模式、行:列、文件路径），`C-c C-y` 打开查看器，来源行可
  点回原缓冲区/模式/位置（见 [document-model.md](document-model.md) §3）。
- **M-x**：smex 风格选择器（`smex.lisp`）——最近使用/次数/匹配质量排序，前缀/子串/
  fuzzy 匹配，候选旁显示按键；历史和计数存 `smex.sexp`。命令参数仍由
  `extended-command.lisp` 逐项读。
- **增量搜索**：`C-s/C-r` 字面量搜索，输入框为空时搜聊天历史。
- **补全**：`completion-functions` provider 协议 + 浮层会话 + 同步/异步源。
- **帮助**：`C-h` 一族，帮助缓冲区里的命令/变量/模式/源码都是 CLIM presentation。
- **窗口**：多 frame、分区、窗口位置记忆；关窗走窗口管理器事件。

### 3.5 文件表示

- 纯文本：UTF-8，按后缀直接读。
- `.eik`：一个页面写成一个可运行的 Lisp 形式，载入就是跑它；对象由
  `make-load-form` 写成“构造函数名 + 参数”。适合人类阅读、diff、AI `cat`。
- **信任边界**：`.eik` 是可执行 Lisp 页面，打开它等价于 `load` 任意代码。只该打开
  信得过的文件——这条和插件“不做沙箱”是同一类边界，只是入口不同。
- “改没改”通过当前页面形式与上次读写盘时那份比较，不靠单独的 modified 标志。

### 3.6 聊天

- `eikonal.chat`：语言中立的会话模型、消息、锚点目录、后端协议、落盘、历史、折叠、Markdown。
- `eikonal.chat.harness`：可选后端，同进程接 `eikonal.harness`；`minimal` / `standard` 两档。
- GUI 只负责画：聊天面板、输入框、状态行、问答选择框、实时思考行。
- 模型看到的界面上下文是 `app:eikonal-surface`；随回合只带**当前页面**且只在它与盘上不同时带。

### 3.7 数学排版

`eikonal.typesetting` 是独立库：数据模型是 TeX 的节点与盒，几何用 sp 定点整数，输出盒树，
也能输出 SVG。公式插件只负责把盒变成行内对象；核心不依赖排版引擎。

## 4. 插件系统

### 4.1 为什么是插件

用户已明确：**内置语言只保留 plain text，Markdown 也作为插件，其他语言以后都作为插件**。
因此插件系统要解决的不是“再加一个语言”，而是：

- 插件怎么被发现；
- 怎么声明版本、要求的 API、带来的模式/文件类型；
- 怎么加载、初始化、卸载；
- 怎么保证第三方不依赖内部符号；
- 一个插件坏了，怎么不拖垮启动。

### 4.2 模型：目录 + 清单 + ASDF

一个插件是一个目录：

```
~/.eikonal.d/plugins/markdown/
  eikonal-plugin.sexp     ; 纯数据清单
  eikonal.markdown.asd    ; ASDF 系统
  packages.lisp
  view.lisp
  mode.lisp
```

清单只回答“叫什么、版本多少、要哪个 API、装进来会多出什么”；代码加载仍走 ASDF。
清单按数据读（`*read-eval* nil`、`*package*` 绑 keyword），发现阶段不执行代码。

```lisp
(:name "markdown"
 :version "0.1.0"
 :api-version 2
 :description "Markdown major mode"
 :systems ("eikonal.markdown")
 :entry-system "eikonal.markdown"
 :requires ()
 :provides (:modes ("markdown-mode")
            :file-types ("md" "markdown" "mdown" "mkd")))
```

### 4.3 发现与加载

- 内置：`code/extensions/*/eikonal-plugin.sexp`。
- 用户：`~/.eikonal.d/plugins/*/eikonal-plugin.sexp`。
- 额外：`EIKONAL_PLUGIN_PATH`（冒号分隔）。
- 发现只登记 `:declared`，不加载代码；默认一个插件都不加载，包括 Markdown。
- `load-plugin` 按 `:systems` 顺序 `ASDF:LOAD-SYSTEM`，成功后跑初始化函数；
  失败标记 `:failed` 并记录错误，不拖垮启动。
- 已卸载过的插件再次加载时强制重放 ASDF 系统，让模式/文件类型重新注册。

### 4.4 生命周期与 API 版本

状态机：

```
:declared ──> :loading ──> :loaded
    │             └──────> :failed
    └────────────────────> :failed      ; 清单 API 版本不兼容

:loaded / :failed ──> :disabled          ; UNLOAD-EXTENSION
:disabled ──────────> :declared          ; ENABLE-EXTENSION（未加载）
```

- 清单解析时 API 版本不兼容会直接 `:declared → :failed`；
- `ENABLE-EXTENSION` 可把未加载的 `:disabled` 恢复成 `:declared`；
- `UNLOAD-EXTENSION` 从 `:loaded`/`:failed` 进 `:disabled`，并摘掉注册。

- `register-plugin-lifecycle` 登记 `:initialize` / `:teardown`。
- `plugin-api-version` 当前为 **2**（v1 清单仍兼容）；清单里的 `:api-version` 大于它时
  拒绝加载。v2 加了 document 模型与渲染器协议。
- `unload-plugin` 先跑 teardown，再摘模式、文件类型、钩子；状态记 `:disabled`。
- ASDF 代码不会消失；命令表/键绑定的清理是后续阶段。

### 4.5 公共 API

`eikonal.api` 是插件唯一应该依赖的 **eikonal 包**；CLIM 自己的 `make-text-style`、
`define-command-table` 等公开 API 仍可直接用。当前导出：

- 模式/文件类型：`define-mode`、`define-minor-mode`、`define-global-minor-mode`、
  `define-file-type`、`define-file-association`、`define-interpreter-mode`。
- 命令/输入：`define-command`、`bind-key`、`read-minibuffer-line`、`display-message`。
- 视图：`view`、`fundamental-view`、`fundamental-table`、`text-style-function`、
  `invalidate-layout`、`make-eikonal.clim.view`、`analyzer`、`buffer`。
- 对象/装饰：`add-decoration`、`clear-decorations`、`insert-document`、`buffer-text`。
- 钩子：`define-hook`、`add-hook`、`remove-hook`。
- 插件自身：`define-extension`、`plugin-api-version`、`register-plugin-lifecycle`、
  `list-plugins`、`load-plugin`、`unload-plugin`。
- **document（v2）**：`node` / `text-run` / `line-break` / `inline-object` 与节点构造器，
  `document-insert` / `-delete` / `-replace`，位置/范围/注解/片段，`make-simple-document`
  / `make-text-document`，`with-document-transaction` 与 `document-undo` / `-redo`。
- **缓冲区 <-> document（v2）**：`buffer-fragment`、`insert-fragment`、
  `buffer-document-position`、`document-position-buffer-location`、`buffer-document-range`。
- **kill 来源（v2，增补）**：`document-fragment-origins` / `fragment-with-origins`、
  `make-kill-ring-origin`、`kill-ring-origin` 及其
  buffer/name/path/mode/位置访问器、`kill-ring-origin-description`、
  `kill-ring-current-origin` / `-origins`、`open-kill-ring-origin`。
- **渲染器（v2）**：`render-context`、`node-metrics`、`render-node`、`draw-document`、
  `render-text` / `render-inline-object`。插件给新节点类加 `NODE-METRICS` /
  `RENDER-NODE` 方法即可。
- **聊天 document（v2）**：`message-node`、`make-message-node`、`message-node-message`、
  `chat-session-document`。
- **document 窗口（v2）**：`open-document-window`（源是缓冲区/document，可选 builder）；
  文本 box 带链接；点击默认复制 URL 到 kill ring，`*OPEN-LINK-FUNCTION*` 可换成
  打开浏览器的回调。
- **buffer-local-value（v2）**：扩展可按缓冲区存派生状态（Markdown 用它缓存解析后的
  document / 源文本；before-save-hook 在写盘前把编辑过的块规范化写回缓冲区）。
- **bind-key（v2）**：支持单键或键序列（插件可绑 `C-c C-p` 这类多键）。
- **光标/行（v2）**：current-line-number / current-column / buffer-line-string /
  buffer-file。
- **mode codec（v2）**：`document-parse` / `document-serialize`；`:markdown` 精确写回，
  `:markdown-canonical` 规范化标记；块可标 `:EDITED`；内联 run 带原标记包装（**/__/*/_/~~/链接/引用链接/自动链接/裸 URL/图片；*MARKDOWN-IMAGE-RESOLVER* 可把图片 URL 换成 inline object，image 插件加载时
  自动注册本地路径实现）；
  HTML 块整段保留、内部不按 Markdown 解析；与源文本/代码 span，编辑块序列化时
  复用原写法（含转义与 1..N 个反引号的代码 span），未碰到的写法不被规范化；`:markdown-canonical` 才统一标记。Markdown 插件另有「Normalize Markdown buffer」命令把编码结果写回缓冲区，以及
  「Preview Markdown」命令把解析后的 document 开成只读窗口（标记隐藏；builder 每
  0.5 秒重新解析，边写边看）；进入模式时还给行内强调/代码/链接装 decoration。

`check-plugins.lisp` 里有一组“这些符号必须从 `EIKONAL.API` 外部可见”的契约断言；
Markdown 插件本身只通过 API + CLIM 的公开绘图类型拿东西。

### 4.6 Markdown：第一个插件

- `markdown-mode`，命令表继承 `fundamental-table`。
- `.md` / `.markdown` / `.mdown` / `.mkd` 自动关联。
- 行级分类：ATX 标题、引用、无序/有序列表、围栏、分隔线。
- 行级 text style：标题用 sans-serif bold large，引用用 serif italic，正文用 fix；
  行内强调/代码/链接另有 decoration。
- 行内标记、围栏内部和 Markdown document codec 都已接入；编辑器侧仍以行级
  decoration 为主，没有整体换成 text-run + annotation（聊天消息已经是 run 化）。

### 4.7 Phase 1 已验证 / 已知边界

已验证：

- 内置/用户目录发现、清单解析、API 版本检查。
- 生命周期 initialize/teardown、加载失败状态、卸载/重新启用。
- Markdown 模式与 `.md` 关联、卸载后取消关联。
- `M-x list-plugins` / `load-plugin` / `unload-plugin`；真窗口探针 8/8。
- `check-plugins`、`check-markdown` 与 `check-all.sh --full` 通过（项数以脚本输出为准）。

已知边界：

- 没有插件间依赖解析（`:requires` 只登记）。
- 没有设置持久化。
- 卸载不撤命令和键绑定。
- 没有安装/更新/锁文件界面。
- Markdown 编辑器侧仍以行级 decoration 为主；聊天消息已经 run 化，编辑器整体换成
  text-run + annotation 还没做。
- API v1 还是薄封装，后续只能加、不轻易删。

## 5. 当前状态矩阵

| 能力 | 状态 | 说明 |
| --- | --- | --- |
| 核心编辑 / 光标 / 布局 | ✅ | 按行实测、软换行、局部重绘 |
| 模式 major/minor/global | ✅ | 命令表/变量/钩子/自动选模式 |
| 撤销/重做 | ✅ | 按命令分组，装饰进历史 |
| kill ring / 系统剪贴板 | ✅ | 全局环存 `document-fragment`（节点 + 注解 + 来源）；公式/图片/富文本跨缓冲区；`C-c C-y` 查看来源并跳回；系统剪贴板仍只走纯文本 |
| 文件读写 / `.eik` | ✅ | 纯文本 + 可运行页面 |
| 字面量增量搜索 | ✅ | `C-s/C-r`，缓冲区/聊天历史 |
| query-replace / 正则 | ✅ | 字面量 `M-r`、正则 `M-q`（y/n/!/q，分组 `\1`） |
| 补全 provider / 浮层 / 异步源 | ✅ | LSP 客户端未接 |
| 帮助 `C-h` | ✅ | Info 阅读器未做 |
| 多窗口 / 分区 | ✅ | 真窗口探针 11/11、18/18 |
| 聊天 / harness | ✅ | 流式、Markdown、折叠、问答、打断、落盘 |
| 长会话增量重画 | ⚠ | 整段重放仍 1–2 秒量级 |
| 四类对象 | ✅ | 显示/指认已通；复制粘贴走 document-fragment（保留公式/图片/富文本） |
| 统一 document 模型 | ✅ | Phase 0–5 均已落地（项数以 `dev/audits/` 现跑为准）：协议 + 可读写缓冲区后端、kill ring fragment、注解读写与 `.eik`、renderer/Document 窗口、命令级事务与 document undo、帮助与聊天默认 document view（聊天显示复用旧富文本排版）、插件 API v2。编辑区仍按 Cluffer 行画，是过渡；聊天面板的 document 折叠/选择与编辑器 Markdown 行级样式仍在打磨 |
| 插件系统 Phase 1 | ✅ | 发现/清单/API 版本/生命周期/UI；公共 API v2 已加 document/渲染器 |
| 插件系统 Phase 2 | ⛔ | 钩子归属/注册日志、依赖、设置、命令/键绑定清理 |
| Markdown 插件 | ✅ | 行级模式 + 行内 decoration + document codec；编辑器整体 text-run 化未做 |
| 其他语言插件 | ⛔ | 等 Markdown 模板稳定后按同一套加 |
| IME 真键盘 | ⚠ | 合成按键通过；真输入法未验 |
| Info 阅读器 | ⛔ | 建议明确不做或最小化 |
| dsh JS workflow | ⛔ | 不移植；用原生 Lisp workflow |

## 6. 后续路线

主线是 [document-model.md](document-model.md) 的 Phase 0–5；插件生态和日常体验并行，
不改变主线顺序。**先让 document 成为唯一内容真相，再谈更多对象类型和插件。**

### 6.1 主线：document 模型（Phase 0–5）

1. **Phase 0 / 协议（已完成 2026-10-23）**：新增 `eikonal.document`
   （node/document/position/range/fragment/annotation），`standard-buffer` 实现文本后端的
   投影；用户可见行为不变。协议审计 `check-document-model` 后来补上写半边并持续扩展
   （项数以脚本输出为准）。
2. **Phase 1 / fragment + kill-ring（已完成 2026-10-23）**：kill-ring 条目是
   `document-fragment` + 纯文本投影；`C-w/M-w/C-y/M-y` 支持混合文本、公式、图片、
   富文本。这是第一个闭环，也是“连续 Lisp 对象”最直接的验证。
3. **Phase 2 / annotation 与 `.eik`（已完成 2026-10-23）**：`decorations` 收敛成
   annotation 协议（缓冲区可读/加/清注解）；富文本样式、`:presentation`、链接统一走
   span；`.eik` 从 document 的节点 + 注解序列化，纯文本是退化 document。

Phase 3–5（renderer/Document 窗口、命令级事务与 document undo、聊天/帮助 document
view 与 API v2）见 §6.3；项数以 `dev/audits/` 现跑为准。

验收：`check-all.sh --full` 保持通过；新增协议测试；跨缓冲区复制公式/富文本；`.eik`
往返不丢样式与对象。

### 6.2 并行：正确性与日常体验

- **钩子归属 / 注册日志**：`retire-extension` 目前对清单里的每个 hook 调 `clear-hook`，
  会误清核心或其他插件挂上的函数。加载时记录归属，卸载时倒序撤销；命令用 CLIM 的
  `remove-command-from-command-table`，键绑定记录旧值并恢复。**正确性问题，优先修。**
- **长会话重画**：先 profile；把稳定消息前缀与实时尾巴分开缓存，再考虑 output record /
  `updating-output`。不要一上来重写 CLIM 渲染。
- **IME 真键盘**：用 fcitx5/ibus 验 SDL_TEXTINPUT；不通再改 SDL2 后端。
- **Markdown 第二遍**：行内粗体/斜体/代码/链接、围栏内部状态、可选的链接跟随。

### 6.3 后续：renderer / transaction / chat / 插件生态

- **Phase 3 / renderer（已完成 2026-10-25）**：`render-node` / `node-metrics`
  注册表；编辑区的文本/对象绘制与 document 视图共用 `RENDER-TEXT` /
  `RENDER-INLINE-OBJECT`；`DRAW-DOCUMENT` 从节点序列直接画；`M-x show-document-window`
  开一个只读 document 窗口（源是缓冲区引用，不复制正文，带滚动）；块级排版与软换行
  都进了 `DRAW-DOCUMENT`（窗口按窗格宽折行）。fundamental view 的布局仍按 Cluffer 行
  （共享的是绘制原语）；插件列表、帮助与聊天默认 document view（聊天的显示行复用旧富文本视图的排版）。builder 窗口会
  周期性重画（聊天 document 因此能自动跟上流式回答并默认贴底；手动滚走停止跟随，
  滚回底部恢复），静态缓冲区源仍按 `g`。
- **Phase 4 / transaction + undo（已完成）**：`SIMPLE-DOCUMENT` 的所有编辑走
  `with-document-transaction`；编辑区的**删除、打字、`.eik`/对象插入（含公式/图片/
  富文本）、补全、大小写、空白命令、yank-pop 与聊天输入**都走 document 写路径。
  缓冲区支持 `WITH-DOCUMENT-TRANSACTION`、变更监听者与回滚；每个命令再包一层
  document 命令事务，事务在 Cluffer 的四个原始编辑上记录逆操作，命令成功或出错都提交
  （部分编辑仍可撤销），连续打字合并；`C-_`/`C-?` 优先走 `DOCUMENT-UNDO`/`REDO`，
  没有 document 历史时回落到 Cluffer。表达式结构变换/transpose 的写路径仍是旧的，
  但它们的原始编辑也进命令事务，撤销同样覆盖。
- **Phase 5 / chat document + API v2（已完成 2026-10-25）**：公共 API 已升到 v2（document 模型 + 渲染器协议 +
  缓冲区桥）；聊天消息包成 message-node，整个会话投影成 simple-document；聊天面板
  默认走 document 视图（像素滚动/跟随底部/滚轮），但显示层复用上一版富文本/折叠视图
  的排版（右侧用户气泡、折叠摘要、表格/代码卡，即 dsh web 对齐外观）；`C-c C-d` 切到
  旧的分页富文本视图，document 窗口仍可用 `M-x show-chat-document`。Markdown 的粗体/斜体/代码/
  删除线/链接与表格都落成 text-run/块节点；`CHAT-MD-SERIALIZE-BLOCKS` 把块写回
  Markdown（行内属性用规范标记、连续代码行合成围栏、表格对齐回到分隔行）；块上带
  `:SOURCE`，未编辑的块优先原样写回，能精确 round-trip 源文本；`DOCUMENT-PARSE`/
  `DOCUMENT-SERIALIZE` 的 `:MARKDOWN` codec 已把 Markdown 文本接到
  `MARKDOWN-DOCUMENT`（块 + 展平节点 + 源文本），parse→serialize→parse
  的语义/精确两种 round-trip 都有审计。旧的行视图仍构建，C-s/C-r 与折叠命令继续有效；聊天面板按
  message-node 的绘制框做消息级/字符级选择复制（text-run 框 + 光标/选区，点击、拖动、
  方向键移动、Shift 方向键扩展、C-a/C-e 行首行尾、C-左/右按词、C-上/下逐段、C-SPC mark、C-x h 字符全选、C-c C-w、Esc；点击后面板接管键盘焦点）；过程
  消息按 `CHAT-MESSAGE-DEFAULT-FOLD-P` 默认折成一行摘要，Tab 展开/收起选中消息；
  `C-s`/`C-r` 历史搜索在 document 模式下选中命中的消息，命中子串用字符选区高亮，
并滚到它的框；
  `C-c C-m` 把整段会话按 Markdown 复制到 kill ring（角色标题 + 各消息块）。剩下的是把
  面板的折叠/选择完全建在节点坐标上，以及把编辑器 Markdown 的行级样式整体换成
  text-run + annotation；帮助与聊天默认 document view（聊天显示复用旧富文本排版）。
- **插件生态**（排在 document 主线之后）：依赖/版本、设置、`list-plugins` 完整化、
  本地安装/锁文件/`reload-plugin`；网络索引最后做。

### 6.4 明确降级/不做

- **Info 阅读器**：除非 `C-h i` 成为硬需求，否则不做完整 Info；最多最小解析器。
- **dsh JS workflow**：不移植 JS 引擎；需要并行/DAG 就扩原生 Lisp workflow。
- **沙箱/非 Lisp 插件**：不做。
- **完整热卸载**：不承诺。
- **per-character 节点 / 通用文档树**：不做；默认 text-run + 必要块节点。

## 7. 质量与验证

```sh
./dev/check-all.sh          # 结构 + 无窗构建（快）
./dev/check-all.sh --full   # 另跑 17 个审计（19 阶段：document、渲染、聊天、isearch、
                            #   help、插件、Markdown、kill-ring、smex 等）
python3 tools/check-style.py
```

- 不开窗审计：`dev/audits/check-*.lisp`，结论以 `@@@` 行输出。
- 真窗口探针：`dev/repl/test-*.lisp`、`check-live-*.lisp`、`probe-*.lisp`。
- 每个新插件至少有一个审计；接口变更要更新 `check-plugins` 的 API 契约断言。
- 文档中的断言数字以最近一次实测为准，不靠记忆累加；当前状态文档不再写死项数，
  以 `dev/audits/` 脚本输出为准。

## 8. 文件地图

| 路径 | 内容 |
| --- | --- |
| `code/base/` | 语言中立核心：缓冲区、视图、装饰、模式、undo、kill ring、对象、文件 I/O（当前实现；过渡期做 document 文本后端） |
| `code/document/` | `eikonal.document` 协议：nodes、position/range、annotation、fragment、`simple-document`；transaction/undo 已在 `code/base/document-adapter.lisp` 接到缓冲区 |
| `code/syntax/fundamental/` | 纯文本分析器与视图 |
| `code/gui/clim-esa/` | GUI、命令表、窗口/分区、文件、帮助、插件 UI、kill-ring 查看器；`chat/` 是聊天面板的 GUI 文件 |
| `code/chat/` | 聊天模型、落盘、折叠、Markdown；`harness/` 是可选后端 |
| `code/plugin-manager/` | 插件清单解析、发现、生命周期与加载（`eikonal.extensions`） |
| `code/extensions/` | 插件实现：math、rich-text、image、markdown，每个目录带 `eikonal-plugin.sexp` |
| `code/api/` | `eikonal.api` 公共包 |
| `typesetting/` | TeX 数学排版引擎（独立库） |
| `esclados/`、`cluffer/`、`text-editing/` | 收编的 ESA、缓冲区、编辑操作库 |
| `dev/` | 审计、REPL 探针、截图、构建脚本 |
| `documentation/` | Markdown 设计/进度文档（本文、document-model、rich-text、mode-system、chat 等）；`legacy/second-climacs-book/` 是历史 TeX 手册 |
| `../eikonal.clim/` | 仓外 CLIM fork（含 SDL2 后端与 `sdl2/` 绑定） |

## 9. 关键决策记录

| 决策 | 理由 |
| --- | --- |
| document 是唯一内容真相，GUI 是投影 | 对象、注解、顺序只有一份；面板只做 view + 命令 |
| kill ring 存 document-fragment | 连续节点 + 注解才是“复制一段文档”；纯文本只是投影 |
| 先用适配器迁移 Cluffer/decorations | 不一次性重写编辑命令；每阶段保持测试通过 |
| 核心只保留 plain text，语言支持全走插件 | 核心不被某门语言拖住；Markdown 先做样板 |
| 插件 = 清单 + ASDF，不另造包管理器 | ASDF 已解决编译与系统依赖；插件层只补 eikonal 语义 |
| 清单是数据，不是可执行代码 | 发现阶段不执行未知代码；`*read-eval*` 关掉 |
| 公共 API 单独成包并版本化 | 第三方不依赖内部符号，核心才敢改 |
| 插件代码可信、不做沙箱 | Lisp 插件无法安全隔离；诚实说明边界 |
| “禁用”可靠，“卸载”诚实 | ASDF 没有 unload；能撤注册就撤，撤不掉说清楚 |
| Markdown 先做行级 MVP | 先跑通“模式 + 文件类型 + 视图 + 清单”整条路 |
| 长会话先 profile 再改渲染 | 避免为性能重写 CLIM 增量重画却修错瓶颈 |
| 不移植 dsh JS workflow | 成本高、维护面大；原生 Lisp workflow 足够 |

---

相关文档：[README](../README.md)、[document-model](document-model.md)、[local-progress](local-progress.md)、
[rich-text](rich-text.md)、[mode-system](mode-system.md)、
[chat-transcript-buffer](chat-transcript-buffer.md)、[help-system](help-system.md)。
