;;; check-math-script-unicode-subscript.lisp --- Unicode 回退字形在上下标里也要排出来。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-math-script-unicode-subscript.lisp
;;;
;;; 报告状态：`main_v1.tex` 里的时间排序算符是 \mathcal{T}_{\mathcal{C}}，页面里
;;; 写的是 `(sub T C)`（U+1D4AF 与 U+1D49E 两个花体大写字母），GUI 只看得到 T，
;;; 下标 C 整块不见了；\oint 的下标同样不见。原因：INSTALL-UNICODE-GLYPHS
;;; 只把 Unicode 回退字形装进向量槽 0（cmr10），脚本字号用的 cmr7/cmr5（槽 4/8）
;;; 没有这些码，FETCH 失败，那个 noad 连盒子都不出。探针直接排 `(sub A C)` 与
;;; `(sub T C)`，数盒树里的字形：装对了下标就该有一个 cmr 119966 的字形盒。
;;;
;;; 花体大写字母是增补平面字符，探针里用 CODE-CHAR 取，不在源文件里写 4 字节 UTF-8。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun box-chars (box)
  "BOX 里所有字形盒的 (font-name . code)，按出现顺序。"
  (let ((acc '()))
    (labels ((walk (node)
               (when (eikonal.math.typesetting::char-node-p node)
                 (push (cons (eikonal.math.typesetting::math-font-name
                              (eikonal.math.typesetting::n-font node))
                             (eikonal.math.typesetting::n-character node))
                       acc))
               (when (member (eikonal.math.typesetting::n-type node) '(:hlist :vlist))
                 (loop for child = (eikonal.math.typesetting::n-list node)
                         then (eikonal.math.typesetting::n-link child)
                       while child
                       do (walk child)))))
      (walk box))
    (nreverse acc)))

(defun formula-boxes (expr)
  "EXPR 在 display/text 两种样式下的盒。"
  (list (eikonal.math:math-formula-box expr)
        (eikonal.math:math-formula-box
         expr :style eikonal.math.typesetting:text-style)))

(let ((script-t (code-char #x1D4AF))       ; U+1D4AF = 119983, \mathcal{T}
      (script-c (code-char #x1D49E)))      ; U+1D49E = 119966, \mathcal{C}
  (handler-case
      (progn
        (dolist (case (list (list "a/c" (eikonal.math:seq (eikonal.math:sub #\A script-c)))
                            (list "t-c" (eikonal.math:seq (eikonal.math:sub script-t script-c)))))
          (destructuring-bind (label expr) case
            (loop for box in (formula-boxes expr)
                  for style in '("display" "text")
                  do (let* ((chars (box-chars box))
                            (contour (find-if (lambda (c)
                                                (and (string= (car c) "cmr")
                                                     (= (cdr c) (char-code script-c))))
                                              chars)))
                       (check (format nil "~a/~a 下标 C 的字形盒排出来了" label style)
                              (not (null contour))
                              (format nil "chars=~s" chars))))))
        ;; 嵌套（scriptscript）也一样。
        (let* ((expr (eikonal.math:seq (eikonal.math:sub #\A (eikonal.math:sub #\B script-c))))
               (chars (box-chars (eikonal.math:math-formula-box expr)))
               (contour (find-if (lambda (c) (and (string= (car c) "cmr")
                                                  (= (cdr c) (char-code script-c))))
                                 chars)))
          (check "scriptscript 里的 C 也排出来了" (not (null contour))
                 (format nil "chars=~s" chars))))
    (error (e)
      (format t "~&@@@ 异常 ~a~%" e)
      (sb-debug:print-backtrace :count 10 :stream *standard-output*))))

(finish-output)
(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ MATH-SCRIPT-UNICODE-SUB-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MATH-SCRIPT-UNICODE-SUB-FAILED~%") (uiop:quit 1)))
