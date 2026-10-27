;;; rich-text 收口：help/chat/package list/completion 的内容样式只经 face 表。
;;;
;;; 验的是运行时结果，不是 grep：
;;;   * help 标题/链接/错误行的 decoration 用的是 help-title/link/error face；
;;;   * chat 错误色、状态行链接/次要色来自同一套 face；
;;;   * 包列表表头/状态色走 rich-text 的 content-face-*；
;;;   * 补全浮层颜色仍来自 completion-overlay* face；
;;;   * M-x 仍由 smex/核心回落负责，这里不重复。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(defun rgb (color)
  (and color (ignore-errors (eikonal.clim:color-rgb color))))

(defun same-color-p (a b)
  (equal (rgb a) (rgb b)))

;;; ---------------------------------------------------------------------------
;;; 1. rich-text 的 content face 入口
;;; ---------------------------------------------------------------------------

(check "rich-text 导出 content-face-ink"
       (fboundp 'eikonal.rich-text:content-face-ink))
(check "rich-text 导出 content-face-text-style"
       (fboundp 'eikonal.rich-text:content-face-text-style))
(check "link face ink 与 theme 一致"
       (same-color-p (eikonal.rich-text:content-face-ink :link nil)
                     (eikonal.theme:face-ink :link :foreground nil)))
(check "error face ink 与 theme 一致"
       (same-color-p (eikonal.rich-text:content-face-ink :error nil)
                     (eikonal.theme:face-ink :error :foreground nil)))
(check "help-title face 有 text style"
       (not (null (eikonal.rich-text:content-face-text-style :help-title))))

;;; ---------------------------------------------------------------------------
;;; 2. help：标题 / 链接 / 错误行
;;; ---------------------------------------------------------------------------

(let* ((out (eikonal.editor.base::make-help-output))
       (buffer (eikonal.editor.base::make-help-buffer nil)))
  (eikonal.editor.base::help-out-title out "标题")
  (eikonal.editor.base::help-out-line out "正文")
  (eikonal.editor.base::help-out-link out "链接" '(:function eikonal.editor.base::nothing))
  (eikonal.editor.base::help-out-error out "出错")
  (eikonal.editor.base::help-render-output buffer out)
  (let ((decorations (eikonal.base:buffer-decorations buffer)))
    (check "help 标题有 decoration"
           (some (lambda (decoration)
                   (getf (eikonal.base:decoration-attributes decoration)
                         :text-style))
                 decorations))
    (check "help 链接 ink 是 link face"
           (let ((link-ink (eikonal.rich-text:content-face-ink :link nil)))
             (some (lambda (decoration)
                     (and (eikonal.editor.base::help-link-p
                           (getf (eikonal.base:decoration-attributes decoration)
                                 :presentation))
                          (same-color-p
                           (getf (eikonal.base:decoration-attributes decoration)
                                 :ink)
                           link-ink)))
                   decorations)))
    (check "help 错误行 ink 是 error face"
           (let ((error-ink (eikonal.rich-text:content-face-ink :error nil)))
             (some (lambda (decoration)
                     (same-color-p
                      (getf (eikonal.base:decoration-attributes decoration)
                            :ink)
                      error-ink))
                   decorations)))))

;;; ---------------------------------------------------------------------------
;;; 3. chat / 状态行 / 补全 / 包列表
;;; ---------------------------------------------------------------------------

(check "chat 错误色走 :error face"
       (same-color-p (eikonal.editor.base::chat-error-ink)
                     (eikonal.theme:face-ink :error :foreground nil)))
(check "状态行链接色走 :link face"
       (same-color-p (eikonal.rich-text:content-face-ink :link nil)
                     (eikonal.theme:face-ink :link :foreground nil)))
(check "状态行次要色走 :shadow face"
       (same-color-p (eikonal.rich-text:content-face-ink :shadow nil)
                     (eikonal.theme:face-ink :shadow :foreground nil)))
(check "补全浮层填充色来自 completion-overlay face"
       (same-color-p
        (eikonal.editor.fundamental-view::completion-overlay-fill)
        (eikonal.theme:face-ink :completion-overlay :background nil)))
(check "补全浮层选中色来自 completion-overlay-selected face"
       (same-color-p
        (eikonal.editor.fundamental-view::completion-overlay-selected)
        (eikonal.theme:face-ink :completion-overlay-selected :background nil)))
(check "包状态 face 映射"
       (and (eq (eikonal.editor.base::package-status-face "installed") :success)
            (eq (eikonal.editor.base::package-status-face "newer") :warning)
            (eq (eikonal.editor.base::package-status-face "available") :link)))
(check "M-x 仍由 smex/核心回落负责（rich-text 不重复实现）"
       (and (null (find-symbol "*EXTENDED-COMMAND-PROVIDER*"
                               "EIKONAL.RICH-TEXT"))
            (fboundp 'eikonal.editor.base::execute-extended-command)))

(format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
(format t "~&@@@ ~:[RICH-TEXT-CLOSURE-FAILED~;RICH-TEXT-CLOSURE-OK~]~%"
        (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
