;;; eikonal 的浅色主题：白底、深灰正文、蓝色光标与链接。
;;;
;;; 这是默认外观的一份显式快照。有了它，切到深色主题再切回来时每个 face 都有明确的
;;; 回落值，而不是靠 defface 的默认规格猜。
(cl:in-package #:eikonal.theme)

(deftheme eikonal-light "eikonal 浅色主题：白底深字。" :kind :color)

(custom-theme-set-faces
 'eikonal-light
 '(default ((t (:foreground "#1f2328" :background "#ffffff"))))
 '(cursor ((t (:foreground "#ffffff" :background "#4778ff"))))
 '(region ((t (:foreground "#1f2328" :background "#cfe2ff"))))
 '(shadow ((t (:foreground "#8a8a8a"))))
 '(link ((t (:foreground "#0550ae" :underline t))))
 '(highlight ((t (:foreground "#1f2328" :background "#fff3b0"))))
 '(isearch ((t (:inherit highlight))))
 '(isearch-fail ((t (:foreground "#1f2328" :background "#ffd7d5"))))
 '(minibuffer-prompt ((t (:foreground "#0550ae" :face :bold))))
 '(mode-line ((t (:foreground "#333333" :background "#e8e8e8"))))
 '(mode-line-inactive ((t (:foreground "#777777" :background "#f4f4f4"))))
 '(warning ((t (:foreground "#9a6700" :face :bold))))
 '(error ((t (:foreground "#cf222e" :face :bold))))
 '(success ((t (:foreground "#1a7f37" :face :bold))))
 '(completion-overlay ((t (:foreground "#1f2328" :background "#fdfdf4"))))
 '(completion-overlay-selected ((t (:foreground "#1f2328" :background "#dbe9ff"))))
 '(completion-overlay-border ((t (:foreground "#1f2328"))))
 '(markdown-heading ((t (:family :sans-serif :face :bold :size :large))))
 '(markdown-code ((t (:family :fix :face :roman :size :small))))
 '(markdown-blockquote ((t (:family :serif :face :italic :size :normal))))
 '(markdown-body ((t (:family :fix :face :roman :size :normal))))
 '(markdown-strong ((t (:face :bold))))
 '(markdown-emphasis ((t (:face :italic))))
 '(markdown-code-inline ((t (:family :fix :background "#f1f2f4"))))
 '(markdown-link ((t (:foreground "#0550ae" :underline t))))
 '(formula ((t (:foreground "#4778ff"))))
 '(chat-user ((t (:foreground "#1f2328" :background "#edf4ff"))))
 '(chat-assistant ((t (:foreground "#1f2328"))))
 '(chat-code ((t (:foreground "#1f2328" :background "#f3f3f3"))))
 '(chat-code-header ((t (:background "#ebebeb"))))
 '(chat-code-border ((t (:foreground "#e0e0e0"))))
 '(chat-table-header ((t (:background "#f2f2f2"))))
 '(chat-table-border ((t (:foreground "#c7c7c7"))))
 '(chat-composer-border ((t (:foreground "#c2c2c2")))))

(provide-theme 'eikonal-light)
