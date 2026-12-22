# 插件扩展协议：core 不认插件

> 状态：current（API 15）；最后核对：2026-12-21。术语：代码里的「运行时工具 / provider」
> 仍叫 `platform-*`（如 `register-platform-provider`），是历史命名，不是项目定位里的
> 「平台」；项目定位是个人工作室（[architecture.md](architecture.md)）。相关：
> [extending.md](extending.md)、[document-model.md](document-model.md)、
> [package-system.md](package-system.md)、[theme.md](theme.md)、[rich-text.md](rich-text.md)。

## 0. 一句话

**core 只定义协议和注册表；插件加载时自注册；应用层决定默认加载哪些插件。** 渲染靠
CLOS 分派，分类靠 kind 注册，颜色靠插件 `defface`，解析靠 resolver 注册，运行时工具靠
provider 注册，文件缺包靠通用占位。core 不需要知道"math 这个包"。

`eikonal.rich-text`、`eikonal.theme`、`eikonal.fold` 是 **core ASDF 系统**（没有
`eikonal-package.sexp`，不是可安装包）；随树发布的**内置包**只有 `code/themes/` 下的主题
包（light/dark/contrast）。主题包走包协议，不走对象扩展协议。

## 1. 设计原则与非目标

1. **core 只知道协议，不知道包名**：代码里不出现 `eikonal.math` / `eikonal.image` /
   `PDF` 等可选包符号，也不 `find-package` 它们。
2. **行为走 CLOS，数据走注册表**：度量/绘制/点击走泛型；kind、face、resolver、provider
   用显式注册表，插件加载时登记。
3. **插件拥有自己的词汇**：类、kind、face、resolver key、provider 都由插件定义；加载时
   自注册，`register-package-lifecycle` 的 `:teardown` 撤登记（face 与 CLOS 方法保留）。
4. **core 默认关闭，应用默认开启**：core 不预加载可选包；`eikonal.eikon` 的 `:requires` 与
   `run.sh` 的 `EIKONAL_PACKAGE_AUTO_LOAD`（缺省 `:selected`）决定默认体验。
5. **优先使用已有模式**：core 的 `eikonal.hyperlink` 与 `eikonal.eikon` 的
   `:embedded-document` 已是模板。

非目标：不做真正热卸载（ASDF 无 unload，CLOS 方法会留下）；不改 `.eikon` 为 Lisp 外数据
格式（`make-load-form` 仍是序列化边界）；不引入沙箱/权限模型；不要求主题文件不出现插件
face 名；不删除 `:plain-text` / `:rich-text` / `:foreign` 三个 core 词汇。

## 2. 扩展点

| 扩展点 | core 提供 | 插件提供 | 注册/分派 |
| :--- | :--- | :--- | :--- |
| 文档对象 kind | `document-object-kind` 泛型、注册表 | 类、kind 方法、纯文本投影 | `register-document-object-kind` |
| 行内对象渲染 | `inline-object-*` 泛型 | 度量、盒、绘制、presentation、点击 | CLOS 方法 |
| Markdown 行内解析 | resolver 注册表 + 调用点 | resolver 函数 | `register-inline-resolver` |
| face | `defface` / `theme-face-*` | 自己的默认 face | `defface` |
| 内省 | `document-object-details` 泛型 | 自己的摘要字段 | CLOS 方法 |
| 运行时工具 | provider 注册表 | 工具函数 | `register-platform-provider` |
| 模式/文件类型/命令 | 已有 `define-*` 注册表 | 自己的声明 | 已有 API |

### 2.1 文档对象 kind

core 只保留四个内置 kind：

```lisp
;; eikonal.document
(defparameter *builtin-document-object-kinds*
  '(:plain-text :rich-text :foreign :placeholder))
```

`:plain-text` / `:rich-text` 属于 core 文本模型；`:placeholder` 是缺包占位；`:foreign` 是
退役兼容 kind（`foreign-object` 仍是 `placeholder-object` 子类）。
`:math-formula` / `:image` / `:pdf-image` / `:embedded-document` 由对应插件/子系统注册；
`:link` 由 core 的 `eikonal.hyperlink` 注册。插件模式：

```lisp
(defclass formula () ...)
(defmethod api:document-object-kind ((object formula)) :math-formula)
(defmethod api:document-object-plain-text ((object formula))
  (format nil "~s" (formula-expression object)))
(api:register-document-object-kind :math-formula "eikonal.math")
```

