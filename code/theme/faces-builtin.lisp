;;; 内置 face 的 defface 数据。
;;; DEFFACE 与查询见 FACES-RESOLVE.LISP。
(cl:in-package #:eikonal.theme)

;;; ---------------------------------------------------------------------------
;;; 内置 face
;;; ---------------------------------------------------------------------------

(defface default
  '((((background light)) (:foreground "#1f2328" :background "#ffffff"))
    (((background dark))  (:foreground "#d4d4d4" :background "#0f1115"))
    (t (:foreground "#1f2328" :background "#ffffff")))
  "基本文字：正文前景与窗口底色。")

(defface cursor
  '((t (:foreground "#ffffff" :background "#4778ff")))
  "块光标：背景是光标块，前景是光标下反白文字。")

(defface region
  '((t (:foreground nil :background "#cfe2ff")))
  "选区底色。")

(defface selection-inactive
  '((((background light)) (:foreground "#c4c9d0" :background "#e6e8eb"))
    (((background dark))  (:foreground "#4c525a" :background "#2d3137")))
  "失焦窗口里的选区 / 当前项底色与描边。")

(defface cursor-inactive
  '((((background light)) (:foreground "#8a94a6" :background "#c8d0dd"))
    (((background dark))  (:foreground "#8a94a6" :background "#5a6270"))
    (t (:foreground "#8a94a6" :background "#c8d0dd")))
  "失焦/非活动光标：实心灰块，背景是块、前景是块内文字，与活动 `cursor' 块区分。")

(defface shadow
  '((((background light)) (:foreground "#8a8a8a"))
    (((background dark))  (:foreground "#8a8a8a"))
    (t (:foreground "#8a8a8a")))
  "次要文字：空缓冲区提示、折叠预览。")

(defface heading
  '((t (:family :sans-serif :face :bold :size :large)))
  "标题／表头等强调文字的通用样式。")

(defface strong
  '((t (:face :bold)))
  "粗体强调的通用样式。")

(defface help-title
  '((t (:inherit heading)))
  "帮助页标题：core 自己的 heading 样式，不依赖可选包。")

(defface link
  '((((background light)) (:foreground "#0550ae" :underline t))
    (((background dark))  (:foreground "#4fc1ff" :underline t))
    (t (:foreground "#0550ae" :underline t)))
  "可点链接。")

(defface highlight
  '((((background light)) (:background "#fff3b0"))
    (((background dark))  (:background "#4a3f00"))
    (t (:background "#fff3b0")))
  "高亮行 / 当前匹配。")

(defface isearch
  '((t (:inherit highlight)))
  "增量搜索的当前匹配。")

(defface isearch-fail
  '((((background light)) (:background "#ffd7d5"))
    (((background dark))  (:background "#5a1d1d"))
    (t (:background "#ffd7d5")))
  "增量搜索失败时的高亮。")

(defface minibuffer-prompt
  '((t (:foreground "#0550ae" :face :bold)))
  "迷你缓冲的提示文字。")

(defface mode-line
  '((((background light)) (:foreground "#333333" :background "#f6f7f9"))
    (((background dark))  (:foreground "#d4d4d4" :background "#16191d"))
    (t (:foreground "#333333" :background "#f6f7f9")))
  "模式行。")

(defface mode-line-inactive
  '((((background light)) (:foreground "#777777" :background "#fafbfc"))
    (((background dark))  (:foreground "#8a8a8a" :background "#12151a"))
    (t (:foreground "#777777" :background "#fafbfc")))
  "非当前窗口的模式行。")

(defface warning
  '((t (:foreground "#9a6700" :face :bold)))
  "警告。")

(defface error
  '((t (:foreground "#cf222e" :face :bold)))
  "错误。")

(defface success
  '((t (:foreground "#1a7f37" :face :bold)))
  "成功提示。")

(defface completion-overlay
  '((((background light)) (:foreground "#1f2328" :background "#ffffff"))
    (((background dark))  (:foreground "#d4d4d4" :background "#1d2127"))
    (t (:foreground "#1f2328" :background "#ffffff")))
  "补全浮层底色与文字。")

(defface completion-overlay-selected
  '((t (:foreground "#1f2328" :background "#dbe9ff")))
  "补全浮层的当前候选。")

(defface completion-overlay-border
  '((((background light)) (:foreground "#e1e4e8"))
    (((background dark))  (:foreground "#2b313a"))
    (t (:foreground "#e1e4e8")))
  "补全浮层边框。")

(defface chat-user
  '((t (:foreground "#1f2328" :background "#edf4ff")))
  "聊天里的用户消息。")

(defface chat-assistant
  '((t (:foreground "#1f2328")))
  "聊天里的助手消息。")

(defface chat-code
  '((((background light)) (:foreground "#1f2328" :background "#f6f7f9"))
    (((background dark))  (:foreground "#d4d4d4" :background "#16191d"))
    (t (:foreground "#1f2328" :background "#f6f7f9")))
  "聊天里的代码块。")

(defface chat-code-header
  '((((background light)) (:background "#ebebeb"))
    (((background dark))  (:background "#333333"))
    (t (:background "#ebebeb")))
  "聊天代码块的标题条。")

(defface chat-code-border
  '((((background light)) (:foreground "#e0e0e0"))
    (((background dark))  (:foreground "#3a3a3a"))
    (t (:foreground "#e0e0e0")))
  "聊天代码块的边框。")

(defface chat-table-accent
  '((((background light)) (:foreground "#b9c8e8"))
    (((background dark))  (:foreground "#42557a"))
    (t (:foreground "#b9c8e8")))
  "聊天 Markdown 表格左侧的强调条。")

