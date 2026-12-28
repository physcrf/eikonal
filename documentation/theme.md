# 外观主题：face + setting + spec

> 状态：current；最后核对：2026-12-26。实现：`code/theme/`（系统 `eikonal.theme`），内置主题在
> `code/themes/`；界面接线在 `code/gui/clim-esa/theme.lisp` 与 `themes.lisp`。主题
> 行为按本页场景手工验收。

## 0. 一句话

**外观主题由三层组成：face（命名样式）、setting（布局/组件尺寸与字体）、spec
（组件段与图标几何）。** 主题文件可以同时给三层赋值；绘制代码只问
`theme-face-ink` / `theme-face-text-style` / `app-value`，不写死颜色和尺寸；换主题
不重载包，也不改 document。

| 层 | 载体 | 例子 | 读取点 |
| :--- | :--- | :--- | :--- |
| face | `defface` / `custom-theme-set-faces` | `default`、`chat-code`、`formula` | `theme-face-ink` / `theme-face-text-style` |
| setting | `defsetting` / `custom-theme-set-settings` | `:body-font-size`、`:line-leading`、`:bottom-bar-height` | `app-value-resolved`（`code/appearance/`） |
| spec | 组件段列表 / 图标几何设置 | `:info-bar-segments`、`:ai-status-segments`、`:status-bar-icon-size` | 底栏/顶栏绘制、聊天卡片 |

用户目录 `~/.eikonal.d/themes/` 里的主题是真源；`config.lisp` 只放 API key、窗口位置/
大小与聊天列宽这类进程/环境配置。可直接加载的浅色 face + setting 快照见
`examples/eikonal-default-theme.lisp`。

## 1. 目标与边界

- 命名样式（face）覆盖正文、光标、选区、链接、补全浮层、Markdown、公式等；主题
  文件是普通 Lisp，照 Emacs 的 `deftheme` / `custom-theme-set-faces` /
  `custom-theme-set-variables` / `provide-theme` 形状写。
- 多个主题按顺序叠加，停用后回落到下一层或 `defface` 默认值；用户在初始化文件里
  覆盖 face 的优先级高于所有主题；主题可随包分发（加载路径含已安装包目录）。
- 不做 Emacs 完整 `customize` 界面；不做按 frame/display 分别设置的 face（目前一套
  全局 face）；不把主题限制成纯数据；不接管所有硬编码配色（已接线范围见 §4）。

## 2. 与 Emacs 的对应

| Emacs | eikonal | 说明 |
| :--- | :--- | :--- |
| `defface` | `defface` | 规格形状相同，支持 `(条件 . 属性)` |
| face attribute | 同 | `:foreground` / `:background` / `:family` / `:face` / `:size` / `:inherit` |
| `deftheme` | `deftheme` | 主题对象，不立即启用 |
| `custom-theme-set-faces` / `-variables` | 同 | 给主题加 face / 变量设置 |
| `provide-theme` | 同 | 主题文件收尾 |
| `load-theme` / `disable-theme` | 同 | 找文件、`LOAD`、启用（支持 `:noerror`）；摘掉一层并回落 |
| `custom-enabled-themes` | 同（变量与函数） | 后启用的主题优先 |
| `set-face-attribute` / `custom-set-faces` | 同 | 用户覆盖，最后叠加 |
| `custom-theme-directory` | 同 | `~/.eikonal.d/themes/` |
| `custom-theme-load-path` | `theme-load-path` / `*theme-load-path*` | 内置、用户、环境变量、已安装包 |

### 2.1 外观设置（setting）

主题不只给 face，也可以给外观设置：`custom-theme-set-settings` 写出的
`(KEYWORD SPEC)` 经 `*theme-setting-hook*` 合并进 `eikonal.appearance` 的 `:theme`
层。启用/停用主题会跑同一条 `apply-font-state`：装 face → 派生 profile → 重算 text
style → 更新已开窗口 → 画一遍，所以字体/字号对已打开的窗口即时生效。

