# 外观主题：face + setting + spec

> 状态：current；最后核对：2026-12-07（V1：装饰里的 `:face` 已由 `clim-style-context` 解析）。
> 实现：`code/theme/`（系统 `eikonal.theme`），内置主题在 `code/themes/`；
> 界面接线在 `code/gui/clim-esa/theme.lisp` 与 `themes.lisp`。旧 `check-theme`
> 已随 2026-11-23 门禁收缩退役；主题行为按本页场景手工验收。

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

仓库参考：`examples/eikonal-default-theme.lisp`（可加载的浅色 face + setting 快照）。
用户目录 `~/.eikonal.d/themes/` 里的那份仍是真源；`config.lisp` 只放 API key、
窗口位置这类进程/环境配置。

## 1. 目标与边界

### 1.1 要做的

- 命名样式（face）覆盖正文、光标、选区、链接、补全浮层、Markdown、公式等；
- 主题文件是普通 Lisp，照 Emacs 的 `deftheme` / `custom-theme-set-faces` /
  `custom-theme-set-variables` / `provide-theme` 形状写；
- 多个主题可按顺序叠加，停用后自动回落到下一层或 `defface` 默认值；
- 用户可以在初始化文件里直接覆盖某个 face，优先级高于所有主题；
- 主题可以随包分发；加载路径包含已安装包目录；
- 提供 headless 审计，窗口底色变化也有一条离屏断言。

### 1.2 明确不做

- 不做 Emacs 的完整 `customize` 界面（`M-x customize-themes` 的树形 UI）；
- 不做按 frame / display 分别设置的 face（目前一套全局 face）；
- 不把主题限制成纯数据：主题是用户权限下的 Lisp，和 `.emacs` 一样；
- 第一阶段不接管所有硬编码配色；已接线的范围见 §5。

## 2. 与 Emacs 的对应

| Emacs | eikonal | 说明 |
| :--- | :--- | :--- |
| `defface` | `defface` | 规格形状相同，支持 `(条件 . 属性)` |
| face attribute | 同 | `:foreground` / `:background` / `:family` / `:face` / `:size` / `:inherit` |
| `deftheme` | `deftheme` | 主题对象，不立即启用 |
| `custom-theme-set-faces` | 同 | 给主题加 face 设置 |
| `custom-theme-set-variables` | 同 | 给主题加变量设置 |
| `provide-theme` | 同 | 主题文件收尾 |
| `load-theme` | `load-theme` | 找文件、`LOAD`、启用；支持 `:noerror` |
| `custom-enabled-themes` | 同（变量与函数） | 后启用的主题优先 |
| `disable-theme` | 同 | 摘掉一层，自动回落 |
| `set-face-attribute` / `custom-set-faces` | 同 | 用户覆盖，最后叠加 |
| `custom-theme-directory` | `custom-theme-directory` | `~/.eikonal.d/themes/` |
| `custom-theme-load-path` | `theme-load-path` / `*theme-load-path*` | 内置、用户、环境变量、已安装包 |


## 2.1 外观主题：face + setting + spec（TM1.2/TM1.3）

主题不只给 face，也可以给**外观设置**：`custom-theme-set-settings` 写出的
`(KEYWORD SPEC)` 会经 `*theme-setting-hook*` 合并进 `eikonal.appearance` 的
`:theme` 层。启用/停用主题会跑同一条 `apply-font-state`：装 face → 派生 profile →
重算 text style → 更新已开窗口 → 画一遍，所以字体/字号对**已打开的窗口**即时生效
（无需重启）。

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

已接的设置（默认值见 `code/gui/clim-esa/base/appearance-ui.lisp`）：

