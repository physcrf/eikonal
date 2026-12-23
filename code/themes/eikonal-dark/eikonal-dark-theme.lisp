;;; eikonal 的深色主题。
;;;
;;; 只覆盖 face，不改布局或字体大小；正文仍用窗格自己的字体，所以换主题不会突然变宽
;;; 或变高。Markdown 的行级样式来自 markdown-* 这组 face。
(cl:in-package #:eikonal.theme)

(deftheme eikonal-dark "eikonal 深色主题：深底浅字。" :kind :color)

(custom-theme-set-faces
 'eikonal-dark
 '(default ((t (:foreground "#d4d4d4" :background "#0f1115"))))
 '(cursor ((t (:foreground "#1e1e1e" :background "#4b8bf5"))))
 '(region ((t (:foreground "#e8e8e8" :background "#264f78"))))
 '(selection-inactive ((t (:foreground "#4c525a" :background "#2d3137"))))
 '(shadow ((t (:foreground "#8a8a8a"))))
 '(link ((t (:foreground "#4fc1ff" :underline t))))
 '(highlight ((t (:foreground "#f0e6b0" :background "#4a3f00"))))
 '(isearch ((t (:inherit highlight))))
 '(isearch-fail ((t (:foreground "#ffd7d5" :background "#5a1d1d"))))
 '(minibuffer-prompt ((t (:foreground "#4fc1ff" :face :bold))))
 '(mode-line ((t (:foreground "#d4d4d4" :background "#16191d"))))
 '(mode-line-inactive ((t (:foreground "#8a8a8a" :background "#12151a"))))
 '(warning ((t (:foreground "#e3b341" :face :bold))))
 '(error ((t (:foreground "#ff7b72" :face :bold))))
 '(success ((t (:foreground "#56d364" :face :bold))))
 '(completion-overlay ((t (:foreground "#d4d4d4" :background "#1d2127"))))
 '(completion-overlay-selected ((t (:foreground "#ffffff" :background "#264f78"))))
 '(completion-overlay-border ((t (:foreground "#2b313a"))))
 '(markdown-heading ((t (:foreground "#dcdcaa" :family :sans-serif
                                     :face :bold :size :large))))
 '(markdown-code ((t (:foreground "#ce9178" :family :fix
                                  :face :roman :size :small))))
 '(markdown-blockquote ((t (:foreground "#9cdcfe" :family :serif
                                       :face :italic :size :normal))))
 '(markdown-body ((t (:foreground "#d4d4d4" :family :fix
                                 :face :roman :size :normal))))
 '(markdown-strong ((t (:foreground "#ffffff" :face :bold))))
 '(markdown-emphasis ((t (:foreground "#d7ba7d" :face :italic))))
 '(markdown-code-inline ((t (:foreground "#ce9178" :family :fix :background "#2b2d30"))))
 '(markdown-link ((t (:foreground "#4fc1ff" :underline t))))
 '(formula ((t (:foreground "#4b8bf5"))))
 '(chat-user ((t (:foreground "#d4d4d4" :background "#2a3a52"))))
 '(chat-assistant ((t (:foreground "#d4d4d4"))))
 '(chat-code ((t (:foreground "#d4d4d4" :background "#16191d"))))
 '(chat-code-header ((t (:background "#1d2127"))))
 '(chat-code-border ((t (:foreground "#2b313a"))))
 '(chat-table-header ((t (:background "#1d2127"))))
 '(chat-table-border ((t (:foreground "#2b313a"))))
 '(chat-composer-border ((t (:foreground "#2b313a"))))
 '(choice-card ((t (:background "#1d2127"))))
 '(choice-card-border ((t (:foreground "#2b313a"))))
 '(choice-selected ((t (:background "#1f2a3a"))))
 '(choice-selected-border ((t (:foreground "#3b5b8a"))))
 '(choice-badge ((t (:background "#262c33"))))
 '(choice-badge-fg ((t (:foreground "#9aa4b2"))))
 '(choice-chip ((t (:background "#22345a"))))
 '(choice-chip-fg ((t (:foreground "#8ab4ff"))))
 '(list-chip ((t (:foreground "#8ab4ff" :background "#22345a"))))
 '(list-chip-muted ((t (:foreground "#9aa4b2" :background "#262c33"))))
 '(surface-0 ((t (:background "#0f1115"))))
 '(surface-1 ((t (:background "#16191d"))))
 '(surface-2 ((t (:background "#1d2127"))))
 '(border-subtle ((t (:foreground "#2b313a"))))
 '(accent ((t (:foreground "#5b9dff"))))
 '(overlay-shadow ((t (:background "#000000")))))

(provide-theme 'eikonal-dark)