```lisp
(custom-theme-set-settings
 'my-theme
 '(:body-font-family "JetBrains Mono")
 '(:body-font-size 18)
 '(:ui-font-size 14)
 '(:line-leading 0.32)
 '(:heading-scale 1.1)
 '(:bottom-bar-height 32)
 '(:info-bar-segments (:mode :cursor :minor :path)))
```

已接的设置（默认值见 `code/gui/clim-esa/base/appearance-ui.lisp`、`appearance-fonts.lisp`，
状态栏几何的消费在 `gui.lisp`）：四个字体族 `:body-font-family` / `:chat-font-family` /
`:ui-font-family` / `:prose-font-family`（读取点 `install-*-font` 与
`install-font-profiles`）；`:body-font-metrics`（`:monospace` 0.32 行距 / `:proportional`
0.45 行距 + 阅读版心）与 `:chat-font-metrics`；`:chat-code-font-family`（聊天代码块/
行内代码）；`:body-font-size` / `:ui-font-size`；`:line-leading` /
`:heading-scale`；`:bottom-bar-height` / `:ai-line-height` /
`:panel-separator-width`；`:body-padding`；`:info-bar-segments` / `:ai-status-segments`；
`:prose-line-leading` / `:prose-paragraph-gap` / `:measure-doc-em`。

`:measure-doc-em` 只收连续阅读面（帮助、普通文档）；`.eikon` 页面是页面文档，
按窗格可用宽度排版，不吃这层阅读版心。

### 2.2 字体

主题里的字体项是「一套字体角色」的唯一真源：

```lisp
(custom-theme-set-settings
 'my-theme
 '(:body-font-family "Noto Serif CJK SC")
 '(:body-font-metrics :proportional)    ; 比例族必须给，否则按等宽 0.32 行距排
 '(:chat-font-family "Noto Serif CJK SC")
 '(:chat-font-metrics :proportional)
 '(:chat-code-font-family "JetBrains Mono")  ; 代码 run / 底栏 / 迷你缓冲
 '(:ui-font-family "Sarasa Gothic SC")
 '(:prose-font-family "Noto Serif CJK SC"))
```

- 字体族走 `fc-match`，**带回 `.ttc` 的 index**（Noto CJK 的 SC 是 index 2，按 0 会
  拿到日文字形）。
- `:body-font-metrics` / `:chat-font-metrics` 只决定行距档，不参与 face 解析。
- 聊天转录的代码 run 跟 `:chat-code-font-family`（没设时跟聊天族）；只设代码族也
  生效。
- 字体只写在主题文件；`config.lisp` 再调 `set-*-font-family` 会写 `:user` 层压过
  主题（`user > theme`）。`define-font-profile` 是运行时/插件逃生口：显式定义的
  profile 不会被 `apply-appearance` 或主题启停重置。
- `describe-appearance`（Lisp 函数）打印每个设置的有效值、作用域、类型与来源
  （`:default` / `:user` / `:theme` / `:local`）；`with-appearance` 只做临时覆盖，
  退出后恢复。

## 3. face 规格

```lisp
(defface markdown-heading
  '((t (:family :sans-serif :face :bold :size :large)))
  "Markdown 标题行。")
```

显示条件：`(background light|dark)`（由当前 `default` 背景亮度决定）、
`(min-colors N)`（`*theme-display-colors*`，默认 16777216）、`(class color|mono)`、
`(type graphic|tty)`；未知条件按**不匹配**处理。主题文件通常不写条件，直接覆盖
具体颜色。

属性：`:foreground` / `:background`（`#RGB` / `#RRGGBB` / CLIM color）、
`:family`（`:fix` / `:serif` / `:sans-serif`，其余回落窗格字体）、`:face`
（`:roman` / `:bold` / `:italic` / `:bold-italic`，也接受 `:weight` / `:slant`）、
`:size`（`:normal` / `:small` / `:large` / 数字）、`:text-style`（整份覆盖）、
`:inherit`（face 名或列表）；其它属性原样保存，包可自读（`face-attribute`）。