| 设置 | 作用 | 读取点 |
| :--- | :--- | :--- |
| `:body-font-family` / `:chat-font-family` / `:ui-font-family` | 三个字体族 | `install-*-font` |
| `:body-font-metrics` | 正文字族是 `:monospace`（0.32 行距）还是 `:proportional`（0.45 行距 + 阅读版心） | `install-font-profiles` |
| `:chat-code-font-family` | 聊天代码块/行内代码（底栏与迷你缓冲也跟着） | `install-chat-code-font` |
| `:chat-font-metrics` | 聊天族是 `:monospace`（0.32 行距）还是 `:proportional`（0.45） | `document-surface-line-leading` |
| `:body-font-size` / `:ui-font-size` | 两个字号 | `apply-body-font-size` / `set-ui-font-size` |
| `:line-leading` / `:heading-scale` | 行距 / 标题字号倍率 | surface 排版入口 |
| `:bottom-bar-height` / `:ai-line-height` / `:panel-separator-width` | 界面尺寸 | 窗口布局 / 聊天实时窗格 |
| `:body-padding` | 正文左右留白 | document surface |
| `:info-bar-segments` | 底栏显示哪些段 | `draw-editor-status-bar` |

### 字体：族、metrics、代码族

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

- `:body-font-family` / `:chat-font-family` / `:chat-code-font-family` /
  `:ui-font-family` / `:prose-font-family` 走 `fc-match`，**带回 `.ttc` 的
  index**（Noto CJK 的 SC 是 index 2，按 0 会拿到日文字形）。
- `:body-font-metrics` / `:chat-font-metrics` 只决定行距档（`:monospace` = 0.32，
  `:proportional` = 0.45 + 阅读版心），不参与 face 解析。
- 聊天转录的代码 run 跟 `:chat-code-font-family`（没设时跟聊天族）；只设代码族
  也会生效，不再要求先设聊天正文族。
- 字体只写在主题文件；`config.lisp` 再调 `set-*-font-family` 会写 `:user` 层压过
  主题（`user > theme` 不变）。想「主题说了算」就别在 config 里调字体 setter。
- `define-font-profile` 仍是运行时/插件逃生口：显式定义的 profile 不会被
  `apply-appearance` 或主题启停重置（只有显式 setter 会改它）。

`describe-appearance`（`M-x`）打印每个设置的有效值、作用域、类型与来源
（`:default` / `:user` / `:theme` / `:local`），排查「为什么字体是 14」时先看它。
`with-appearance` 只做临时覆盖，退出后连字号/字体都恢复。

**spec** 仍是组件数据（AI 状态栏段、图标几何），TM1.4 的段列表/图标几何还在地基上，
见 [TM1](archive/2026-12-archive-batch4.tar.gz)。

**config.lisp 的边界**：`~/.eikonal.d/config.lisp` 只放 API key、窗口位置这类
**进程/环境**配置；外观（face / setting / spec）写主题文件，这样换主题、停用主题
都能完整回落。

## 3. face 规格

```lisp
(defface markdown-heading
  '((t (:family :sans-serif :face :bold :size :large)))
  "Markdown 标题行。")
```

带显示条件的默认值：

```lisp
(defface default
  '((((background light)) (:foreground "#1f2328" :background "#ffffff"))
    (((background dark))  (:foreground "#d4d4d4" :background "#1e1e1e"))
    (t (:foreground "#1f2328" :background "#ffffff")))
  "基本文字。")
```

目前认识的显示条件：

| 条件 | 值 | 说明 |
| :--- | :--- | :--- |
| `(background ...)` | `light` / `dark` | 由当前主题的 `default` 背景亮度决定 |
| `(min-colors ...)` | 整数 | `*theme-display-colors*`，默认 16777216 |
| `(class ...)` | `color` / `mono` | 图形界面为 `color` |
| `(type ...)` | `graphic` / `tty` | 默认 `graphic` |

未知条件按**不匹配**处理。主题文件通常不写条件，直接覆盖具体颜色。

属性：

| 属性 | 值 | 备注 |
| :--- | :--- | :--- |
| `:foreground` / `:background` | `#RGB` / `#RRGGBB` / CLIM color | 字符串在绘制时转成 CLIM color |
| `:family` | `:fix` / `:serif` / `:sans-serif` | 其余部分回落到窗格字体 |
| `:face` | `:roman` / `:bold` / `:italic` / `:bold-italic` | 也接受 `:weight` / `:slant` 的组合 |
| `:size` | `:normal` / `:small` / `:large` / 数字 |  |
| `:text-style` | CLIM text style 对象 | 整份覆盖，不再拼装 |
| `:inherit` | face 名或列表 | 先合并父 face，再叠自己的属性 |
| 其它 | 任意 | 原样保存，包可自读（`face-attribute`） |

