;;; 对象演示：文档是 Lisp 对象（字符串 + 公式 + 富文本 + 换行）。公式由 (MATH ...)
;;; 直接排版成对象，富文本由 (MAKE-RICH-TEXT ...) 造，全部 present 到屏幕上——
;;; 没有标记文本，没有解析。
;;;
;;;   ./eikonal-repl-up.sh
;;;   ./repl-eval.sh eikonal-tools.lisp
;;;   ./repl-eval.sh demo-objects.lisp
;;;
;;; 演示内容：见 (DEMO-DOCUMENT BASE-SIZE)。富文本的样式由**系统字号**算出来
;;; （窗格当前字号），不写死数字，所以它跟正文、跟公式一起随系统字号缩放。
;;; 产物：../texmacs-math-demo.ppm（ppm-tools.py convert 转 PNG 看）。
;;;
;;; 注意：跟 demo-rich-text.lisp 一样，这里只往缓冲区**插入**，不删行/并行
;;; （删行绕过分析器的变更通知，重绘会叠着画）。要重跑就重开 frame——末尾的
;;; (DEMO) 会做。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.math" :silent t))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.rich-text" :silent t))

;; 把对象 API 的名字引进当前包，这样下面可以直接写 (MATH ...)/(MAKE-RICH-TEXT ...)。
(import '(eikonal.math:math eikonal.math:make-math-formula
          eikonal.rich-text:make-rich-text))

(defparameter *matrix-table*
  ;; 一段配平的表（<tformat> 包着 <table>），别再手数尖括号了。
  "<tformat|<cwith|1|-1|1|-1|cell-halign|c>|<table|<row|<cell|a>|<cell|b>>|<row|<cell|c>|<cell|d>>>>")