## 4. 主题文件、叠加与接线

用户主题放 `~/.eikonal.d/themes/<name>-theme.lisp`：

```lisp
(in-package #:eikonal.theme)

(deftheme my-theme "我的配色。" :kind :color)

(custom-theme-set-faces
 'my-theme
 '(default ((t (:foreground "#e6e6e6" :background "#101010"))))
 '(cursor ((t (:foreground "#101010" :background "#ffcc00"))))
 '(link ((t (:foreground "#66ccff" :underline t)))))

(custom-theme-set-variables 'my-theme '(*my-theme-variable* 42))

(provide-theme 'my-theme)
```

加载：`(eikonal.theme:load-theme 'my-theme)` / `(disable-theme 'my-theme)`。主题可给
尚未加载的包调用 `defface` 的 face 设值：`custom-theme-set-faces` 先登记空默认
规格，等包自己 `defface` 时补默认值，主题设置仍优先，所以不依赖加载顺序。
`load-theme` 先在已登记主题里找，再按 `theme-load-path` 找
`<name>-theme.lisp` / `<name>.lisp` 并 `LOAD`。启动环境入口：`EIKONAL_THEME`（在
初始化文件之后读，可盖过配置里的默认主题）、`EIKONAL_THEME_PATH`（冒号分隔的附加
主题目录）。内置主题：`eikonal-light`（白底深字）、`eikonal-dark`（深底浅字）、
`eikonal-contrast`（纯黑底纯白字）。

**优先级**：face 的 `defface` 默认规格 → 已启用主题按启用顺序（后启用优先）→
`set-face-attribute` / `custom-set-faces` 用户覆盖 → `:inherit` 展开（父 face 先
合并，子 face 覆盖）。停用主题只是从 `*custom-enabled-themes*` 摘掉再重算，不留
残值；主题变量第一次改前记原值，全部停用后恢复。

**主题变化**：`note-theme-change` 调 `*theme-change-hook*`；编辑器注册的
`apply-theme-to-frame` 按 `default` 背景亮度重设 `*theme-display-background*`，递归
遍历 frame 所有窗格设 `pane-background` 与 medium 前景/背景，丢掉 document surface
版面缓存，强制重画。

**已接线的 face**（默认值由消费它的包定义：core 保留通用 UI 色，`formula` /
`markdown-*` 由 math / markdown 加载时 `defface`；插件未加载时主题项只是未被查询的
数据）：窗格底色/前景 `default`；选区 `region`；块光标 `cursor`；失焦光标
`cursor-inactive`（实心灰块）；链接 `link`；失焦窗口里的选区/当前项
`selection-inactive`；
弱提示/状态行 `shadow`；Markdown 行级样式 `markdown-*`、行内
`markdown-strong` / `-emphasis` / `-code-inline` / `-link`；公式聚焦底色/结构光标
`formula`；聊天选区 `region`、助手正文 `chat-assistant`、用户气泡 `chat-user`、
代码块 `chat-code`、折叠灰 `shadow`、光标 `cursor`、报错 `error`、打断 `warning`；
M-x 浮层 `completion-overlay-border` / `-selected`；代码卡标题条/边框
`chat-code-header` / `chat-code-border`；表格表头/外框 `chat-table-header` /
`chat-table-border`；输入框边框 `chat-composer-border`；mode line `mode-line`；
增量搜索命中 `isearch`；缺包/未知对象占位 `error`。选择框/清单卡片与表面层级用
`choice-card` / `choice-card-border` / `choice-selected` / `choice-selected-border` /
`choice-badge` / `choice-badge-fg` / `choice-chip` / `choice-chip-fg`、`surface-0/1/2`、
`border-subtle`、`accent`、`overlay-shadow`；dired 与对话清单的行卡/chips 用
`list-chip` / `list-chip-muted`。链接下划线经 `render-text`
（`:LINK` 自动开），其余仍可能有少量绘制点未查 face。