## 4. 主题文件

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

加载：

```lisp
(eikonal.theme:load-theme 'my-theme)
(eikonal.theme:disable-theme 'my-theme)
```

主题可以给尚未加载的包的 face 设值：`custom-theme-set-faces` 会先登记一个空默认规格，
等包自己 `defface` 时再补默认值，主题设置仍然优先。这样主题包不依赖包加载顺序。

`load-theme` 先在已登记主题里找，找不到再按 `theme-load-path` 找
`<name>-theme.lisp` / `<name>.lisp` 并 `LOAD`。`~/.eikonal.d/config.lisp` 里可以直接写：

```lisp
(eikonal.theme:load-theme 'eikonal-dark)
```

启动时的环境入口是 `EIKONAL_THEME=eikonal-dark`；它在初始化文件之后读，所以环境变量
可以盖过配置里的默认主题。`EIKONAL_THEME_PATH` 是冒号分隔的附加主题目录。

内置主题：

| 主题 | 说明 |
| :--- | :--- |
| `eikonal-light` | 白底深字，默认外观的显式快照 |
| `eikonal-dark` | 深底浅字，正文/光标/链接/Markdown/补全一起换色 |
| `eikonal-contrast` | 纯黑底纯白字，强调色高饱和 |

## 5. 叠加与接线

### 5.1 优先级

```
face 的 defface 默认规格
  → 已启用主题按启用顺序（后启用优先）
  → set-face-attribute / custom-set-faces 的用户覆盖
  → :inherit 展开（父 face 先合并，子 face 覆盖）
```

停用一个主题只是把它从 `*custom-enabled-themes*` 里摘掉，然后重算，所以不会留下
上一层的残值。主题变量也一样：第一次改某个变量前记下原值，全部主题停用后恢复。

### 5.2 主题变化

`note-theme-change` 调用 `*theme-change-hook*`。编辑器注册的钩子
`apply-theme-to-frame` 会：

1. 按 `default` face 的背景亮度重设 `*theme-display-background*`；
2. 递归遍历 frame 的所有窗格（包括 rack 里的叶子窗格），设 `pane-background` 与
   medium 的前景/背景；
3. 丢掉 document surface 的版面缓存（字体/行高可能变了）；
4. 强制重画所有窗格。

### 5.3 已经接线的 face

> face 的默认值由**消费它的包**定义：core 只留通用 UI 色（`default` / `cursor` /
> `region` / `link` / `heading` / `strong` / `shadow` / `warning` / `error` 等）；
> `formula` / `markdown-*` 由 math / markdown 加载时 `defface`。主题文件仍可覆盖这些
> 名字，插件未加载时主题项只是未被查询的数据。

| 区域 | face | 接线位置 |
| :--- | :--- | :--- |
| 窗格底色/前景 | `default` | `apply-theme-to-frame`（`theme-set-pane-colors`）；正文的文字样式由 typeset metrics/style-context 决定，不是这个 face |
| 选区 | `region` | `document-surface-selection-ink` |
| 块光标 | `cursor` | `document-surface-caret-ink` / `document-surface-caret-text-ink` |
| 链接 | `link` | 颜色 + 下划线：`text-attributes-underline-p`（`:LINK` 自动开）/ `render-text :underline` |
| 弱提示/状态行 | `shadow` | `ai-status-bar` 与聊天状态行 |
| Markdown 行级样式 | `markdown-*` | `document-surface-layout`（`:markdown-code-inline` 等）；markdown 包按属性取脸名 |
| Markdown 行内标记 | `markdown-strong` / `-emphasis` / `-code-inline` / `-link` | `eikonal.markdown` 定义；decoration 的 `:face` |
| 公式聚焦底色/结构光标 | `formula` | `eikonal.math` 定义，`formula-focus-background-ink` / `formula-editor-ink` 消费 |
| 窗格底色/默认前景 | `default` | `apply-theme-to-frame` |
| 聊天选区 | `region` | `chat-transcript-selection-ink` |
| 聊天助手正文 | `chat-assistant` | `chat-assistant-ink`（仅 assistant/text；用户消息仍正文黑） |
| 聊天用户气泡 | `chat-user` | `chat-user-message-fill-ink` |
| 聊天代码块 | `chat-code` | `chat-code-block-ink` |
| 聊天折叠灰/折叠摘要 | `shadow` | `chat-fold-ink` |
| 聊天光标 | `cursor` | `chat-transcript-cursor-ink` |
| M-x 浮层边框/选中/按键灰 | `completion-overlay-border` / `-selected` / `shadow` | `smex-overlay-*-ink` |
| 顶栏次要文字/分隔线 | `shadow` | `ai-status-muted-ink` |
| 代码卡标题条/边框 | `chat-code-header` / `chat-code-border` | `chat-code-block-*-ink` |
| 表格表头/外框 | `chat-table-header` / `chat-table-border` | `chat-table-*-ink` |
| 输入框边框 | `chat-composer-border` | `chat-composer-border-ink` |
| 底部/顶部 mode line | `mode-line` | `theme-pane-mode-line-p` / `theme-set-pane-colors` |
| 增量搜索命中 | `isearch` | `isearch-highlight-match` 的装饰 `:face` |
| 聊天报错 | `error` | `chat-error-ink` |
| 聊天打断 | `warning` | `chat-warning-ink` |
| 缺包/未知对象占位 | `error` | `foreign-object-ink`（2026-10-30 接上；此前写死红色） |

