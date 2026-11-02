;;; eikonal 的高对比主题：纯黑底、纯白字，强调色饱和度拉高。
(cl:in-package #:eikonal.theme)

(deftheme eikonal-contrast "eikonal 高对比主题。" :kind :color)

(custom-theme-set-faces
 'eikonal-contrast
 '(default ((t (:foreground "#ffffff" :background "#000000"))))
 '(cursor ((t (:foreground "#000000" :background "#ffff00"))))
 '(region ((t (:foreground "#ffffff" :background "#0050a0"))))
 '(shadow ((t (:foreground "#b0b0b0"))))
 '(link ((t (:foreground "#66ccff" :underline t))))
 '(highlight ((t (:foreground "#000000" :background "#ffff00"))))
 '(isearch ((t (:inherit highlight))))
 '(isearch-fail ((t (:foreground "#ffffff" :background "#b00020"))))
 '(minibuffer-prompt ((t (:foreground "#66ccff" :face :bold))))
 '(mode-line ((t (:foreground "#000000" :background "#ffffff"))))
 '(mode-line-inactive ((t (:foreground "#b0b0b0" :background "#202020"))))
 '(warning ((t (:foreground "#ffcc00" :face :bold))))
 '(error ((t (:foreground "#ff6666" :face :bold))))
 '(success ((t (:foreground "#66ff99" :face :bold))))
 '(completion-overlay ((t (:foreground "#ffffff" :background "#101010"))))
 '(completion-overlay-selected ((t (:foreground "#000000" :background "#ffff00"))))
 '(completion-overlay-border ((t (:foreground "#ffffff"))))
 '(markdown-heading ((t (:foreground "#ffff00" :family :sans-serif
                                     :face :bold :size :large))))
 '(markdown-code ((t (:foreground "#66ff99" :family :fix
                                  :face :roman :size :small))))
 '(markdown-blockquote ((t (:foreground "#66ccff" :family :serif
                                       :face :italic :size :normal))))
 '(markdown-body ((t (:foreground "#ffffff" :family :fix
                                 :face :roman :size :normal))))
 '(markdown-strong ((t (:foreground "#ffffff" :face :bold))))
 '(markdown-emphasis ((t (:foreground "#ffff00" :face :italic))))
 '(markdown-code-inline ((t (:foreground "#66ff99" :family :fix :background "#203020"))))
 '(markdown-link ((t (:foreground "#66ccff" :underline t))))
 '(formula ((t (:foreground "#ffff00"))))
 '(chat-user ((t (:foreground "#ffffff" :background "#003060"))))
 '(chat-assistant ((t (:foreground "#ffffff"))))
 '(chat-code ((t (:foreground "#ffffff" :background "#101010"))))
 '(chat-code-header ((t (:background "#222222"))))
 '(chat-code-border ((t (:foreground "#666666"))))
 '(chat-table-header ((t (:background "#1a1a1a"))))
 '(chat-table-border ((t (:foreground "#777777"))))
 '(chat-composer-border ((t (:foreground "#777777")))))

(provide-theme 'eikonal-contrast)