(defun demo-document (base-size)
  ;; 文档就是 Lisp 对象的序列：字符串、公式、(:line) 换行。
  ;; 没有标记文本，没有解析——公式在读到 (math ...) 的时候就排好版了。
  ;;
  ;; BASE-SIZE 是**系统字号**（文本窗格当前的字号，也就是 base:*font-size* 的现行值）。
  ;; 富文本的样式一律由它算出来，不写死数字——系统字号一改，富文本跟着改。不给
  ;; :TEXT-STYLE 的富文本本来就继承 stream 的样式，也在这条路上；公式同理（引擎拿
  ;; 窗格 text style 的 size 当缩放依据）。
  (let ((bold (eikonal.clim:make-text-style :fix :bold base-size))
        (big (eikonal.clim:make-text-style :fix :roman (round (* 1.4 base-size)))))
    (list
   "climacs-2: a document is Lisp objects, and they are presented"
   '(:line) ""
   '(:line) "Gaussian: "
   (math (= (big int (- infty) (+ infty) (^ e (- (^ x 2)))) (sqrt pi)))
   '(:line) ""
   '(:line) "quadratic: "
   (math (= x (frac (+ (- b) (sqrt (- (^ b 2) (list 4 a c)))) (list 2 a))))
   '(:line) ""
   '(:line) "Euler: " (math (= (+ (^ e (list i pi)) 1) 0))
   "  and  " (math (= (big sum (= n 1) infty (frac 1 (^ n 2))) (frac (^ pi 2) 6)))
   '(:line) ""
   '(:line) "functions: " (math (sin x)) ", " (math (cos x)) ", " (math (exp x))
   ", " (math (log x)) ", " (math (mod a b))
   '(:line) "a limit: "
   (math (= (lim (to x 0) (frac (sin x) x)) 1))
   '(:line) "inline: " (math (delim "(" (frac 1 2) ")"))
   " " (math (sqrt 2)) " " (math (= (+ alpha beta) gamma))
   '(:line) "relations and sets: "
   (math (<= x y)) ", " (math (in n bbb-N)) ", "
   (math forall) " " (math (>= n 0)) " , " (math rightarrow)
   (math (subset :A (cup :B :C)))
   '(:line) "a matrix and a determinant: "
   (math (= :A (matrix (row a b) (row c d))))
   " , " (math (= (delim "|" (matrix (row a b) (row c d)) "|") (- (* a d) (* b c))))
   '(:line) ""
   '(:line) "binomial: " (math (= (binom n k) (frac n (frac (* k (frac n k)) 1))))
   '(:line) "an integral with a limit: "
   (math (big int 0 1 (frac (list d x) (+ 1 (^ x 2)))))
   '(:line) ""
   '(:line) "colored: "
   (make-math-formula '(= (+ (^ x 2) (^ y 2)) (^ z 2)) :ink eikonal.clim:+red+)
   "  " (make-math-formula '(frac a b) :ink eikonal.clim:+dark-green+)
   '(:line) "rich text: "
   (make-rich-text "red " :ink eikonal.clim:+red+)
   (make-rich-text "bold " :text-style bold)
   (make-rich-text "big " :text-style big)
   (make-rich-text "underlined?" :ink eikonal.clim:+blue+)
   " and plain again"
   '(:line) "plain text, with no formula at all")))

(defun install-math-demo ()
  (on-frame-result
   (lambda ()
     (let* ((pane (find-text-pane))
            (view (eikonal.clim:stream-default-view pane))
            (eikonal.view (eikonal.editor.base:eikonal.view view))
            (buffer (eikonal.base:buffer
                     (eikonal.base:analyzer eikonal.view)))
            (cursor (eikonal.text.editing:point buffer))
            ;; 系统字号：本窗格当前用的字号。富文本的样式和公式的缩放都由它算，
            ;; 所以这两者都跟着系统字号走。
            (base (eikonal.clim:text-style-size
                   (eikonal.clim:medium-text-style pane))))
       (when (plusp (eikonal.cluffer:item-count (eikonal.cluffer:find-line buffer 0)))
         (error "演示要求空缓冲区；请先重开 frame（脚本末尾的 DEMO 会做）"))
       ;; 公式按窗格自己的字号画：formula-scale-for-stream 拿 text style 的
       ;; size 当 10pt 设计尺寸的缩放（引擎的 em 是 655360sp）。
       (eikonal.editor.base:insert-document buffer (demo-document base))
       (list :lines (eikonal.cluffer:line-count buffer)
             :formulas (loop for line from 0 below (eikonal.cluffer:line-count buffer)
                             sum (count-if-not
                                  #'characterp
                                  (eikonal.cluffer:items
                                   (eikonal.cluffer:find-line buffer line)))))))))

(defun demo-geometry ()
  (on-frame-result
   (lambda ()
     (let* ((pane (find-text-pane))
            (view (eikonal.clim:stream-default-view pane))
            (record (eikonal.editor.base:output-history view))
            (stream (eikonal.editor.base:view-stream view)))
       (list
        :wrap-width (eikonal.editor.base:view-wrap-width view)
        :line-heights
        (loop for n from 0 below (eikonal.cluffer:line-count
                                  (eikonal.base:buffer
                                   (eikonal.base:analyzer
                                    (eikonal.editor.base:eikonal.view view))))
              collect (round (eikonal.editor.base:view-line-height view n)))
        :segment-kinds
        (loop for n from 0 below 9
              collect (mapcar #'eikonal.editor.fundamental-view::segment-kind
                              (eikonal.editor.fundamental-view::line-layout-segments
                               (eikonal.editor.fundamental-view::line-layout-for
                                record stream n
                                (eikonal.editor.fundamental-view::contents-of-line
                                 record n))))))))))

(defun demo (&optional (ppm #p"/home/crf/.quicklisp/local-projects/eikonal/dev/texmacs-math-demo.ppm"))
  ;; 重开一个 frame：干净的 scratch 缓冲区（也是停掉上一个窗口的机会）。
  (when (and (boundp '*frame*) *frame*)
    (stop-eikonal))
  (start-eikonal)
  (format t "~&@@@ 铺内容 = ~s~%" (install-math-demo))
  (push-key #\l eikonal.clim:+control-key+)
  (sleep 3)
  (format t "~&@@@ 几何 = ~s~%" (demo-geometry))
  (format t "~&@@@ 快照 = ~a~%"
          (on-frame-result (lambda () (snapshot-frame ppm))))
  *frame*)

(demo)