`warning` 已接到聊天打断（`chat-warning-ink`，2026-11-26）；其余仍可能有少量
绘制点未改成查 face，这是 Phase 2 的剩余收口工作。

`:underline` / 链接文字的下划线已接到 `render-text`（2026-11-26）；链接同时有颜色和下划线。

### 5.4 装饰里的 `:face`（V1 已解析）

装饰可以写 `:face` 而不是解析好的 `:text-style` / `:ink`：

```lisp
(add-decoration buffer line start line end (list :face :markdown-link))
```

document surface 与导出层共用的样式入口 `clim-style-context` 现在把 `:face`
展开成 `:text-style` / `:ink` / `:background-ink` / `:underline`（主题缺省字号、
族、面由 base context 补），因此 isearch 命中、`lisp-mode` font-lock、eval 表单/
错误高亮的 `:face` 装饰会真正显示。

规则：

- 显式写出的 `:text-style` / `:ink` / `:background-ink` / `:underline` 优先于
  face 的展开值（只补缺的键）；
- 未知 face 当作没有装饰，回落到 base，不报错；
- 解析只在 `clim-style-context` 一处，GUI 与 PNG/SVG 导出同源。

新代码可以继续写 `:face`（面向主题）或写解析好的属性（面向固定样式），两者都行。

### 5.5 聊天外观主题

聊天转录的外观（用户气泡/代码卡/表格框/过程行图标/时间/间距）**不在 core 里硬编码**，
而是由主题变量 `EIKONAL.CHAT:*CHAT-PRESENTATION*` 提供数据，GUI 的绘制层按数据画。
不设这个变量时聊天是纯文本（角色行 + 正文），和 T8c-3③ 之后的行为一致。

内置的 `eikonal-chat-dsh` 只设这一个变量，不碰配色，所以叠在任何配色主题上：

```lisp
(eikonal.theme:load-theme 'eikonal-light)
(eikonal.theme:load-theme 'eikonal-chat-dsh)
```

启动时 `LOAD-CONFIGURED-THEME` 会自动加载它（先加载 `EIKONAL_THEME` 指定的配色，
再叠 `eikonal-chat-dsh`）；设 `EIKONAL_CHAT_PRESENTATION=plain` 可保持纯文本。

值的形状（全部可选）：

```lisp
'(:role-header :process-only          ; :all / :process-only / nil
  :time (:position :right)            ; :inline / :right
  :user-bubble (:enabled t :radius 20 :padding-x 14 :padding-y 5
                :padding-bottom 18 :max-width 0.82 :align :right
                :face chat-user)
  :code-card (:enabled t :radius 8 :padding 8 :margin-x 8 :header t
              :face chat-code :header-face chat-code-header
              :border-face chat-code-border)
  :table (:frame t :header t :padding 6 :margin-x 8 :radius 6 :after 12
          :header-face chat-table-header :accent-face chat-table-accent
          :border-face chat-table-border)
  :process (:icon t :row-gap 4 :title-summary t :member-indent 16)
  :gaps (:message 24 :process 4))
```