**装饰里的 `:face`**：装饰可写 `:face` 而不是解析好的 `:text-style` / `:ink`：

```lisp
(add-decoration buffer line start line end (list :face :markdown-link))
```

`clim-style-context` 把 `:face` 展开成 `:text-style` / `:ink` / `:background-ink` /
`:underline`（缺省字号/族/面由 base context 补），GUI 与 PNG/SVG 导出同源；显式
写出的属性优先于 face 展开值（只补缺的键）；未知 face 当作没有装饰，回落 base。
文本属性还可用 `:background-radius` / `:background-inset` 给整行或 chip 画圆角/
内缩的内层底色，供清单行卡片与 chip 使用。相邻、底色相同的文字盒在绘制时并成
一段，chip 的四角只画一次。铺满可用宽的整行底色单独用
`:row-background-face`（或解析好的 `:row-background-ink`）配
`:row-background-radius` / `:row-background-inset`；它由版式按行画一次，宽度取
排版的可用宽，不用 Buffer 里那行文字自己的宽度。相邻两行都有整行底色时，行间
留白由上下两行各补一半（奇数像素不留缝），画出来是连续的色带。

**聊天外观主题**：聊天转录的几何/开关由主题变量
`EIKONAL.CHAT:*CHAT-PRESENTATION*` 提供（全部可选，形状见
`code/themes/eikonal-chat-dsh/eikonal-chat-dsh-theme.lisp`），颜色仍走 face，不设时
聊天为纯文本。内置 `eikonal-chat-dsh` 只设这一个变量，叠在任何配色主题上；
`LOAD-CONFIGURED-THEME` 启动时先加载 `EIKONAL_THEME` 配色再叠它；
`EIKONAL_CHAT_PRESENTATION=plain` 保持纯文本。要点：
`:role-header`（`:all` / `:process-only` / NIL）、`:time`（`:inline` / `:right`，
右置时气泡内宽至少容纳 `HH:MM`）、`:user-bubble`（`:enabled` / `:radius` /
`:padding-x` / `:padding-y` / `:padding-bottom` / `:max-width` / `:align` /
`:face`）、`:code-card`、`:table`（`:frame` / `:header` / `:radius` /
`:margin-x` / `:header-face` / `:accent-face` / `:border-face`）、
`:process`（`:icon` / `:row-gap` / `:title-summary` / `:member-indent`）、`:gaps`
（`:message` / `:process`）。用户气泡的 `:padding-bottom` 占版面高度（
`typeset-document` 按 `:after` 加进 Y），右对齐/限宽走 `:paragraph-style`；展开的
过程串总账行为抬头，成员行按 `:process :member-indent` 缩进（投影带
`:GROUP-MEMBER` / `:GROUP-HEADER`）。行内代码 chip 灰底由
`markdown-code-inline` face 给色，高度/圆角在 typeset 按文本盒高算（上下内缩 3px，
圆角 `max(3, 盒高/6)`）。

## 5. API

包通过 `eikonal.api` 拿到：`defface`、`deftheme`、`custom-theme-set-faces`、
`custom-theme-set-variables`、`set-face-attribute`、`custom-set-faces`、
`face-attribute`、`face-foreground`、`face-background`、`face-text-style`、
`face-ink`、`face-background-ink`、`theme-face-text-style`、`theme-face-ink`、
`theme-face-background-ink`、`load-theme`、`enable-theme`、`disable-theme`、
`find-theme`、`theme-enabled-p`、`custom-enabled-themes`；也可直接依赖
`eikonal.theme`。

## 6. 命令与验收

`M-x list-themes`（只读 document 窗口列出主题）、`M-x load-theme`、
`M-x disable-theme`、`M-x describe-theme`（文件、face/变量数量、说明）。内置主题
发现、叠加/停用、继承、变量恢复、用户覆盖、主题文件错误与离屏窗格底色变化按本页
场景手工验收，没有自动计数。
