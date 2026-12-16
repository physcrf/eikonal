# 插件扩展协议：core 不认插件

> 状态：current（协议于 API v11 落地；当前运行时 API 15）：阶段 0 的 details/运行时合并、阶段 1 的 kind
> 自注册、阶段 2 的 face 归位、阶段 3 的 PDF platform provider、阶段 4 的
> resolver/context、阶段 5 的 legacy constructor 表都已完成；本文保留设计动机与边界。
> 最后核对：2026-12-04（默认包加载 `:selected` 口径复核；SM1 `eikonal.smex` 归 core；HX1 `:link` 归 core、EF1 `:placeholder`、9→7 包后的复核）。
> 术语：本文的「运行时工具 / 运行时 provider」在代码里仍叫 `platform-*`
> （如 `register-platform-provider`），是运行时内省接口的历史命名；不是项目定位里的
> 「平台」。2026-11-07 起项目定位是个人工作室（[architecture.md §1.0](architecture.md)）。
> 
> 相关：[architecture.md](architecture.md)、[document-model.md](document-model.md)、
> [extending.md](extending.md)、[package-system.md](package-system.md)、
> [theme.md](theme.md)、[rich-text.md](rich-text.md)。
> 
> 目标：所有扩展插件（markdown / latex / ebib / pdf / loom）走同一套扩展协议；
> core 内 eikon/math/image/sketch 子系统也按同一协议接入；core 不出现具体插件的类、kind、face、resolver 或
> `(find-package :eikonal.xxx)`。应用层可以继续默认加载内容子系统（math/image），
> 但 core 必载闭包不替它做决定。
>
> **HX1（2026-11-27）**：`eikonal.link` 已并入 core 的 `eikonal.hyperlink`
> （不再是插件），本文把它当插件示例的地方以
> [hyperlink-system.md](hyperlink-system.md) 为准；旧包名/旧构造器已删除。
> **SM1（2026-12-01）**：`eikonal.smex` 已并入 core（`code/smex/`），随
> `eikonal.editor` 默认加载；不再是运行时包/插件，没有安装清单与生命周期。

## 0. 一句话

**core 只定义协议和注册表；插件加载时自注册；应用层决定默认加载哪些插件。**

渲染靠 CLOS 分派，分类靠 kind 注册，颜色靠插件 `defface`，解析靠 resolver 注册，
运行时工具靠 provider 注册，文件缺包靠通用占位/解析。core 不需要知道“math 这个包”。

> 术语：`eikonal.rich-text`、`eikonal.theme` 和 `eikonal.fold` 都是 **core ASDF 系统**，
> 没有 `eikonal-package.sexp`，不是可安装包；随树发布的**内置包**目前只有
> `code/themes/` 下的主题包（`eikonal-light` / `eikonal-dark` /
> `eikonal-contrast`）。`eikonal-chat-dsh` 是主题文件，不是包。下面说“所有插件”
> 时，默认指对象/功能插件；主题包走包协议，不走对象扩展协议。

### 实施进度

| 阶段 | 状态 | 说明 |
| :--- | :--- | :--- |
| 0 | 部分 | `document-object-details` + platform 合并已落地；`check-extension-neutrality` 曾落地，2026-11-23 随门禁收缩退役 |
| 1 | 已落地 | kind 自注册、marker/内置 kind 删除、API v11、teardown |
| 2 | 已落地 | `formula` / `markdown-*` 由插件 `defface`；`link` 保留为 core 通用 UI 色 |
| 3 | 已落地 | PDF 渲染注册为 `:pdf-page` provider；formula-path 已改用 details |
| 4 | 已落地 | 统一 inline resolver 注册表；chat 只绑 Markdown context，不再持插件变量 |
| 5 | 部分 | 旧构造名改为 file-io 的通用数据表；文件头 `eikonal-requires` / 自动加载未做 |
| 6 | 未开始 | 清单、文档、API 收口 |

## 1. 问题

### 1.1 迁移前的耦合（阶段 0 前；P0 已在本轮落地）

> 下面的行号是阶段 0 前的快照；阶段 1 已删除 marker / 内置 kind，保留此节是为了
> 说明改动理由，不是当前代码的索引。

core 里仍然有具体插件的知识，不只是 math：