颜色仍走 face（`chat-user` / `chat-code` / `chat-table-*` 等），主题只给几何与开关。
表格的 `:radius` / `:margin-x` 控制外框圆角与左右留白，左侧强调条走 `chat-table-accent`；
代码卡的 `:margin-x` 同理。行内代码 chip 的灰底由 `markdown-code-inline` face 给色，
高度/圆角在 typeset 里按文本盒高算（上下内缩 3px，圆角 `max(3, 盒高/6)`），不另开主题键。
用户消息的右对齐/限宽由 `typeset-document` 的 `:paragraph-style` 完成，光标/命中
跟着排版走；不是画一层假背景。

气泡的 `:padding-bottom` **占版面高度**：用户消息那一组落下去时，`typeset-document`
按 `:after` 把这段留白加进 Y —— 下一行从气泡外沿起排，不会压进气泡下沿（右下角的
时间画在那里）。不这么做的话，`gaps` 只按文字下沿算，过程串总账那行就会和蓝框重合
（用户 2026-11-04 报）。上沿的 `:padding-y` 由消息间距（`:gaps :message`）让开。

`:time (:position :right)` 的时间按小号字画在气泡右下角；量「放不放得下」也用同一套
小号字，并且**气泡内宽至少是 `HH:MM` 的宽度**（不够就向左长，右沿不动）。只按文字
宽度量的话，两三个字的消息里时间永远「放不下」，绘制层以前直接跳过 —— 看着像没有
时间（用户 2026-11-15 报「测试」下面没有时间戳）。

总账行（收起来的过程串）**下面**那条正文只留 `:gaps :process`，不留整个 \`:gaps
:message\`：总账行本身就是一整行字，再让开 24px 看上去就是中间夹了一行空白（用户
2026-11-04 报「已完成那一行和下面内容之间的空行去掉」）。投影在紧跟总账的那条消息的
第一行打 `:AFTER-SUMMARY`，`chat-paragraph-style` 据此取过程间距；用户消息不吃这条
（气泡前面仍让开一档）。

过程串**展开**之后总账行留着当抬头（也是折叠回去的把手），成员行接在它下面、按
`:process :member-indent` 缩进（默认 16px）—— 整串仍是一个框包着那些折叠行。缩进走
`typeset-document` 段落样式的 `:indent`：可排宽度让出这一档、行整体右移，光标/命中
跟着走；成员行在投影里带 `:GROUP-MEMBER`，抬头带 `:GROUP-HEADER`。

文件在 `code/themes/eikonal-chat-dsh/eikonal-chat-dsh-theme.lisp`，也能放到
`~/.eikonal.d/themes/`。旧 `check-chat-presentation` / `check-chat-surface` 已退役；
当前没有独立的主题/聊天 surface 审计，按手工验收。

## 6. API

包通过 `eikonal.api`（v3 起）拿到：

```lisp
(defface ...)
(deftheme ...)
(custom-theme-set-faces ...)
(custom-theme-set-variables ...)
(set-face-attribute ...)
(custom-set-faces ...)
(face-attribute ...) (face-foreground ...) (face-background ...)
(face-text-style ...) (face-ink ...) (face-background-ink ...)
(theme-face-text-style ...) (theme-face-ink ...) (theme-face-background-ink ...)
(load-theme ...) (enable-theme ...) (disable-theme ...)
(find-theme ...) (theme-enabled-p ...) (custom-enabled-themes)
```

也可以直接依赖 `eikonal.theme`。

## 7. 命令与审计

| 命令 | 作用 |
| :--- | :--- |
| `M-x list-themes` | 只读 document 窗口列出主题、版本、状态、说明 |
| `M-x load-theme` | 按名字加载并启用 |
| `M-x disable-theme` | 停用已启用主题 |
| `M-x describe-theme` | 文件、face/变量数量、说明 |

旧 `check-theme` 覆盖的内置主题发现、叠加/停用、继承、变量恢复、用户覆盖、主题
文件错误与离屏窗格底色变化，现在按本页场景手工验收；没有自动计数。
