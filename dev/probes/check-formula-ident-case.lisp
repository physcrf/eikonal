;;; 公式里在已有大写单字母变量旁键入字母：大小写不能被吞掉。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-formula-ident-case.lisp
;;;
;;; 报告：在页面公式 `N` 的左缘键入 `x`，N 变成小写 n（公式变成符号 XN，
;;; 渲染时按小写查表 → "nx"）。判据：键入后的标识符保留键入时的拼写大小写，
;;; 渲染出的 noads 与全小写版本不同；全大写的老符号仍然按小写排（不回归）。
(cl:in-package #:cl-user)

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun type-char (initial character offset)
  (let* ((formula (eikonal.math:make-math-formula initial))
         (state (eikonal.math:ensure-formula-edit-state
                 (eikonal.editor.api:make-view-state))))
    (eikonal.math:formula-editor-focus state formula nil offset)
    (eikonal.math:formula-editor-type-character state character)
    (let* ((edited (eikonal.math:formula-edit-state-formula state))
           (expression (eikonal.math:formula-expression edited))
           (name (if (symbolp expression) (symbol-name expression) nil))
           (noads (and name (eikonal.math::variable-noads name)))
           (lower-noads (and name (eikonal.math::variable-noads
                                   (string-downcase name)))))
      (list expression name
            (and noads lower-noads (not (equalp noads lower-noads)))))))

;;; 1. 在 `N` 的左缘键入 `x`：拼写保留，渲染不再落成小写 `xn`。
(let ((result (type-char #\N #\x 0)))
  (check "N 左缘键入 x：表达式保留大小写"
         (and (second result) (string= "xN" (second result)))
         (format nil "~s" (first result)))
  (check "N 左缘键入 x：渲染区别于全小写 xn"
         (third result)
         (format nil "~s" (first result))))

;;; 2. 在 `N` 的右缘键入 `x`：同样不能把小写化后的 `nx` 当结果。
(let ((result (type-char #\N #\x 1)))
  (check "N 右缘键入 x：表达式保留大小写"
         (and (second result) (string= "Nx" (second result)))
         (format nil "~s" (first result)))
  (check "N 右缘键入 x：渲染区别于全小写 nx"
         (third result)
         (format nil "~s" (first result))))

;;; 3. 老的全大写多字母符号仍按小写名字排版（旧文档不回归）。
(check "全大写老符号 XN 仍按小写名字查表"
       (equalp (eikonal.math::variable-noads "XN")
               (eikonal.math::symbol-noads "xn"))
       (format nil "~s" (eikonal.math::variable-noads "XN")))

;;; 4. 小写标识符照旧（foo 逐字母排成 f o o）。
(check "小写标识符 foo 仍逐字母排"
       (equalp (eikonal.math::variable-noads "foo")
               (eikonal.math::text-noads "foo"))
       (format nil "~s" (eikonal.math::variable-noads "foo")))

(format t "~&@@@ FORMULA-IDENT-CASE 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-IDENT-CASE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-IDENT-CASE-FAILED~%") (uiop:quit 1)))
