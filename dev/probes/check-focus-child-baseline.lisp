;;; check-focus-child-baseline.lisp --- FM2 S4b/S4c CE0：子环境焦点的红基线。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-child-baseline.lisp
;;;
;;; 这份探针断言的是**目标**行为（CE1–CE3 之后应转绿），在当前 HEAD 上应红：
;;;   * 表格单元格位置派生的 navigable 不是 document（应为 table scope）；
;;;   * 该 scope 的 capabilities 声明 :cell；
;;;   * 公式内部位置的 navigable 不是 document（应为 formula scope）；
;;;   * 只读会话里公式 scope 的 focus-mode 是 :read-only；
;;;   * `NAVIGABLE-DESCRIBE-FOCUS` 能说出 table/formula。
;;;
;;; 红是信息，不是门禁；CE1/CE2/CE3 完成后把它加进 run-all 并转绿。

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun make-cell (text)
  (eikonal.document:make-block
   :table-cell (list (eikonal.document:make-text-run text))))

(defun make-row (&rest texts)
  (eikonal.document:make-block
   :table-row (mapcar #'make-cell texts)))

(defun table-document ()
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "before")
                (eikonal.document:make-line-break)
                (eikonal.document:make-block
                 :table
                 (list (make-row "name" "value")
                       (make-row "alpha" "beta")))
                (eikonal.document:make-line-break)
                (eikonal.document:make-text-run "after"))))

(defun formula-document ()
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "x")
                (eikonal.document:make-inline-object
                 (eikonal.math:make-math-formula
                  (eikonal.math:seq #\x #\= 1) :style :inline))
                (eikonal.document:make-text-run "y"))))

(defun aimed-navigable (document position &key read-only)
  "把 session caret 放到 POSITION，返回 `SESSION-FOCUS-CURSOR` 的 navigable。"
  (let* ((session (eikonal.base:make-document-session
                   document :backend :tree :read-only read-only))
         (position (eikonal.document:document-position-canonical
                    document position)))
    (eikonal.base:session-set-caret session position)
    (let ((cursor (eikonal.base:session-focus-cursor session)))
      (values (eikonal.focus:location-navigable
               (eikonal.focus:cursor-location cursor))
              session))))

;;; 1. 表格单元格：位置派生 scope（CE1/CE2）
(let* ((document (table-document))
       (cell-position
         (eikonal.document:make-document-position-path (vector 2 0 0 0) 0)))
  (multiple-value-bind (navigable session) (aimed-navigable document cell-position)
    (declare (ignore session))
    (check "表格 cell 的 navigable 不是 document（位置派生 scope）"
           (not (eq navigable document))
           (format nil "navigable=~s" (type-of navigable)))
    (check "表格 scope 声明 :cell"
           (member :cell (eikonal.focus:navigable-capabilities navigable))
           (format nil "caps=~s" (eikonal.focus:navigable-capabilities navigable)))
    (check "表格 scope 的 describe 说出 table"
           (let ((text (ignore-errors
                         (eikonal.focus:navigable-describe-focus navigable))))
             (and text (search "table" (string-downcase (princ-to-string text)))))
           (format nil "describe=~s"
                   (ignore-errors (eikonal.focus:navigable-describe-focus navigable))))))

;;; 2. 公式内部：位置派生 formula scope（CE1/CE3）
(let* ((document (formula-document))
       (formula-position
         (eikonal.document:make-document-position-path (vector 1) 0)))
  (multiple-value-bind (navigable session) (aimed-navigable document formula-position)
    (declare (ignore session))
    (check "公式位置的 navigable 不是 document（位置派生 scope）"
           (not (eq navigable document))
           (format nil "navigable=~s" (type-of navigable)))
    (check "公式 scope 声明 :token 或 :subexpression"
           (or (member :token (eikonal.focus:navigable-capabilities navigable))
               (member :subexpression
                       (eikonal.focus:navigable-capabilities navigable)))
           (format nil "caps=~s" (eikonal.focus:navigable-capabilities navigable))))
  (multiple-value-bind (navigable session)
      (aimed-navigable document formula-position :read-only t)
    (declare (ignore session))
    (check "只读会话的公式 scope focus-mode 是 :read-only"
           (eq :read-only (eikonal.focus:navigable-focus-mode navigable))
           (format nil "mode=~s"
                   (eikonal.focus:navigable-focus-mode navigable)))))

(format t "~&@@@ FOCUS-CHILD-BASELINE：检查数 = ~d，失败数 = ~d（CE0 红基线）~%"
        *checks* *failures*)
(finish-output)
(uiop:quit 0)
