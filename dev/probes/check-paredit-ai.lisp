;;; PAREDIT AI 闸门的手动探针（PA1.1–PA1.3；不进 make test）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-paredit-ai.lisp
;;;
;;; 覆盖：
;;;   - 容错扫描器：字符串、行注释、嵌套块注释、#\(、#\)、|...|、\(、\)、
;;;     未结束字符串/块注释/竖线符号；
;;;   - VALIDATE-LISP-EDIT-FOR-TOOL：只对 Lisp 主模式缓冲区生效；
;;;   - EDITOR-APPLY-EDIT：批量编辑结束后不平衡 → PAREDIT_UNBALANCED，
;;;     revision 与撤销深度都不变；平衡批量与「中途不平衡、最终平衡」通过；
;;;   - PA1.1：Lisp 缓冲区上 call-command 只放行 save/write/undo/redo。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun scan-kind (text)
  (let ((report (eikonal.lisp-mode:lisp-delimiter-scan text)))
    (and report (eikonal.lisp-mode:delimiter-report-kind report))))

(defun lisp-buffer (text)
  (eikonal.buffer:make-text-buffer-from-string
   text :mode eikonal.lisp-mode:lisp-mode))

(defun text-buffer (text)
  (eikonal.buffer:make-text-buffer-from-string
   text :mode (eikonal.base:find-mode 'eikonal.base:text-mode)))

(defun pos (index offset)
  (eikonal.document:make-document-position index offset))

(defun plain (document)
  (eikonal.document:document-plain-text document))

(defun unbalanced-p (thunk)
  "Run THUNK; T when it signals PAREDIT-UNBALANCED, else the error/result."
  (handler-case
      (progn (funcall thunk) nil)
    (eikonal.lisp-mode:paredit-unbalanced () t)
    (error (condition) condition)))

;;; ---------------------------------------------------------------------------
;;; 1. 扫描器：这些括号都不是结构
;;; ---------------------------------------------------------------------------

(dolist (entry '(("|(|" nil "竖线符号里的 (")
                ("|)|" nil "竖线符号里的 )")
                ("|a;b|" nil "竖线符号里的分号")
                ("|a\"b|" nil "竖线符号里的双引号")
                ("|a\\|b|" nil "竖线符号里的转义竖线")
                ("\\( " nil "反斜杠转义的 (")
                 ("\\)" nil "反斜杠转义的 )")
                 ("(defun foo ())" nil "平衡")
                 ("\"(\"" nil "字符串里的 (")
                 ("; (" nil "行注释里的 (")
                 ("#| ( |#" nil "块注释里的 (")
                 ("#\\(" nil "#\\( 字符字面量")
                 ("#\\)" nil "#\\) 字符字面量")
                 ("#| #| ( |# |#" nil "嵌套块注释")
                 ("(defun foo ()" :unclosed-open "未闭合的 (")
                 ("foo)" :unexpected-close "多出来的 )")
                 ("\"(" :unterminated-string "未结束字符串")
                 ("#| (" :unterminated-block-comment "未结束块注释")
                 ("|abc" :unterminated-escaped-symbol "未结束竖线符号")))
  (destructuring-bind (text expected label) entry
    (check (format nil "扫描：~a" label)
           (equal expected (scan-kind text))
           (format nil "~s → ~s" text (scan-kind text)))))

;;; ---------------------------------------------------------------------------
;;; 2. VALIDATE-LISP-EDIT-FOR-TOOL 只约束 Lisp 缓冲区
;;; ---------------------------------------------------------------------------

(check "平衡的 Lisp 缓冲区通过校验"
       (null (unbalanced-p (lambda ()
                             (eikonal.lisp-mode:validate-lisp-edit-for-tool
                              (lisp-buffer "(defun foo ())"))))))
(check "不平衡的 Lisp 缓冲区被拒"
       (unbalanced-p (lambda ()
                       (eikonal.lisp-mode:validate-lisp-edit-for-tool
                        (lisp-buffer "(defun foo ()"))))
       "PAREDIT_UNBALANCED")
(check "非 Lisp 缓冲区不参与括号校验"
       (null (unbalanced-p
              (lambda ()
                (eikonal.lisp-mode:validate-lisp-edit-for-tool
                 (text-buffer "(defun foo ()"))))))

;;; ---------------------------------------------------------------------------
;;; 3. EDITOR-APPLY-EDIT：事务内最终文本校验
;;; ---------------------------------------------------------------------------

(let* ((buffer (lisp-buffer "(defun foo ())"))
       (before-revision (eikonal.document:document-revision buffer))
       (before-depth (eikonal.document:document-undo-depth buffer))
       (outcome (unbalanced-p
                 (lambda ()
                   (eikonal.editor.platform:editor-apply-edit
                    buffer before-revision
                    (list (list :op :insert :at (pos 0 2) :text "(")))))))
  (check "不平衡插入被拒" (eq outcome t) "PAREDIT_UNBALANCED")
  (check "被拒后正文不变" (string= "(defun foo ())" (plain buffer)) (plain buffer))
  (check "被拒后 revision 不变"
         (= before-revision (eikonal.document:document-revision buffer))
         (format nil "~d → ~d" before-revision
                 (eikonal.document:document-revision buffer)))
  (check "被拒后不留撤销条目"
         (= before-depth (eikonal.document:document-undo-depth buffer))
         (format nil "~d → ~d" before-depth
                 (eikonal.document:document-undo-depth buffer))))

(let* ((buffer (lisp-buffer "(defun foo ())"))
       (before (eikonal.document:document-revision buffer))
       (result (eikonal.editor.platform:editor-apply-edit
                buffer before
                (list (list :op :insert :at (pos 0 14) :text " (bar)")))))
  (check "平衡批量编辑通过"
         (and (getf result :revision-after) (= 1 (getf result :revision-after)))
         (format nil "~s" result))
  (check "平衡批量编辑后正文正确"
         (string= "(defun foo ()) (bar)" (plain buffer)) (plain buffer))
  (check "平衡批量编辑后有一条撤销"
         (= 1 (eikonal.document:document-undo-depth buffer))))

(let* ((buffer (lisp-buffer "(foo)"))
       (before (eikonal.document:document-revision buffer))
       (result (eikonal.editor.platform:editor-apply-edit
                buffer before
                (list (list :op :insert :at (pos 0 1) :text "(")
                      (list :op :insert :at (pos 0 4) :text ")")))))
  (check "多 op 中途不平衡、最终平衡 → 通过"
         (and result (string= "((foo))" (plain buffer)))
         (plain buffer)))

;;; ---------------------------------------------------------------------------
;;; 4. PA1.1：Lisp 缓冲区上的 call-command 白名单
;;; ---------------------------------------------------------------------------

(let ((policy-symbol (find-symbol "PLATFORM-PAREDIT-COMMAND-ALLOWED-P"
                                  "EIKONAL.EDITOR.PLATFORM")))
  (check "白名单辅助函数在平台包" (not (null policy-symbol)))
  (when policy-symbol
    (flet ((allowed (name)
             (funcall policy-symbol (find-symbol name "EIKONAL.EDITOR.BASE"))))
      (dolist (name '("SAVE-BUFFER" "WRITE-FILE" "UNDO" "REDO"))
        (check (format nil "call-command 放行 ~a" name) (allowed name)))
      (check "call-command 拒绝 COM-DELETE"
             (not (allowed "COM-DELETE")))
      (check "call-command 拒绝 COM-KILL-LINE"
             (not (allowed "COM-KILL-LINE")))
      (check "call-command 拒绝 COM-DELETE-WORD"
             (not (allowed "COM-DELETE-WORD"))))))

(format t "~&@@@ PAREDIT-AI 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:exit :code (if (zerop *failures*) 0 1))