约定：一个插件可注册多个 kind；`document-object-kind` 返回 NIL 仍可显示；kind 只用于分类/
能力/内省，绘制永远走 CLOS；`document-node-capability` 对未知 kind 落到 `:inline.object`
（[mode-document.lisp](../code/mode/mode-document.lisp#L71-L93)），需要专门能力时给注册表
加可选 `:capability`。

块是 document 的开放词汇，但共同 kind 由 core 侧共享系统定义：`:heading` / `:list` /
`:list-item` / `:quote` / `:code` / `:table` / `:table-row` / `:table-cell` / `:rule` /
`:raw`；语言包把语法映射到这些 kind 并实现自己的 codec 方法，不另起节点类族。

### 2.2 行内对象渲染

不需要新协议，泛型已足够：`inline-object-p`、`inline-object-metrics`、
`inline-object-typeset-box`、`draw-inline-object`、`inline-object-presentation-type`、
`inline-object-click`、`inline-object-insert-character`、`inline-object-delete`、
`inline-object-newline`、`inline-object-kill`、`inline-object-paragraph`、
`inline-object-move`、`inline-object-enter`、`inline-object-text-like-p`、
`inline-object-caret-p`、`inline-object-undo`、`inline-object-redo`。

**规则只有一条**：任何会改「光标处」内容的动作（插入字符、退格/删除、Enter）都先问对象
——对象吃掉就按它的来，没吃才执行文本编辑。C-k 与段落移动同理：`inline-object-kill` 让
对象吃掉 C-k，`inline-object-paragraph` 让对象先处理 C-↑/C-↓。Backspace 在公式右侧用
`:backward-enter` 问对象，`C-Backspace` 仍整块删。解析对象是
`INLINE-OBJECT-AT-POSITION`（document + position，与后端无关），调用点是文档面的
`DOCUMENT-SURFACE-TRY-INLINE-OBJECT-*` 与缓冲区的 `COM-INSERT-ITEM`。

`inline-object-text-like-p` 供「显示文字本身就是正文」的对象：返回真时左右键落到对象上
直接进入显示文字的字符位置，离开到边接着走相邻文本；默认 NIL，公式/图片保留边界停靠位。
引用（`citation-object`）用它把 `[15, 16, 17]` 当可逐字走动的字符串，并把字符到 key 的
映射报给 minibuffer。

core 的 `:inline-object` 节点只做转发。插件负责：有自排版盒的对象实现
`inline-object-typeset-box`；其他实现 `inline-object-metrics`；需要子盒命中用盒的
`box-source` 给路径；需要就地编辑实现 click/insert/delete/undo/redo。

### 2.3 Markdown / 聊天 resolver

统一注册表在 `eikonal.document`（由 `eikonal.api` 再导出）；chat / Markdown 子系统不持有插件专用
resolver 变量：

```lisp
(api:register-inline-resolver :math #'math-markdown-resolver)
(api:inline-resolver :math)  ; => 函数或 NIL
```

resolver 统一接收 `(payload context)`，context 是
`eikonal.document:inline-resolver-context`（`base-directory` / `source` / `mode`）；payload
形状由 key 决定：`:math` 字符串、`:image` `(:url ... :alt ...)`、`:link`
`(:label ... :url ...)`。Markdown 用动态变量 `*inline-resolver-context*` 传 context，chat
投影消息时绑定会话目录。resolver 只返回对象，由 Markdown 子系统包成 `inline-object`。
`eikonal.markdown` 只识别语法，不知道 math/image/link 包；resolver 未注册时退回纯文本/
alt/label。chat 不持有 math/image/link 专用变量，不按包名找包；`base-directory` 由 chat 的
context 提供（[message-node-session.lisp](../code/chat/message-node-session.lisp#L92-L103)）。

### 2.4 face

- `eikonal.theme` 是 core ASDF 系统，随编辑器加载，不是可安装包；light/dark/contrast 是
  `:kind :theme` 的**内置主题包**，随树放在 `code/themes/`；`eikonal-chat-dsh` 是普通主题
  文件。主题包只覆盖 face / theme variable，不注册 document kind / resolver / provider。
- 原则：**face 默认规格由消费它的插件定义；core 只定义 core 自己的 UI face。**
- `link` 是例外：help / chat / 包列表也用这个颜色，是 **core 通用 UI 语义色**，link 对象与
  markdown-link 都继承它；`formula` / `markdown-*` 由各自插件加载时 `defface`。
- `help-title` 不再继承 `markdown-heading`（跨插件 face 继承是脆弱依赖）。core 消费可选
  face 的地方用 `content-face-ink` / `content-face-text-style`（已 `ignore-errors`，见
  [rich-text.lisp](../code/rich-text/rich-text.lisp#L328-L349)），不直接 `theme-face-*`。
- 插件里需要主题 face 时自己 `defface`，或 `ignore-errors` + fallback。主题文件的插件
  face 项是数据，插件 `defface` 后查询才生效。

### 2.5 内省与运行时工具

**内省**：`(document-object-details object &key offset)` 泛型，默认返回 NIL；core 把
`(:index :offset :kind :object-kind :type :text ...)` 与插件返回字段合并。math 实现
`:formula-path`；`platform-formula-path` 与按包名探测已删除。

**运行时工具**：core 保留 provider 注册表，例如 PDF 自注册
`(api:register-platform-provider :pdf-page :render ... :page-count ...)`。core 的
`platform-render-page` 只查 `:pdf-page` provider，找不到就报"没有 PDF 渲染 provider"；是
通用 provider 分派的兼容入口，不再 `(find-package "PDF")`。

### 2.6 布局宽度（图片，待统一）

`inline-object-typeset-box` 已带 `:width`，但 `inline-object-metrics` 与
`draw-inline-object` 没有；图片现靠 core 绑定 `EIKONAL.IMAGE:*AUTO-FIT-WIDTH*`
（[typeset-paint.lisp](../code/typesetting/clim/paint.lisp#L53-L61)）。目标：对象用传入的
`:width` 算显示盒；core 提供通用宽度（绑定 `*inline-object-layout-width*` 或经
`inline-object-draw-context` 传盒宽），图片不再依赖 core 的 image 专用动态变量。需要单独
设计评审。

### 2.7 生命周期

```lisp
(api:register-package-lifecycle "math"
  :initialize (lambda (descriptor) ...)
  :teardown (lambda (descriptor)
              (api:unregister-document-object-kind :math-formula)
              (api:unregister-inline-resolver :math)
              (api:unregister-platform-provider :math-formula-details)))
```

`:teardown` 必须撤 kind / resolver / provider；face 与 CLOS 方法无法真正卸载。测试提供
`reset-extension-registries` 或插件自己的 teardown，防止全局表串味。

## 3. 现状与已知缺口

各扩展/内容子系统均已走注册协议：Markdown（core 内容子系统，无文档对象）、math
（`formula`/`:math-formula`）、image
（`image-object`/`:image`）、hyperlink（`hyperlink-object`/`:link`，core 组件）、pdf
（`:pdf-image`/`:pdf-page` provider）、eikon（`:embedded-document`）、latex / ebib（只走
模式/命令/文件类型）。仍存在的耦合：**P1 `call-with-image-auto-fit`**（需 §2.6 宽度协议，
core 仍按包名探 `EIKONAL.IMAGE:*AUTO-FIT-WIDTH*`）；**P2 chat 的 Markdown resolver
上下文**用 `find-symbol` + `progv` 绑 `*INLINE-RESOLVER-CONTEXT*`，未做成注册式协议
（[message-node-session.lisp](../code/chat/message-node-session.lisp#L92-L103)）；P3 的
`platform-render-page` 错误文案与 xref 同级仓库列表仍点名 `eikonal.pdf`（另有注释/测试示例）。

当前注册/查询 API：`document-object-details`、`register-inline-resolver`、
`unregister-inline-resolver`、`inline-resolver`、`inline-resolver-context`、
`register-platform-provider`、`unregister-platform-provider`、`find-platform-provider`。

删除导出符号是 breaking change：按仓库规则升 API 版本并在 git 提交历史与
[extending.md](extending.md) 写迁移说明。旧 `math-formula-object` / `image-object` marker
类、chat 专用 resolver 变量与 `eikonal.link` 系列已删除；页面
写 `(link …)`。可选清单 `:provides` 扩展（未做）：`:object-kinds` / `:faces` /
`:resolvers` / `:platform-tools` 只用于发现/审计。

## 4. 验证与约束

`make test`、`make smoke`；各同级包 `make test` 与 core 的 eikon/math/image 子系统测试；
跨仓 `make packages`；`.eikon` 往返、主题切换与未知 face 手工验收。原扩展协议审计已删除，
判据保留作手工验收：只加载 core（`EIKONAL_PACKAGES=0`）时没有可选包且 help/chat/包列表
能渲染；逐个加载插件后声明的 kind/face/resolver/provider 已注册、卸载后注册表已撤（CLOS/
face 除外）、重复加载不重复；math/markdown/image/link 加载顺序组合下一致；所有插件对象的
`document-object-kind` 与注册表一致。

约束：注册表是全局状态，测试需 `reset-extension-registries` 与 teardown；加载顺序要求先
注册后使用；主题可先于插件加载，插件未加载时 face 查询不能报错；从页面包名自动加载涉及
可预测性与安全，默认不做。

## 5. 相关文件

模板与实现：`code/document/objects.lisp`、`code/gui/clim-esa/base/{inline-object,hyperlink-objects}.lisp`、
`code/typesetting/clim/paint.lisp`、`code/gui/clim-esa/platform.lisp`、
`code/chat/message-node.lisp`、`code/file-io/`、`code/page/`、`code/package/registry.lisp`；
主题见 [theme.md](theme.md)，包与生命周期见 [package-system.md](package-system.md)。
