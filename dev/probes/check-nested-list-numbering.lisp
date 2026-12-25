;;; check-nested-list-numbering.lisp --- 嵌套列表：子列表不清零外层编号，LaTeX
;;; 导出把子项嵌进所属项的 enumerate，而不是把外层列表拆成几段。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-nested-list-numbering.lisp
;;;
;;; 页面 derivations.eikon 第 1 节第 1 点下加了两个缩进子项（:indent 2）后，屏幕
;;; 上的外层列表编号变成 1. (1. 2.) 1. 2. 3. 4. 5.：LIST-ITEM-ORDINAL 遇到缩进
;;; 变化就把计数清零，LIST-RUN 也按同缩进截断，导出因此把外层拆成多个
;;; enumerate。契约：更深缩进的项属于前一项的子列表，不打断外层编号段。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(format t "~&@@@ 探测开始~%")
(finish-output)

(defun probe-report (name ok &optional detail)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun probe-call (package name &rest arguments)
  (let ((symbol (if package
                    (find-symbol name package)
                    (loop for p in (list-all-packages)
                          for s = (find-symbol name p)
                          when s return s))))
    (unless (and symbol (fboundp symbol))
      (error "找不到函数 ~a::~a" package name))
    (apply (symbol-function symbol) arguments)))

(defun count-occurrences (needle haystack)
  (loop with n = 0
        with start = 0
        for pos = (search needle haystack :start2 start)
        while pos
        do (incf n) (setf start (+ pos (length needle)))
        finally (return n)))

(let ((checks 0) (failures 0))
  (flet ((check (name ok &optional detail)
           (incf checks)
           (unless ok (incf failures))
           (probe-report name ok detail))
         (item (text &optional indent)
           (probe-call "EIKONAL.DOCUMENT" "MAKE-BLOCK"
                       :list-item
                       (list (probe-call "EIKONAL.DOCUMENT" "MAKE-TEXT-RUN" text))
                       :attributes (if indent (list :ordered t :indent indent) (list :ordered t))))
         (ordinal (document node)
           (probe-call "EIKONAL.DOCUMENT" "LIST-ITEM-ORDINAL" document node)))
    (handler-case
        (progn
          (load (merge-pathnames "../bootstrap.lisp" *load-truename*))
          (handler-bind ((warning #'muffle-warning))
            (ql:quickload "eikonal.editor" :silent t)
            (ql:quickload "eikonal.export/latex" :silent t))
          (let* ((i1 (item "one"))
                 (s1 (item "one-a" 2))
                 (s2 (item "one-b" 2))
                 (i2 (item "two"))
                 (i3 (item "three"))
                 (nodes (list i1 s1 s2 i2 i3))
                 (document (probe-call "EIKONAL.DOCUMENT" "MAKE-SIMPLE-DOCUMENT"
                                       :nodes nodes)))
            ;; 1. 外层编号：子列表不打断外层编号段。
            (check "外层第 2 项编号 2" (= 2 (ordinal document i2))
                   (format nil "得到 ~a" (ordinal document i2)))
            (check "外层第 3 项编号 3" (= 3 (ordinal document i3))
                   (format nil "得到 ~a" (ordinal document i3)))
            ;; 2. 子项自己的编号从 1 起。
            (check "子项编号 1、2"
                   (and (= 1 (ordinal document s1)) (= 2 (ordinal document s2)))
                   (format nil "得到 ~a ~a" (ordinal document s1) (ordinal document s2)))
            ;; 3. LIST-RUN 把子项接在所属项后面，供导出嵌套。
            (multiple-value-bind (items rest)
                (probe-call "EIKONAL.DOCUMENT" "LIST-RUN" nodes)
              (check "list-run 含全部 5 项"
                     (and (= 5 (length items)) (null rest))
                     (format nil "得到 ~a 项，rest ~a" (length items) rest)))
            ;; 4. LaTeX 导出：一层外层 enumerate 里嵌一层子 enumerate。
            (let ((tex (probe-call nil "EIKON-LATEX-BLOCKS" nodes nil)))
              (check "导出一层外层 enumerate 和一层子 enumerate"
                     (and (= 2 (count-occurrences "\\begin{enumerate}" tex))
                          (= 2 (count-occurrences "\\end{enumerate}" tex)))
                     tex)
              (check "子列表嵌在第 1 项内"
                     (not (null (search (format nil "\\item one~%\\begin{enumerate}") tex)))
                     tex)
              (check "外层第 2 项跟在子列表后"
                     (not (null (search (format nil "\\end{enumerate}~%~%\\item two") tex)))
                     tex))))
      (error (condition)
        (format t "~&@@@ 探测异常：~a~%" condition)
        (finish-output)
        (incf failures))))
  (format t "~&@@@ 汇总：~a 项检查，~a 项失败~%" checks failures)
  (finish-output)
  (sb-ext:exit :code (if (zerop failures) 0 1)))
