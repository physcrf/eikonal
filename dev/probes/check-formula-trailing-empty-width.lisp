;;; check-formula-trailing-empty-width.lisp --- 公式末尾的 (empty) 不该撑出空白。
;;;
;;; 用户 2026-12-27：「光标在目前位置的时候，数学环境内右侧似乎有个空格」。
;;; 公式 `(seq (uprt "d") #\t #\= (empty))` 末尾的 (empty) 是编辑器的光标槽，
;;; 它按 0.5em 的 :PLACEHOLDER 排版，于是公式右侧多出一块空白（实测
;;; 1620194 - 1292514 = 327680 sp 整好是占位盒宽）。序列末尾的空槽现在不再算宽度；
;;; 结构中间的空槽（分式分子、矩阵格子）保留占位宽度。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(in-package :eikonal.math)

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun probe-width (expression)
  (tex:n-width (math-formula-box expression)))

(handler-case
    (let* ((plain (seq (var "x") (var "y")))
           (tail (seq (var "x") (var "y") (empty)))
           (middle (seq (var "x") (empty) (var "y")))
           (w-plain (probe-width plain))
           (w-tail (probe-width tail))
           (w-middle (probe-width middle))
           (placeholder (tex:n-width (tex:placeholder-node))))
      (format t "~&@@@ 参考：plain=~a tail=~a middle=~a placeholder=~a~%"
              w-plain w-tail w-middle placeholder)
      (check "末尾 (empty) 不再增加公式宽度（数学右侧不再有 0.5em 空白）"
             (= w-tail w-plain)
             (format nil "tail=~a plain=~a diff=~a"
                     w-tail w-plain (- w-tail w-plain)))
      (check "结构中间的空槽仍保留占位宽度（分式分子/矩阵格子）"
             (= (- w-middle w-plain) placeholder)
             (format nil "middle=~a plain=~a diff=~a placeholder=~a"
                     w-middle w-plain (- w-middle w-plain) placeholder)))
  (error (e)
    (incf *failures*)
    (format t "~&@@@ 探针异常：~a~%" e)))

(format t "~&@@@ 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-TRAILING-EMPTY-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-TRAILING-EMPTY-FAILED~%") (uiop:quit 1)))