| 位置 | 现在的知识 | 类型 |
| :--- | :--- | :--- |
| [objects.lisp](../code/document/objects.lisp#L27) | `rich-text-object`（core 自己的文本对象 marker，保留） | 类 |
| [objects.lisp](../code/document/objects.lisp#L28) | `math-formula-object` / `image-object` 两个插件 marker 类 | 类 |
| [objects.lisp](../code/document/objects.lisp#L79) | `*builtin-document-object-kinds*` 固定五类 | kind |
| [objects.lisp](../code/document/objects.lisp#L148-L152) | `document-object-kind` 的 math/image 方法 | 分派 |
| [objects.lisp](../code/document/objects.lisp#L38-L75) | `placeholder-object`（旧 `foreign-object` 是子类） | 占位 |
| [platform.lisp](../code/gui/clim-esa/platform.lisp#L153-L161) | `(find-package :eikonal.math)` 取 formula-path | 内省 |
| [platform.lisp](../code/gui/clim-esa/platform.lisp#L371-L393) | 直接找 `PDF` 包符号渲染页面 | 运行时工具 |
| [typeset-paint.lisp](../code/typesetting/clim/paint.lisp#L15-L22) | 绑定 `EIKONAL.IMAGE:*AUTO-FIT-WIDTH*` | 布局 |
| [message-node.lisp](../code/chat/message-node.lisp#L39-L43) | chat 持有 `*markdown-math-resolver*` / `*markdown-image-resolver*` | 解析 |
| [message-node.lisp](../code/chat/message-node.lisp#L62-L68) | chat 按包名找 `EIKONAL.LINK` / `EIKONAL.MARKDOWN` | 解析 |
| [message-node.lisp](../code/chat/message-node.lisp#L280-L292) | chat 绑定 `EIKONAL.IMAGE:*IMAGE-BASE-DIRECTORY*` | 上下文 |
| [faces.lisp](../code/theme/faces.lisp#L408-L410) | `help-title` 继承 `markdown-heading` | face |
| [faces.lisp](../code/theme/faces.lisp#L412-L416) | `link` face 在 core | face |
| [faces.lisp](../code/theme/faces.lisp#L474-L510) | `markdown-*` / `formula` face 在 core | face |
| [page-whitelist.lisp](../code/page/page-whitelist.lisp) | 页面操作符白名单与解释器 | 文件 |

另外，迁移前 `eikonal.api` / `eikonal.document` 还导出 `math-formula-object`、
`image-object`（[api/packages.lisp](../code/api/packages.lisp#L195)、
[api/packages.lisp](../code/api/packages.lisp#L788)、
[document/packages.lisp](../code/document/packages.lisp#L31)）；阶段 1 已删除。

> 以上是阶段 0 前的状态。阶段 1 已删除两个 marker 类、内置 kind 和导出，
> API 升到 v11；保留此节只为说明为什么这样改。

### 1.2 后果

- 新增一种对象（例如图表、化学式、视频）必须改 core 的 kind 列表、marker 类、
  导出、主题和可能的 platform 分支；包无法只靠 `eikonal.api` 完成。
- “内置五类”这个不变量把扩展点写死；实际上 link 已经迁出，文档与代码已经漂移
  （[document-model.md](document-model.md) §2.3、[architecture.md](architecture.md) §3.2）。
- 卸载/重复加载/测试隔离困难：kind、face、resolver 分散在 core 和插件两边。
- 主题在插件未加载时可能引用不存在的 face（`help-title` → `markdown-heading`），
  查询链会报 `unknown-face-error`。
- 新插件要读 core 源码才知道该注册什么，扩展协议不可发现。

## 2. 目标与非目标

### 2.1 目标

1. 新增一种文档对象，只改插件：定义类 + 实现行内对象泛型 + 注册 kind + 声明 face。
2. 新增一个 Markdown 行内语法解析器，只改插件 + markdown：注册 resolver。
3. 新增一个运行时工具（例如 PDF 页渲染），只改插件：注册 provider。
4. core 在没有**任何**可选包时能构建、启动、渲染纯文本/富文本/缺包占位。
5. 所有插件使用同一套注册/生命周期清单，加载顺序可交换（在声明依赖内）。
6. 应用层（`eikonal.eikon` / `run.sh`）继续默认加载 math/image，保持开箱即用；link 已是 core。
7. 文档、审计和 API 版本能反映“core 中立、插件自注册”。

### 2.2 非目标

- 不做真正的热卸载：ASDF 没有 unload，CLOS 方法会留在镜像里；只能撤注册表。
- 不把 `.eikon` 改成非 Lisp 数据格式；`make-load-form` 继续是序列化边界。
- 不引入沙箱/权限模型；可选包仍是用户权限下的 Lisp 代码。
- 不要求所有主题文件都不出现插件 face 名；主题是数据，插件负责定义默认值。
- 不为了抽象而删除 `:plain-text` / `:rich-text` / `:foreign` 这三个 core 词汇。

## 3. 设计原则

1. **core 只知道协议，不知道包名。** 代码里不出现 `eikonal.math` / `eikonal.image` /
   `eikonal.math` / `PDF` 等可选包符号，也不 `find-package` 它们。
2. **行为走 CLOS，数据走注册表。**
   - 怎么量、怎么画、怎么点：`inline-object-*` / `node-*` 泛型，插件加方法。
   - 有哪些 kind、face、resolver、platform tool：显式注册表，插件加载时登记。
3. **插件拥有自己的词汇。** 自己的类、kind、face、resolver key、platform provider
   都由插件定义；core 只提供命名空间和查询函数。
4. **加载时自注册，卸载时撤登记。** 用 `register-package-lifecycle` 的 `:teardown`
   撤 kind / resolver / provider；face 和 CLOS 方法按 Lisp 的限制保留。
5. **core 默认关闭，应用默认开启。** core 不预加载任何可选包；`eikonal.eikon` 的
   `:requires` 和 `run.sh` 的 `EIKONAL_PACKAGE_AUTO_LOAD`（缺省 `:selected`）决定默认体验。
6. **优先使用已有模式。** core 的 `eikonal.hyperlink` 和 `eikonal.eikon` 的
   `:embedded-document` 已经是正确模板，不为 math 另造一套。

## 4. 统一扩展模型

### 4.1 扩展点总表

| 扩展点 | core 提供 | 插件提供 | 注册/分派 |
| :--- | :--- | :--- | :--- |
| 文档对象 kind | `document-object-kind` 泛型、注册表 | 类、kind 方法、纯文本投影 | `register-document-object-kind` |
| 行内对象渲染 | `inline-object-*` 泛型 | 度量、盒、绘制、presentation、点击 | CLOS 方法 |
| Markdown 行内解析 | resolver 注册表 + 调用点 | resolver 函数 | `register-inline-resolver` |
| face | `defface` / `theme-face-*` | 自己的默认 face | `defface`（加载时） |
| 内省 | `document-object-details` 泛型 | 自己的摘要字段 | CLOS 方法 |
| 运行时工具 | provider 注册表 | 自己的工具函数 | `register-platform-provider` |
| 模式/文件类型/命令 | 已有 `define-*` 注册表 | 自己的声明 | 已有 API |

### 4.2 文档对象 kind

core 只保留四个内置 kind：

```lisp
;; eikonal.document
(defparameter *builtin-document-object-kinds*
  '(:plain-text :rich-text :foreign :placeholder))
```

- `:plain-text` / `:rich-text` 属于 core 的文本模型。
- `:placeholder` 是缺包占位（EF1 起），必须由 core 命名；`:foreign` 是它的退役
  兼容 kind（`foreign-object` 仍是 `placeholder-object` 的子类）。
- `:math-formula` / `:image` / `:pdf-image` / `:embedded-document` 由插件注册；
  `:link` 由 core 的 `eikonal.hyperlink` 注册（HX1）。

插件模式：

```lisp
;; eikonal.math，加载时
(defclass formula () ...)            ; 不再继承 eikonal.document:math-formula-object

(defmethod api:document-object-kind ((object formula))
  :math-formula)

(defmethod api:document-object-plain-text ((object formula))
  (format nil "~s" (formula-expression object)))  ; 可选：纯文本投影

(api:register-document-object-kind :math-formula "eikonal.math")
```

约定：

- 一个插件可以注册多个 kind（pdf 的 `:pdf-image` / `:pdf-page`）。
- `document-object-kind` 返回 NIL 的对象仍然可以显示；它只是没有语义分类。
- kind 只用于分类/能力/内省，不用于绘制分派；绘制永远走 CLOS。
- `document-node-capability` 对未知 kind 继续落到 `:inline.object`
  （[mode-document.lisp](../code/mode/mode-document.lisp#L71-L83)）。如果某个 kind 需要专门能力
  （例如 `:inline.math`），给注册表加可选 `:capability`，core 只查表，不写名字。

### 4.2a 文档块 kind（2026-11-05 方向）

块和行内对象一样是 document 的开放词汇，但共同 kind 由 core 侧的共享系统定义，
不是各语言包自己造一套：

- 共同 kind：`:heading` / `:list` / `:list-item` / `:quote` / `:code` /
  `:table` / `:table-row` / `:table-cell` / `:rule` / `:raw`。
- 语言包负责把语法映射到这些 kind，并实现自己的 codec 方法；不另起节点类族。
- `.md` / `.eikon` 是同一套 document 模型，格式差异在 codec；块内位置用路径
  （UD1）。
- `block` 节点协议与 Markdown/聊天的块表示已统一（UD1 Stage 0–5）；见
  UD1。

### 4.3 行内对象渲染

这部分**不需要新协议**，现有泛型已经足够：

```lisp
api:inline-object-p
api:inline-object-metrics
api:inline-object-typeset-box
api:draw-inline-object
api:inline-object-presentation-type
api:inline-object-click
api:inline-object-insert-character
api:inline-object-delete
api:inline-object-newline
api:inline-object-kill
api:inline-object-paragraph
api:inline-object-move
api:inline-object-enter
api:inline-object-text-like-p
api:inline-object-caret-p
api:inline-object-undo
api:inline-object-redo
```

**规则只有一条**：任何会改动「光标处」内容的编辑动作（插入字符、退格/删除、Enter）都
先问对象——对象吃掉就按它的来，没吃才执行文本编辑。C-k 与段落移动也走同一条规则：
`inline-object-kill` 让对象吃掉 C-k（公式清当前格内容、保留槽，与 C-c C-k 的删格分开）；
`inline-object-paragraph` 让对象先处理 C-↑/C-↓（公式退出结构编辑后返回 NIL，段落仍按
文档单位走），这样不会出现“文档光标走了、对象焦点还藏着”（CM2.2，2026-12-08）。普通 Backspace 在公式右侧
（光标落在后一个节点的 0 列）用 `:backward-enter` 问对象：公式先进入并从最后一叶
删一格；`C-Backspace` 不走这条，仍整块删。解析对象是 `INLINE-OBJECT-AT-POSITION`
（document + position，跟后端无关），调用点是文档面的
`DOCUMENT-SURFACE-TRY-INLINE-OBJECT-*` 与缓冲区那条 `COM-INSERT-ITEM`。2026-11-22 之前
这两条前端各写一套，Newline 一处漏问，换行就插到了公式前面。

`inline-object-text-like-p` 是给「显示文字本身就是正文」的对象用的开关：返回真时，
普通左右键落到对象上会直接进入其显示文字的字符位置，离开到边也直接接着走相邻文本，
不再额外停在对象边界；默认 NIL，公式/图片仍保留自己的边界停靠位。引用
（`citation-object`）用它把 `[15, 16, 17]` 当成可逐字走动的字符串，并把字符到 key
的映射报给 minibuffer。

core 的 `:inline-object` 节点只做转发（[renderer.lisp](../code/gui/clim-esa/base/renderer.lisp#L143-L155)、
[typeset-paint.lisp](../code/typesetting/clim/paint.lisp#L62-L100)）。
插件负责：

- 有 TeX/自排版盒的对象实现 `inline-object-typeset-box`；
- 其他对象实现 `inline-object-metrics`；
- 需要子盒命中的对象通过盒的 `box-source` 给出路径；
- 需要就地编辑的对象实现 click/insert/delete/undo/redo。

### 4.4 Markdown / 聊天 resolver

统一注册表已经落在 `eikonal.document`（document 词汇的公共面），由
`eikonal.api` 再导出；chat / markdown 不再持有插件专用 resolver 变量：

```lisp
;; 注册键是“行内语法种类”，不是包名
(api:register-inline-resolver :math #'math-markdown-resolver)
(api:register-inline-resolver :image #'image-markdown-resolver)
(api:register-inline-resolver :link #'link-markdown-resolver)

(api:inline-resolver :math)  ; => 函数或 NIL
```

resolver 统一接收 `(payload context)`，context 是
`eikonal.document:inline-resolver-context`：

```lisp
(defstruct inline-resolver-context
  (base-directory nil)   ; 相对图片/文档路径的基准目录
  (source nil)           ; 可选：来源消息/文件
  (mode nil))            ; 可选：:chat / :markdown

;; payload 形状由 key 决定：
;; :math  "…"          （$...$ 的内容）
;; :image (:url ... :alt ...)
;; :link  (:label ... :url ...)

;; 插件加载时
(api:register-inline-resolver :math #'math-markdown-resolver)
;; math-markdown-resolver: (lambda (payload context) ...)
```

Markdown 用动态变量 `*inline-resolver-context*` 传 context；chat 在投影消息时绑定
会话目录。resolver 只返回对象，由 markdown 统一包成 `inline-object`。

- `eikonal.markdown` 负责识别 `$...$`、`![]()`、`[]()` 这些**语法**；它不知道 math /
  image / link 包。
- resolver 由插件在加载时注册；没注册就退回纯文本/alt/label。
- chat 不再持有 math/image/link 专用变量，也不再按包名找 `EIKONAL.LINK` /
  `EIKONAL.IMAGE`。
- `base-directory` 由 chat 的 context 提供，替代
  `call-with-image-base-directory`（[message-node.lisp](../code/chat/message-node.lisp#L280-L292)）。

### 4.5 face

先把两个「theme」分开：

- `eikonal.theme` 是 **core ASDF 系统**，由 `eikonal.editor.base` / `eikonal.api`
  依赖，随编辑器加载；它不是可安装包，也没有 `eikonal-package.sexp`。
- `eikonal-light` / `eikonal-dark` / `eikonal-contrast` 是 `:kind :theme` 的
  **内置主题包**，有清单，包管理器可以安装/发现；它们的文件随树放在
  `code/themes/`，主题加载器也直接按名字找得到。
- `eikonal-chat-dsh` 是随树发布的**普通主题文件**，没有清单和 ASDF 系统，由
  `load-configured-theme` 按名字加载。

主题包只覆盖 face / theme variable，不注册 document kind / resolver / platform
provider；所以它们走包协议，不走对象扩展协议。下面说的「face 由插件定义」指的是
**对象/功能插件**（math/image/markdown），不是主题包。

原则：**face 的默认规格由消费它的插件定义；core 只定义 core 自己的 UI face。**

`link` 是例外：help / chat / 包列表也用这个颜色，所以它是 **core 的通用 UI 语义色**，
不随 link 包迁移；link 对象和 markdown-link 都继承它。对象专属的 `formula` /
`markdown-*` 由各自插件加载时定义：

```lisp
(api:defface formula '((t (:foreground "#4778ff" :background "#f4f7ff")))
  "公式对象的编辑光标、聚焦底色与默认 ink。")

(api:defface markdown-heading '((t (:inherit heading)))
  "Markdown 标题行。")
```

core 侧：

- 删除 `formula` / `markdown-*` 的 `defface`；`link` 保留。
- `help-title` 不再 `:inherit markdown-heading`；core 定义自己的 `heading` face，
  或直接写规格。跨插件的 face 继承是脆弱依赖。
- core 消费可选 face 的地方（chat 的状态行、包列表的表头）用
  `content-face-ink` / `content-face-text-style`（已 `ignore-errors`，见
  [rich-text.lisp](../code/rich-text/rich-text.lisp#L341-L357)），不要直接
  `theme-face-*`。
- 插件里需要主题 face 的地方，要么自己 `defface`，要么 `ignore-errors` + fallback
  （link 已经是这样，[hyperlink-render.lisp](../code/gui/clim-esa/base/hyperlink-render.lisp)）。
- 主题文件里的插件 face 项是**数据**：`custom-theme-set-faces` 只存名字，不要求
  face 已存在；插件 `defface` 之后查询才生效。要严格到“core 不出现插件 face 名”，
  可以把主题项移到插件自己的 `deftheme` 贡献里，但不是第一阶段必须。

### 4.6 内省与运行时工具

**内省**：core 加一个泛型，插件返回自己的摘要字段：

```lisp
;; eikonal.document
(defgeneric document-object-details (object &key offset)
  (:method ((object t) &key offset) nil))
```

platform 合并结果：

```lisp
(append (list :index index
              :offset offset
              :kind (ignore-errors (eikonal.document:node-kind node))
              :object-kind (and object
                                (eikonal.document:document-object-kind object))
              :type ...
              :text ...)
        (eikonal.document:document-object-details object :offset offset))
```

math 实现 `:formula-path`，删除 `platform-formula-path` 和
`(find-package :eikonal.math)`（[platform.lisp](../code/gui/clim-esa/platform.lisp#L153-L161)）。

**运行时工具**：core 保留一个 provider 注册表，PDF 自己注册：

```lisp
(api:register-platform-provider :pdf-page
  :render (lambda (path page &key dpi root) ...)
  :page-count (lambda (path) ...))
```

core 的 `platform-render-page` 只查 `:pdf-page` provider，找不到就报“没有 PDF 渲染
provider”；不再 `(find-package "PDF")`。`platform-render-page` 这个 API 名字可以保留
作为兼容入口，但内部是通用 provider 分派。

### 4.7 布局宽度（图片）

`inline-object-typeset-box` 已经带 `:width`，但 `inline-object-metrics` 和
`draw-inline-object` 没有。图片现在靠 core 绑定 `EIKONAL.IMAGE:*AUTO-FIT-WIDTH*`
（[typeset-paint.lisp](../code/typesetting/clim/paint.lisp#L15-L22)）。

建议统一成：

1. 对象实现 `inline-object-typeset-box`，用传入的 `:width` 算显示盒；图片不再依赖
   core 的 `call-with-image-auto-fit`。
2. core 在绘制 `typeset-object-box` 时绑定一个通用的
   `*inline-object-layout-width*`，或把盒的宽度作为 `inline-object-draw-context`
   传给对象；`draw-inline-object` 不再需要额外的 `width` 参数（避免破坏泛型签名）。
3. 图片的 `inline-object-metrics` 在无盒路径时用这个通用宽度；不再有 core 里的
   image 专用动态变量。

这是本计划里最需要单独设计评审的一节，先做协议草案 + 图片迁移，再推广。

### 4.8 生命周期

每个插件统一：

```lisp
(api:register-package-lifecycle "math"
  :initialize (lambda (descriptor) ...)   ; 可选；多数注册在加载时已完成
  :teardown (lambda (descriptor)
              (api:unregister-document-object-kind :math-formula)
              (api:unregister-inline-resolver :math)
              (api:unregister-platform-provider :math-formula-details)))
```

- `:teardown` 必须撤掉 kind / resolver / provider；face 和 CLOS 方法无法真正卸载，
  文档里写明。
- 测试提供 `reset-extension-registries`（core 侧）或每个插件自己的 teardown，
  防止全局表在审计间串味。
- `link` / `pdf` / `eikon` 已有 teardown 模板（[hyperlink-commands.lisp](../code/gui/clim-esa/base/hyperlink-commands.lisp)、
  [pdf-image.lisp](../../eikonal.pdf/pdf-image.lisp#L116-L121)），math/image/markdown 补齐。

## 5. 现状盘点

### 5.1 按插件（2026-11-01 审查修复后）

| 插件 | 文档对象 | 现在是否符合 | 主要缺口 |
| :--- | :--- | :--- | :--- |
| `eikonal.markdown` | 无（text-run / 属性） | 部分 | face 与解析器都已归插件；`*INLINE-RESOLVER-CONTEXT*` 仍由 chat 按名字 `progv` 绑定（4.5 的上下文协议）；load 时挂的 `before-save-hook` 由包自己的 lifecycle teardown 精确摘除 |
| `eikonal.math` | `formula` / `:math-formula` | 是 | kind / 类 / face / resolver / teardown 都在插件；运行时内省通过 `FORMULA` 上的 `document-object-details` 命中（只写在 `FORMULA-NODE` 上时文档里永远拿不到） |
| `eikonal.image`（UD3 起随 core eikonal 仓分发） | `image-object` / `:image` | 是 | kind / 类 / resolver 在 image 子系统，命令与 teardown 归 core 的 `eikonal`；`*AUTO-FIT-WIDTH*` 仍由 core 的 `call-with-image-auto-fit` 绑定（4.7 的宽度协议尚未做） |
| `eikonal.hyperlink`（HX1 起是 core） | `hyperlink-object` / `:link` | 是（core 组件） | 不再是可选插件；`link` face 与 kind 由 core 登记，旧 `eikonal.link` 已删 |
| `eikonal.pdf` | `pdf-image` / `:pdf-image`；`:pdf-page` provider | 是 | provider 自注册、teardown 撤 kind/provider；core 保留 page/dpi 前置校验，root 在未保存缓冲区回退到 cwd（不再 fail-open） |
| `eikonal.eikon` | `embedded-document` / `:embedded-document` | 是 | teardown 撤格式**和** kind（以前只撤格式） |
| `eikonal.latex` | 无 | 是 | 只走模式/命令/文件类型 |
| `eikonal.ebib` | 无 | 是 | 只走模式/命令/文件类型 |

### 5.2 仍然存在的耦合（按优先级）

1. **P1：`call-with-image-auto-fit`**（[typeset-paint.lisp](../code/typesetting/clim/paint.lisp#L15-L22)）。
   布局专用，需要 4.7 的宽度协议；core 仍按包名探 `EIKONAL.IMAGE:*AUTO-FIT-WIDTH*`。
2. **P2：chat 的 Markdown resolver 上下文**（[message-node.lisp](../code/chat/message-node.lisp#L220-L240)）。
   用 `find-symbol` + `progv` 绑 `*INLINE-RESOLVER-CONTEXT*`，没做成注册式协议。
3. **P2：`eikonal.document:make-link` 兼容入口 + file-io 旧构造名表**（EF1 已删；见 [objects.lisp](../code/document/objects.lisp#L38-L75) 的占位类）。
   阶段 5 的兼容层已退役：EF1 不读旧页面，也没有迁移分支。
4. **P3：`platform-render-page` 的错误文案点名 `eikonal.pdf`**（[platform.lisp](../code/gui/clim-esa/platform.lisp#L440-L450)）。
   只是提示文字，不参与分派。
5. **P3：注释/文档/测试里的 math/link/image 示例**。不参与运行，但会影响
   「core 中立」的审计与认知；原 `check-extension-neutrality` 的源码扫描按允许列表看它们（审计已退役）。

已经做掉的（阶段 0–5）：marker 类与内置 kind、`platform-formula-path` 的包探测、
`formula` / `markdown-*` face 在 core、platform 的 `PDF` 包符号、PDF 围栏的 fail-open、
eikon 的 kind 撤登记、`document-node-capability` 里硬编码的 `:link` / `:image`。

### 5.3 已经符合的模板

- link：类在插件、`document-object-kind` 在插件、`register-document-object-kind`
  在插件（[hyperlink-objects.lisp](../code/gui/clim-esa/base/hyperlink-objects.lisp)）。
- eikon 的 embedded-document：同样自注册（[node.lisp](../code/eikon/node.lisp#L58-L109)）。
- PDF 的 `pdf-image`：自注册 + teardown（[pdf-image.lisp](../../eikonal.pdf/pdf-image.lisp#L108-L121)）。
- pdf 的 `pdf-page` 反例：它继承 core 的 `image-object`，却没有自己的 kind；迁移时
  要么定义 `:pdf-page`，要么把它降成内部对象、不再要求 kind。

## 6. 目标所有权

| 词汇 | 所有权 | 备注 |
| :--- | :--- | :--- |
| `:plain-text` / `:rich-text` / `:placeholder` | core | 文本模型与缺包占位 |
| `:foreign` | core | `:placeholder` 的退役兼容 kind |
| `:math-formula` | math | 插件注册 |
| `:image` | image | 插件注册 |
| `:link` | eikonal.hyperlink（core） | HX1 起不再是插件 |
| `:pdf-image` / `:pdf-page` | pdf | pdf-page 需明确是否作为文档对象 |
| `:embedded-document` | eikon | 已符合 |
| `link` face | core | 通用 UI 色；link 对象 / markdown-link 继承它 |
| `formula` face | math | 从 core 移出 |
| `markdown-*` face | markdown | 从 core 移出 |
| `help-title` / 通用 UI face | core | 不再继承插件 face |
| `:math` / `:image` / `:link` resolver | 对应插件 | 统一注册表 |
| formula-path 内省 | math | `document-object-details` |
| PDF 页渲染 | pdf | `register-platform-provider :pdf-page` |
| 图片自动缩放 | image | 4.7 的宽度协议 |

## 7. 迁移阶段

每个阶段独立可合并、可回滚；先做协议，再迁插件，最后删兼容层。

### 阶段 0：立协议与审计基线（details/运行时合并与首条审计已落地；其余骨架待做）

**改动**

- 新增 `document-object-details` 泛型（默认 NIL）并让 platform 合并；先不改变行为。
- 新增 `check-extension-neutrality` 审计骨架：只检查 core-only 构建、可选包是否
  被意外加载、全局注册表是否可重置；先允许现有泄漏在 allowlist 里。
- 在文档里记录本计划与“core 只认协议”的不变量。

**验收**

- `EIKONAL_PACKAGES=0` 构建/启动不变。
- platform 的节点摘要多一个 `:object-kind` 字段，现有字段不变。
- 审计可运行，但允许当前 P0/P1 泄漏（基线）。

### 阶段 1：kind 所有权（P0；已落地，API v11）

**改动**

- `eikonal.document`：删除 `math-formula-object` / `image-object` marker 类与
  `document-object-kind` 方法；`*builtin-document-object-kinds*` 只留
  `:plain-text` / `:rich-text` / `:foreign`。
- `eikonal.api` / `eikonal.document`：删除 `math-formula-object` / `image-object`
  导出；升 API 版本，写迁移说明。
- math：`formula` 不再继承 marker；定义 `document-object-kind`，注册
  `:math-formula`，加 teardown。
- image：`image-object` 不再继承 marker；定义 `document-object-kind`，注册
  `:image`，加 teardown。
- pdf：`pdf-page` 不再继承 core `image-object`；定义自己的类/kind，或明确它只是
  内部渲染对象。
- 更新测试：`check-document-model`、各插件对象测试。

**验收**

- core-only 下 `document-object-kind-registered-p :math-formula/:image/:link`
  为 NIL。
- math/image/pdf/link 单独加载后，各自 kind 注册成功、对象可分类。
- `.eikon` 页面读回所有对象类型，`make-load-form` 不变。

### 阶段 2：face 所有权（P1；已落地）

**改动**

- `formula` / `markdown-*` 的 `defface` 从 core 移到 math / markdown 加载时；
  `link` 保留为 core 通用 UI 色（help / chat / 包列表也用）。
- core 新增通用 `heading` / `strong` face；`help-title` 继承 `heading`，不跨插件。
- core 消费 face 的地方统一走 `content-face-*` + fallback；包列表的表头改用
  core 的 `:strong`，不再依赖 `:markdown-strong`。
- 主题文件里的插件 face 项保留为数据；插件 `defface` 提供默认值。

**验收**

- core-only 加载时，help/chat/包列表不因未知 face 报错。
- 只加载 markdown 时，`markdown-*` face 存在；只加载 math 时，`formula` face 存在；
  `link` face 始终由 core 提供。
- 主题切换后插件颜色仍生效。

### 阶段 3：内省与运行时 provider（P1/P2；已落地）

**改动**

- math 实现 `document-object-details`，删除 `platform-formula-path` 的
  `(find-package :eikonal.math)`。
- 新增 `register-platform-provider` / `unregister-platform-provider` /
  `find-platform-provider`；`platform-render-page` 改为按 `:pdf-page` provider
  分派；pdf 注册 `:render`，并在 teardown 撤登记。
- 兼容：`platform-render-page` 的签名与返回不变；没有 provider 时报明确错误。

**验收**

- core-only 调 `platform-render-page`：明确“没有 :pdf-page 运行时工具”，不加载 PDF 包。
- 加载 pdf 后：现有 `check-platform-page` 全过。
- math 加载后：`platform-node-at` 仍带 `:formula-path`；math 未加载时没有该字段，
  也不报错。

### 阶段 4：resolver 与上下文（P2；已落地）

**改动**

- `eikonal.document` 加 `inline-resolver-context`、`register-inline-resolver`、
  `unregister-inline-resolver`、`inline-resolver`、`call-inline-resolver`，经 API 导出。
- math/image 在加载时注册 `:math` / `:image`；`:link` 由 core 的
  `eikonal.hyperlink` 注册（HX1）；markdown 调注册表，不再读 chat 的专用变量。
- chat 删除 `*markdown-math-resolver*` / `*markdown-image-resolver*` /
  `*link-node-maker*` 与 `call-with-markdown-resolvers`；用
  `call-with-markdown-context` 把会话目录绑给 markdown 的
  `*inline-resolver-context*`，删除 `call-with-image-base-directory`。
- image 的 base directory 从 context 取，保留 `*image-base-directory*` 作为直接调用
  的兼容回落。
- markdown 仍负责识别 `$...$` / `![]()` / `[]()` 语法；resolver 只返回对象，
  markdown 统一包成 `inline-object`。

**验收**

- core-only + markdown：`$...$` / 图片 / 链接退回纯文本/alt/label，不报错。
- 任意加载顺序（math→markdown、markdown→math、全部）结果一致。
- chat 里相对图片路径按消息来源目录解析；resolver 收到的 context 带正确
  `:base-directory`。
- 卸载插件后 resolver 被撤掉，下一次解析退回纯文本。

### 阶段 5：文件缺包与旧构造名（EF1 已收口）

**改动**

- EF1 删除手写扫描器与 `register-legacy-constructor` 数据表；读取只保留真 CL
  reader + 按需空壳包（[placeholder.lisp](../code/page/placeholder.lisp)）。
- 缺包/运行时失败统一成 `placeholder-object`；导言
  `:requires` 声明 provider，未声明/未加载时不执行构造器。
- `eikonal.document:make-link` 兼容入口已删（旧 `.eik` 后缀也已退役）；写盘只写
  `(link …)` 页面形式。

**验收**

- `.eikon` 页面里的 math/image 构造名在包缺失时保存为占位，源码可写回；link 由
  core 提供，不再有缺包占位。
- 加载对应包后，重新打开页面得到真实对象。
- 旧构造名不再作为兼容面保留；旧页面没有迁移分支。

### 阶段 6：清单、文档、API 收口

**改动**

- `eikonal-package.sexp` 的 `:provides` 增加可选的
  `:object-kinds` / `:faces` / `:resolvers` / `:platform-tools` 元数据；
  只用于发现/审计，不作为注册的替代（防止清单与代码漂移）。
- `define-runtime-package` 接受同样的可选键。
- 更新文档：
  - [document-model.md](document-model.md) §1 不变量 4、§2.3 对象表；
  - [architecture.md](architecture.md) §2.1 / §3.2；
  - [extending.md](extending.md) §3 加对象流程；
  - [theme.md](theme.md) face 所有权；
  - [package-system.md](package-system.md) 清单新键；
  - [rich-text.md](rich-text.md) 行内对象示例；
  - `README.md` 能力矩阵与 `git 提交历史`。
- 升 `eikonal.api` / `eikonal.package` 版本；写兼容表。

**验收**

- 新插件只读 [extending.md](extending.md) 就能完成对象/face/resolver 注册。
- 清单声明的 kind/face/resolver 与实际注册一致（审计）。
- 所有包测试、`make test`、跨仓 `make packages` 全绿（旧 check/audit 门禁已拆）。

## 8. API 与兼容

### 8.1 新增（建议）

```lisp
document-object-details
register-inline-resolver
unregister-inline-resolver
inline-resolver
inline-resolver-context
register-platform-provider
unregister-platform-provider
find-platform-provider
```

如果希望少一点 API，可以把 resolver/provider 的注册函数放到已有
`eikonal.package` 生命周期里，只导出查询函数；但注册函数必须对插件可见。

### 8.2 移除 / 迁移

| 现在 | 迁移 |
| :--- | :--- |
| `eikonal.document:math-formula-object` | math 自己定义类 + kind 方法；不再需要 marker |
| `eikonal.document:image-object` | image 自己定义类 + kind 方法；pdf-page 不再继承它 |
| `*builtin-document-object-kinds*` 的 `:math-formula` / `:image` | 插件 `register-document-object-kind` |
| `platform-formula-path` | math 的 `document-object-details` |
| `call-with-image-auto-fit` | 4.7 的通用宽度协议 |
| chat 的 `*markdown-math-resolver*` 等 | 统一 resolver 注册表 |
| `eikonal.document:make-link` / `eikonal.link:make-link` | 已删；页面写 `(link …)`，旧名不再兼容（HX1） |

删除导出符号是 breaking change：按仓库规则升 API 版本，并在
../git 提交历史 与 [extending.md](extending.md) 写迁移说明。
如果外部已经有包引用这些符号，保留一个版本的 deprecated 别名，下一版删除。

### 8.3 清单元数据

建议的 `:provides` 扩展（可选）：

```lisp
:provides (:modes ("markdown-mode")
           :file-types ("md")
           :object-kinds ("math-formula")
           :faces ("formula")
           :resolvers ("math")
           :platform-tools ("pdf-page"))
```

它不影响加载；用于 `list-packages`、审计和“这个包提供了什么”的发现。真正的注册
仍由代码在加载时完成，清单只做声明与校验。

## 9. 验证与审计

> 2026-11-23 门禁收缩后，下面列出的扩展协议审计已删除；判据保留作历史与手工验收。

### 9.1 新增审计

1. **`check-extension-neutrality`**：
   - 只加载 core（`EIKONAL_PACKAGES=0`），断言没有可选包；
   - core 源码不出现允许列表之外的可选包符号/包名（静态扫描 + 注释白名单）；
   - core-only 下 help/chat/包列表能渲染。
2. **`check-extension-registry`**：
   - 逐个加载插件，断言声明的 kind/face/resolver/provider 已注册；
   - 卸载后断言注册表已撤（CLOS/face 除外，明确记录）；
   - 重复加载/重复注册不产生重复项。
3. **`check-load-order`**：
   - 对 math/markdown/image/link 做加载顺序排列组合，断言解析/渲染一致。
4. **`check-document-object-kinds`**：
   - 所有插件对象的 `document-object-kind` 与注册表一致；
   - `:plain-text` / `:rich-text` / `:placeholder` / `:foreign` 仍是 core 内置。

### 9.2 现有验证

- `make test`、`make smoke`；
- 各同级包 `make test`（markdown/latex/ebib/pdf/loom）与 core 的 eikon/math/image 子系统测试；
- 跨仓 `make packages`；
- `.eikon` 往返审计；
- 主题切换与未知 face 审计。

## 10. 风险与开放问题

### 10.1 风险

- **注册表全局状态**：测试之间串味、重复加载、卸载后残留。需要
  `reset-extension-registries` 和 teardown 约定。
- **加载顺序**：face/resolver/provider 都依赖“先注册后使用”。必须用排列组合审计。
- **CLOS 无法卸载**：卸载后方法仍在；注册表撤了但代码仍能响应。文档必须写清，
  不能假装完整卸载。
- **API 破坏**：外部包可能引用 marker/face/变量；需要版本策略与迁移说明。
- **face 时序**：主题可以先于插件加载；插件 `defface` 后主题值才生效。要保证
  插件未加载时查询不报错（`content-face-*` / fallback）。
- **图片宽度协议**：4.7 需要单独设计；如果处理不好，会把 image 专用逻辑变成
  core 的通用复杂度。
- **文件自动加载**：从页面里的包名自动加载已安装包，涉及可预测性与安全边界；
  默认不做，优先用文件头声明或应用预加载。

### 10.2 开放问题

1. `register-inline-resolver` 放在 `eikonal.document`、`eikonal.api`，还是新建一个
   `eikonal.extension` 中立包？本计划倾向 `eikonal.document`，因为它已经是
   document 对象词汇的公共面。
2. `:pdf-page` 是否算 document 对象？如果只是内部渲染中间态，可以不注册 kind。
3. `platform-render-page` 保留原名还是改成 `platform-render-media`？兼容期可以
   保留原名、内部走 provider。
4. 主题是否需要“插件主题贡献”机制，还是允许主题文件自由写未知 face 名？
   本计划倾向后者 + 插件 `defface` 默认值。
5. 清单 `:provides` 的 `:object-kinds` 等键是否值得做？如果做，需要防清单/代码
   漂移的审计；不做也不影响扩展。
6. `eikonal.document:make-link` 的兼容期：EF1 已删该入口；旧页面没有迁移分支，重建页面时一律写 `(link …)`（HX1 起 eikonal.link 也删）。

## 11. 附录

### A. 新插件检查表

```text
[ ] ASDF 依赖 eikonal.api（document 协议可显式依赖 eikonal.document；+ 必要 CLIM/基础系统）
[ ] 文档对象：定义类、document-object-kind、document-object-plain-text
[ ] 注册 kind：api:register-document-object-kind
[ ] 行内对象：inline-object-p / metrics 或 typeset-box / draw / presentation
[ ] face：api:defface，加载时注册；需要主题值就给默认规格
[ ] Markdown：api:register-inline-resolver（如有行内语法）
[ ] 内省：api:document-object-details（如有额外字段）
[ ] 运行时工具：api:register-platform-provider（如需）
[ ] 生命周期：api:register-package-lifecycle :teardown 撤 kind/resolver/provider
[ ] 清单 :provides 声明 kind/face/resolver/provider（可选）
[ ] 测试：core-only、单独加载、卸载后、加载顺序
[ ] 文档：extending.md / 本文件 / 插件 README
```

### B. 插件激活的最小骨架

```lisp
(defclass my-object () ...)

(defmethod api:document-object-kind ((object my-object))
  :my-object)

(api:register-document-object-kind :my-object "eikonal.my-package")

(defmethod api:inline-object-p ((object my-object)) t)

(defmethod api:inline-object-metrics ((object my-object) stream)
  (values width ascent descent))

(defmethod api:draw-inline-object ((object my-object) stream x y ascent)
  ...)

(api:defface my-object
  '((t (:foreground "#4778ff")))
  "My object.")

(api:register-package-lifecycle "my-package"
  :teardown (lambda (descriptor)
              (declare (ignore descriptor))
              (api:unregister-document-object-kind :my-object)))
```

如果需要 Markdown：

```lisp
(api:register-inline-resolver :my-syntax #'my-markdown-resolver)
```

如果需要运行时工具：

```lisp
(api:register-platform-provider :my-tool
  :run (lambda (arguments) ...))
```

### C. 相关文件

- 现状与模板：[document objects](../code/document/objects.lisp)、
  [hyperlink objects](../code/gui/clim-esa/base/hyperlink-objects.lisp)、
  [eikon embedded document](../code/eikon/node.lisp)、
  [pdf-image](../../eikonal.pdf/pdf-image.lisp)。
- 渲染协议：[inline-object.lisp](../code/gui/clim-esa/base/inline-object.lisp)、
  [typeset-paint.lisp](../code/typesetting/clim/paint.lisp)。
- 内省/运行时：[platform.lisp](../code/gui/clim-esa/platform.lisp)。
- 主题：[faces.lisp](../code/theme/faces.lisp)、[theme.md](theme.md)。
- 解析：[markdown-nodes.lisp](../../eikonal.markdown/markdown-nodes.lisp)、
  [message-node.lisp](../code/chat/message-node.lisp)。
- 文件：[file-io.lisp](../code/file-io/core.lisp)、
  [file-io-page.lisp](../code/page/page-codec.lisp)、
  [page-preamble.lisp](../code/page/page-preamble.lisp)、
  [page-whitelist.lisp](../code/page/page-whitelist.lisp)、
  [placeholder.lisp](../code/page/placeholder.lisp)、
  [file-io-read.lisp](../code/file-io/read.lisp)、
  [file-io-write.lisp](../code/file-io/file-io-write.lisp)。
- 包与生命周期：[registry.lisp](../code/package/registry.lisp)、
  [package-system.md](package-system.md)。
