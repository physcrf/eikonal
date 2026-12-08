;;; check-package-bindings.lisp --- GP2.0: audit package exports against bindings.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-package-bindings.lisp
;;;   CHECK_PACKAGE_BINDINGS_STRICT=1 sbcl ...   ; fail on non-allowlisted misses
;;;
;;; 背景：EIKONAL.EDITOR.BASE 的 defpackage 导出表还是包拆分前的“兼容壳”，
;;; 很多导出符号在定义搬到 SURFACE / PLATFORM / CHAT 之后只剩同名壳。导入方
;;; （例如 eikonal.editor.api）因此以为符号“已绑定”，运行到才 undefined
;;; function。这个手动探针把“导出名”与三态绑定（fboundp / boundp /
;;; find-class）对一遍，给出可重复的 before/after 数字。
;;;
;;; 判据（GP2）：除 allowlist 里的设计符/类型名外，BASE 与 API 的 missing 为 0。
;;; 不是门禁，不进 `make test`。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defun symbol-bound-somehow-p (symbol)
  "True when SYMBOL has any of the three bindings a consumer can rely on."
  (or (fboundp symbol)
      (boundp symbol)
      (not (null (find-class symbol nil)))))

;; Allowlist: exported names that are intentionally unbound.  All entries are
;; designators: the symbol IS the protocol value (CLIM looks it up in a table)
;; or a slot/type name used by SLOT-VALUE / DEFCLASS, so it never gets a
;; variable or function binding of its own.  No real function/macro/variable
;; belongs here.
(defparameter *unbound-allowlist*
  '(;; CLIM command-table designators (registered by define-command-table; the
    ;; symbol is the table key, not a value).
    ("ASCII-INSERT-TABLE" . "CLIM 命令表设计符")
    ("CHAT-INPUT-TABLE" . "CLIM 命令表设计符（chat 注册）")
    ("CHAT-SURFACE-TABLE" . "CLIM 命令表设计符（chat 注册）")
    ("COMPLETION-TABLE" . "CLIM 命令表设计符")
    ("DELETE-TABLE" . "CLIM 命令表设计符")
    ("DOCUMENT-SURFACE-TABLE" . "CLIM 命令表设计符（surface 注册）")
    ("FUNDAMENTAL-TABLE" . "CLIM 命令表设计符")
    ("GLOBAL-TABLE" . "CLIM 命令表设计符（base 注册）")
    ("MAIN-DOCUMENT-SURFACE-TABLE" . "CLIM 命令表设计符（surface 注册）")
    ("MAIN-LINE-VIEW-TABLE" . "CLIM 命令表设计符（surface 注册）")
    ("MOTION-TABLE" . "CLIM 命令表设计符")
    ("TEXT-EDITING-TABLE" . "CLIM 命令表设计符（surface 注册）")
    ;; defclass slot names: code reaches them with (SLOT-VALUE PANE 'NAME) and
    ;; subclasses spell EIKONAL.EDITOR.SURFACE:NAME, so the symbol is the key.
    ("LAYOUT-ANNOTATION-COUNT" . "document-surface-pane 的槽名设计符")
    ("LAYOUT-CJK-SPACING" . "document-surface-pane 的槽名设计符")
    ("LAYOUT-DOCUMENT" . "document-surface-pane 的槽名设计符")
    ("LAYOUT-EPOCH" . "document-surface-pane 的槽名设计符")
    ("LAYOUT-FONT-KEY" . "document-surface-pane 的槽名设计符")
    ("LAYOUT-HIDDEN-KEY" . "document-surface-pane 的槽名设计符")
    ("LAYOUT-JUSTIFY" . "document-surface-pane 的槽名设计符")
    ("LAYOUT-LINE-BREAK" . "document-surface-pane 的槽名设计符")
    ("LAYOUT-NODE-COUNT" . "document-surface-pane 的槽名设计符")
    ("LAYOUT-REVISION" . "document-surface-pane 的槽名设计符")
    ("LAYOUT-TYPESET-P" . "document-surface-pane 的槽名设计符")
    ("LAYOUT-WIDTH" . "document-surface-pane 的槽名设计符")
    ("TYPESET-METRICS" . "document-surface-pane 的槽名设计符")
    ;; CLIM presentation type designator used by chat commands.
    ("CHAT-MESSAGE-PRESENTATION" . "CLIM presentation 类型设计符")))

(defun allowlisted-p (symbol)
  (assoc (symbol-name symbol) *unbound-allowlist* :test #'string=))

(defparameter *audited-packages*
  '("EIKONAL.EDITOR.BASE"
    "EIKONAL.EDITOR.SURFACE"
    "EIKONAL.EDITOR.CHAT"
    "EIKONAL.EDITOR.PLATFORM"
    "EIKONAL.EDITOR.API"))

(let ((strict-p (uiop:getenv "CHECK_PACKAGE_BINDINGS_STRICT"))
      (summary '())
      (unexpected 0)
      (allowlisted 0))
  (dolist (package-name *audited-packages*)
    (let* ((package (find-package package-name))
           (missing '()))
      (unless package
        (format t "~&@@@ 缺少包 ~a~%" package-name)
        (incf unexpected))
      (when package
        (do-external-symbols (symbol package)
          (unless (symbol-bound-somehow-p symbol)
            (if (allowlisted-p symbol)
                (incf allowlisted)
                (push symbol missing)))))
      (setf missing (sort missing #'string< :key #'symbol-name))
      (push (list package-name (length missing) missing) summary)))
  (dolist (entry (reverse summary))
    (format t "~&@@@ PACKAGE-BINDINGS ~a missing=~d~%"
            (first entry) (second entry))
    (dolist (symbol (third entry))
      (format t "~&      ~a::~a~%" (first entry) (symbol-name symbol))))
  (dolist (entry summary)
    (setf unexpected (+ unexpected (second entry))))
  (format t "~&@@@ PACKAGE-BINDINGS-ALLOWLISTED ~d~%" allowlisted)
  (if (or (zerop unexpected) (not strict-p))
      (format t "~&@@@ PACKAGE-BINDINGS-OK missing=~d allowlisted=~d~%"
              unexpected allowlisted)
      (progn
        (format t "~&@@@ PACKAGE-BINDINGS-FAILED missing=~d~%" unexpected)
        (uiop:quit 1))))
