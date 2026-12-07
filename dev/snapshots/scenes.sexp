;;; T0 fixed visual scenes, plus the older repro scenes.  The functions live in
;;; dev/repro-shot.lisp; this file is the reviewable manifest (names/order must
;;; stay stable).  19 entries == 19 PNGs in dev/snapshots/baseline/.
;;;
;;; 6 legacy repro scenes (they predate T0 and are kept because they pin real
;;; bug fixes: caret placement, live blocks, tail blanks, fence nesting, bubble
;;; summary spacing, inline-code chips):
((:name "caret" :description "用户消息里的光标位置（洋红标记）")
 (:name "live-block" :description "流式回复的 live 块不撑用户气泡")
 (:name "tail-blank" :description "消息末尾空行不拉长气泡")
 (:name "fence" :description "四反引号里的三反引号块只出一张卡")
 (:name "bubble-summary" :description "过程串总账行与收尾正文的间距")
 (:name "inline-code" :description "行内 code chip 不贴行高、不叠灰底")
 ;; T0 的十个固定场景（可加不可减）:
 (:name "chat-user" :description "用户气泡 + 时间 + 短消息")
 (:name "chat-code" :description "带 lisp 语言标签的代码卡")
 (:name "chat-table" :description "表格 + 表头 + 边框")
 (:name "chat-error" :description "错误消息（kind :error）")
 (:name "doc-heading" :description "H1/H2/H3 + 正文（document 段落样式）")
 (:name "doc-math" :description "公式占位与行内 code 混排")
 (:name "doc-media" :description "表格 / 代码块 / 图片说明混排")
 (:name "doc-narrow" :description "720px 窄窗中文与行内 code")
 (:name "dark-chat" :description "深色主题下的用户气泡")
 (:name "dark-doc" :description "深色主题下的标题与正文（深底浅字）")
 ;; V0 新增的两个最小像素场景（给 V1 的 :face 提供像素证据）:
 (:name "isearch-hit" :description "C-s 命中的 :face :isearch 背景")
 (:name "lisp-font-lock" :description "Lisp 注释/字符串/关键字的 :face 颜色")
 (:name "question-choice" :description "问题选择框：卡片底、整行色带、序号/提示"))
