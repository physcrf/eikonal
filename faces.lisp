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
  '((t (:family :fix :face :roman :size :small)))
  "Markdown 围栏行。")

(defface markdown-blockquote
  '((t (:family :serif :face :italic :size :normal)))
  "Markdown 引用行。")

(defface markdown-body
  '((t (:family :fix :face :roman :size :normal)))
  "Markdown 正文行。")

(defface markdown-strong
  '((t (:inherit strong)))
  "Markdown 粗体。")

(defface markdown-emphasis
  '((t (:face :italic)))
  "Markdown 斜体。")

(defface markdown-code-inline
  '((((background light)) (:family :fix :background "#f1f2f4"))
    (((background dark)) (:family :fix :background "#2b2d30"))
    (t (:family :fix)))
  "Markdown 行内代码：等宽 + 一层很淡的底色（dsh web 的 chip）。")

(defface markdown-link
  '((t (:inherit link)))
  "Markdown 链接。")
