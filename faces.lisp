;;;; eikonal.markdown — Markdown 自己的 face 默认值。
;;;;
;;;; 这些 face 以前在 eikonal.theme 的 FACES.LISP 里；现在由 markdown 包在加载时
;;;; 注册。主题文件仍可以覆盖它们（custom-theme-set-faces 只存名字），但 core
;;;; 不需要知道 Markdown 的显示词汇。
(cl:in-package #:eikonal.markdown)

(defface markdown-heading
  '((t (:inherit heading)))
  "Markdown 标题行。")

(defface markdown-code
  '((t (:face :roman :size :small)))
  "Markdown 围栏行。

  不指定 :family：代码族由窗格/字体 profile 的 code-family 决定（文档 :fix、
  聊天 :chat）。写死 :fix 会把聊天代码块拉回 LM Roman。")

(defface markdown-blockquote
  '((t (:family :serif :face :italic :size :normal)))
  "Markdown 引用行。")

(defface markdown-body
  '((t (:face :roman :size :normal)))
  "Markdown 正文行。

不指定 :family：正文族由所在窗格决定 —— 文档用 :fix（Latin Modern Roman），
聊天框用 :chat（JetBrains Mono）。这里的 face 只管 face/size，不再把聊天框
硬拉回文档正文字体。")

(defface markdown-strong
  '((t (:inherit strong)))
  "Markdown 粗体。")

(defface markdown-emphasis
  '((t (:face :italic)))
  "Markdown 斜体。")

(defface markdown-code-inline
  '((((background light)) (:background "#f1f2f4"))
    (((background dark)) (:background "#2b2d30"))
    (t (:background "#f1f2f4")))
  "Markdown 行内代码：等宽 + 一层很淡的底色（dsh web 的 chip）。")

(defface markdown-link
  '((t (:inherit link)))
  "Markdown 链接。")