(defface chat-table-header
  '((((background light)) (:background "#f2f2f2"))
    (((background dark))  (:background "#2d2d2d"))
    (t (:background "#f2f2f2")))
  "聊天 Markdown 表格的表头。")

(defface chat-table-border
  '((((background light)) (:foreground "#c7c7c7"))
    (((background dark))  (:foreground "#555555"))
    (t (:foreground "#c7c7c7")))
  "聊天 Markdown 表格的外框。")

(defface formula-grid
  '((((background light)) (:foreground "#bfbfbf"))
    (((background dark))  (:foreground "#4a4a4a"))
    (t (:foreground "#bfbfbf")))
  "公式里 array/表格每一格的格框：结构光标不在公式里时（编辑辅助线，不参与导出）。

   用户 2026-12-05：青色太吵，格线用淡灰。#bfbfbf 和 EIKONAL.MATH 里 headless 那条
   兜底 +FORMULA-ARRAY-GRID-FALLBACK-INK+ 是同一个颜色，两边不再分家。")

(defface formula-grid-focus
  '((((background light)) (:foreground "#8c8c8c"))
    (((background dark))  (:foreground "#8c8c8c"))
    (t (:foreground "#8c8c8c")))
  "公式里 array/表格每一格的格框：结构光标在公式里时。

   比平时那档深一档，仍能指出结构光标在哪一层阵列里；同样对齐 headless 的
   +FORMULA-ARRAY-GRID-FOCUS-FALLBACK-INK+。")

(defface chat-composer-border
  '((((background light)) (:foreground "#c2c2c2"))
    (((background dark))  (:foreground "#3a3a3a"))
    (t (:foreground "#c2c2c2")))
  "聊天输入框的边框。")

;;; ---------------------------------------------------------------------------
;;; 选择框（聊天里的一问一答，GM1.2）
;;; ---------------------------------------------------------------------------

(defface choice-card
  '((((background light)) (:background "#ffffff"))
    (((background dark))  (:background "#1b1f24"))
    (t (:background "#ffffff")))
  "选择框卡片的底色。")

(defface choice-card-border
  '((((background light)) (:foreground "#e1e4e8"))
    (((background dark))  (:foreground "#30363d"))
    (t (:foreground "#e1e4e8")))
  "选择框卡片的外框。")

(defface choice-selected
  '((((background light)) (:background "#eef4ff"))
    (((background dark))  (:background "#1f2a3a"))
    (t (:background "#eef4ff")))
  "选择框里选中/悬停那一项的底色。")

(defface choice-selected-border
  '((((background light)) (:foreground "#b6d0ff"))
    (((background dark))  (:foreground "#3b5b8a"))
    (t (:foreground "#b6d0ff")))
  "选择框里选中那一项的描边。")

(defface choice-badge
  '((((background light)) (:background "#f0f1f3"))
    (((background dark))  (:background "#262c33"))
    (t (:background "#f0f1f3")))
  "选择框选项序号的徽标底色。")

(defface choice-badge-fg
  '((((background light)) (:foreground "#3f454d"))
    (((background dark))  (:foreground "#9aa4b2"))
    (t (:foreground "#5b6470")))
  "选择框选项序号/复选框的字色。")

(defface choice-chip
  '((((background light)) (:background "#dbeafe"))
    (((background dark))  (:background "#1b2b4a"))
    (t (:background "#e8f0fe")))
  "选择框「推荐」chip 的底色。")

(defface choice-chip-fg
  '((((background light)) (:foreground "#2563eb"))
    (((background dark))  (:foreground "#8ab4ff"))
    (t (:foreground "#2563eb")))
  "选择框「推荐」chip 的字色。")

(defface list-chip
  '((((background light)) (:foreground "#2563eb" :background "#dbeafe"))
    (((background dark))  (:foreground "#8ab4ff" :background "#22345a"))
    (t (:foreground "#2563eb" :background "#dbeafe")))
  "清单卡片里的强调 chip（当前/运行中/选中）。")

(defface list-chip-muted
  '((((background light)) (:foreground "#3f454d" :background "#f0f1f3"))
    (((background dark))  (:foreground "#9aa4b2" :background "#262c33"))
    (t (:foreground "#3f454d" :background "#f0f1f3")))
  "清单卡片里的次级 chip（计数/排序/来源）。")


;;; ---------------------------------------------------------------------------
;;; 表面层级（GM1.3）：页面 / 面板 / 浮起，以及细边与强调色
;;; ---------------------------------------------------------------------------

(defface surface-0
  '((((background light)) (:background "#ffffff"))
    (((background dark))  (:background "#0f1115"))
    (t (:background "#ffffff")))
  "第一层：窗口/正文底。")

(defface surface-1
  '((((background light)) (:background "#f6f7f9"))
    (((background dark))  (:background "#16191d"))
    (t (:background "#f6f7f9")))
  "第二层：面板/状态栏/代码块。")

(defface surface-2
  '((((background light)) (:background "#ffffff"))
    (((background dark))  (:background "#1d2127"))
    (t (:background "#ffffff")))
  "第三层：卡片/浮层/补全候选。")

(defface border-subtle
  '((((background light)) (:foreground "#e1e4e8"))
    (((background dark))  (:foreground "#2b313a"))
    (t (:foreground "#e1e4e8")))
  "细边：不抢注意力，只分层。")

(defface accent
  '((((background light)) (:foreground "#2563eb"))
    (((background dark))  (:foreground "#5b9dff"))
    (t (:foreground "#2563eb")))
  "单一强调色。")

(defface overlay-shadow
  '((((background light)) (:background "#dfe3e9"))
    (((background dark))  (:background "#050608"))
    (t (:background "#e6e8ec")))
  "浮层/选择框的伪阴影（CLIM ink 没有 alpha，用预混合色）。")
