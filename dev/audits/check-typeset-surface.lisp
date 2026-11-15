;;; 审计：T5a 只读 typeset surface。
;;;
;;; surface 只走 eikonal.typesetting:layout；文本点击、链接命中、滚动不重排、
;;; 缓存命中都要工作。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-typeset-surface.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  ;; 软换行边界那几条要用 raster 画布量光标格（不接窗口）。
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defun p (index &optional (offset 0))
  (eikonal.document:make-document-position index offset))

(eikonal.base:define-mode audit-typeset-read-only-mode
    (:description "Audit typeset read only" :lighter "TR")
  nil)

(defmethod eikonal.base:mode-document-capabilities
    ((mode audit-typeset-read-only-mode))
  (declare (ignore mode))
  '(:document.read-only :selection :copy))

(defmethod eikonal.base:mode-document-editable-p
    ((mode audit-typeset-read-only-mode))
  (declare (ignore mode))
  nil)


;;; 一个最小的行内对象，用来验 typeset 对象命中。
(defclass audit-typeset-object () ())

(defmethod eikonal.editor.base:inline-object-p ((object audit-typeset-object))
  (declare (ignore object))
  t)

(defmethod eikonal.editor.base:inline-object-metrics
    ((object audit-typeset-object) stream)
  (declare (ignore object stream))
  (values 12.0 8.0 2.0))

(defmethod eikonal.editor.base:draw-inline-object
    ((object audit-typeset-object) stream x baseline ascent)
  (declare (ignore object stream x baseline ascent))
  nil)

(eikonal.base:define-mode audit-typeset-editable-mode
    (:description "Audit typeset editable" :lighter "TE")
  nil)

(defun close-frame (frame)
  (ignore-errors (eikonal.clim:frame-exit frame)))

(defun wait-for-surface (frame)
  (wait-until
   (lambda ()
     (let ((pane (eikonal.editor.base:document-surface-pane-of-frame frame)))
       (and pane
            (plusp (eikonal.editor.base:document-surface-content-height pane)))))
   :seconds 15)
  (eikonal.editor.base:document-surface-pane-of-frame frame))

(defun surface-y (pane layout-y)
  (+ layout-y
     (- eikonal.editor.base::+document-surface-inset+
        (eikonal.base:view-state-scroll
         (eikonal.base:session-view-state
          (eikonal.editor.base:document-surface-session pane))))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (eikonal.document:make-text-run
                        "hello "
                        :attributes (list :link "audit-target"))
                       (eikonal.document:make-text-run "world"))))
       (session (eikonal.base:make-document-session
                 document :mode audit-typeset-read-only-mode :backend :tree))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (layout (eikonal.editor.base:document-surface-layout pane)))
         (check "只读 surface 在开关打开时用 typeset layout"
                (eikonal.typesetting:layout-p layout))
         (check "同一 revision 连续取 layout 复用对象"
                (eq layout (eikonal.editor.base:document-surface-layout pane)))
         (let* ((line (aref (eikonal.typesetting:layout-lines layout) 0))
                (boxes (remove-if-not #'eikonal.typesetting:text-box-p
                                      (eikonal.typesetting:line-box-boxes line)))
                (link-box (first boxes))
                (plain-box (car (last boxes)))
                (y (surface-y pane (+ (eikonal.typesetting:line-box-y line) 4)))
                (link-x (+ eikonal.editor.base::+document-surface-inset+
                           (eikonal.typesetting:box-x link-box) 2))
                (plain-x (+ eikonal.editor.base::+document-surface-inset+
                            (eikonal.typesetting:box-x plain-box) 2)))
           (check "typeset 文本盒可被链接命中"
                  (string= "audit-target"
                           (eikonal.editor.base:document-surface-link-at
                            pane link-x y))
                  (format nil "x=~a y=~a" link-x y))
           (eikonal.editor.base:document-surface-click pane plain-x y)
           (let ((caret (eikonal.editor.base:document-surface-caret pane)))
             (check "只读文本点击落到节点 1"
                    (= 1 (eikonal.document:document-position-index caret)))))

         ;; caret 几何：同一节点里 x 随 offset 递增，y 与行高一致。
         (multiple-value-bind (x0 y0 a0 d0)
             (eikonal.editor.base::document-surface-caret-pixels pane layout 1 0)
           (multiple-value-bind (x1 y1)
               (eikonal.editor.base::document-surface-caret-pixels pane layout 1 1)
             (check "caret 有像素位置与行高"
                    (and x0 y0 (plusp a0) (>= d0 0))
                    (format nil "x=~a y=~a ascent=~a descent=~a" x0 y0 a0 d0))
             (check "同一节点 x 随 offset 递增、y 不变"
                    (and x0 x1 (< x0 x1) (= y0 y1))
                    (format nil "x0=~a x1=~a y0=~a y1=~a" x0 x1 y0 y1))))
         ;; 行尾空格：断行时它被裁掉（行宽不算它），但光标必须往右走一格。
         ;; 少了这一条，行尾敲空格光标不动、要等下一个字才「跳」过去（用户 2026-11-02 报）。
         (flet ((end-x (text)
                  (let* ((document (eikonal.document:make-text-document text))
                         (typeset (eikonal.typesetting:typeset-document
                                   document
                                   (eikonal.editor.base::document-surface-typeset-metrics
                                    pane)
                                   :width 380)))
                    (nth-value 0
                               (eikonal.typesetting:layout-caret
                                typeset
                                (eikonal.document:make-document-position
                                 0 (length text)))))))
           (check "行尾空格之后光标往右走一格"
                  (< (end-x "abc") (end-x "abc "))
                  (format nil "x: ~a -> ~a" (end-x "abc") (end-x "abc ")))
           (check "行尾两个空格就多走两格"
                  (< (end-x "abc ") (end-x "abc  "))
                  (format nil "x: ~a -> ~a" (end-x "abc ") (end-x "abc  "))))
         ;; 滚动只改 origin，不重排。
         (eikonal.editor.base:document-surface-scroll-to pane 40)
         (check "滚动后 layout 对象不变"
                (eq layout (eikonal.editor.base:document-surface-layout pane)))
         ;; T5b 的旧回退已删：invalidate 后仍是 typeset layout。
         (eikonal.editor.base:document-surface-invalidate-layout pane)
         (check "invalidate 后仍用 typeset layout"
                (eikonal.typesetting:layout-p
                 (eikonal.editor.base:document-surface-layout pane))))
    (close-frame frame)
    (sleep 0.3)))



;;; 可编辑 surface：默认开关打开时也走 typeset，编辑语义仍由 session-edit 负责。
(let* ((document (eikonal.document:make-text-document "abc"))
       (session (eikonal.base:make-document-session
                 document :mode audit-typeset-editable-mode :backend :tree))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (layout (eikonal.editor.base:document-surface-layout pane))
              (line (and layout
                         (aref (eikonal.typesetting:layout-lines layout) 0)))
              (box (and line
                        (find-if #'eikonal.typesetting:text-box-p
                                 (eikonal.typesetting:line-box-boxes line)))))
         (check "可编辑 surface 也走 typeset"
                (and layout (eikonal.typesetting:layout-p layout)))
         (eikonal.editor.base:document-surface-click
          pane
          (+ eikonal.editor.base::+document-surface-inset+
             (eikonal.typesetting:box-x box) 5)
          (surface-y pane (+ (eikonal.typesetting:line-box-y line) 4)))
         (check "可编辑 surface 点击设置 caret"
                (eikonal.document:document-position-index
                 (eikonal.editor.base:document-surface-caret pane)))
         (eikonal.base:session-edit
          session :insert-text
          :range (eikonal.document:make-document-range (p 0 1) (p 0 1))
          :nodes "X")
         (check "编辑后正文写入 document"
                (string= "aXbc"
                         (eikonal.document:document-plain-text document)))
         (check "编辑后仍用 typeset layout"
                (eikonal.typesetting:layout-p
                 (eikonal.editor.base:document-surface-layout pane))))
    (close-frame frame)
    (sleep 0.3)))

;;; typeset 行内对象命中：对象盒 -> node-index -> 点击选中。
(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (eikonal.document:make-text-run "a")
                       (eikonal.document:make-inline-object
                        (make-instance 'audit-typeset-object))
                       (eikonal.document:make-text-run "b"))))
       (session (eikonal.base:make-document-session
                 document :mode audit-typeset-read-only-mode :backend :tree))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (layout (eikonal.editor.base:document-surface-layout pane))
              (line (aref (eikonal.typesetting:layout-lines layout) 0))
              (object-box (find-if (lambda (box)
                                     (typep box 'eikonal.editor.base:typeset-object-box))
                                   (eikonal.typesetting:line-box-boxes line)))
              (x (+ eikonal.editor.base::+document-surface-inset+
                    (eikonal.typesetting:box-x object-box) 2))
              (y (+ (eikonal.typesetting:line-box-y line) 4))
              (click-y (surface-y pane y)))
         (multiple-value-bind (box object index)
             (eikonal.editor.base:document-surface-object-box-at-pixel
              layout x y document)
           (declare (ignore box object))
           (check "typeset 对象命中回 node-index 1" (= 1 index)))
         (eikonal.editor.base:document-surface-click pane x click-y)
         (check "typeset 对象点击选中对象节点"
                (= 1 (eikonal.document:document-position-index
                      (eikonal.editor.base:document-surface-caret pane)))))
    (close-frame frame)
    (sleep 0.3)))


;;; document-window：只读窗口也走 typeset。
(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (eikonal.document:make-text-run
                        "hello "
                        :attributes (list :link "window-target"))
                       (eikonal.document:make-text-run "world"))))
       (frame (eikonal.editor.base::open-document-window document)))
  (unwind-protect
       (progn
         (wait-until
          (lambda ()
            (let ((pane (eikonal.editor.base::document-window-document-pane frame)))
              (and pane
                   (plusp (eikonal.editor.base::document-window-pane-content-height
                           pane)))))
          :seconds 15)
         (let* ((pane (eikonal.editor.base::document-window-document-pane frame))
                (layout (eikonal.editor.base::document-window-pane-typeset-layout
                         pane))
                (line (and layout
                           (aref (eikonal.typesetting:layout-lines layout) 0)))
                (box (and line
                          (find-if #'eikonal.typesetting:text-box-p
                                   (eikonal.typesetting:line-box-boxes line)))))
           (check "document-window 在开关打开时用 typeset layout"
                  (and layout (eikonal.typesetting:layout-p layout)))
           (check "document-window 的 typeset 文本链接可命中"
                  (and box
                       (string= "window-target"
                                (eikonal.editor.base::document-window-link-at
                                 pane
                                 (+ eikonal.editor.base::+document-window-inset+
                                    (eikonal.typesetting:box-x box) 2)
                                 (+ eikonal.editor.base::+document-window-inset+
                                    (eikonal.typesetting:line-box-y line) 4)))))))
    (close-frame frame)
    (sleep 0.3)))

;;; surface 的断行/对齐开关。
(let* ((document (eikonal.document:make-text-document
                  "aaaa bb ccccccc d eeeeeeeee ff ggg hhhhhhhh ii jjjjj kkkk lll mmmmmm"))
       (session (eikonal.base:make-document-session
                 document :mode audit-typeset-editable-mode :backend :tree))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let ((pane (wait-for-surface frame)))
         (let* ((eikonal.editor.base:*document-surface-line-break* :optimal)
                (eikonal.editor.base:*document-surface-justify-p* t)
                (layout (eikonal.editor.base:document-surface-layout pane))
                (lines (eikonal.typesetting:layout-lines layout))
                (width (or (eikonal.editor.base::document-surface-wrap-width pane)
                           800)))
           ;; 两端对齐只对**有空白**的行成立：单个长词的行没有可拉开的间隙，
           ;; 引擎（正确地）保持自然宽，不再除零。
           (flet ((whitespace-box-p (box)
                    (let ((string (ignore-errors
                                    (eikonal.typesetting:text-box-string box))))
                      (and string
                           (plusp (length string))
                           (every (lambda (char)
                                    (member char '(#\Space #\Tab)))
                                  string)))))
             (check "surface 支持 :optimal + 两端对齐"
                    (and (plusp (length lines))
                         (loop for index below (1- (length lines))
                               for line = (aref lines index)
                               for boxes = (eikonal.typesetting:line-box-boxes line)
                               for justified-p = (some #'whitespace-box-p boxes)
                               always
                               (if justified-p
                                   (< (abs (- (loop for box in boxes
                                                    maximize
                                                    (+ (eikonal.typesetting:box-x box)
                                                       (eikonal.typesetting:box-width box)))
                                              width))
                                      1.0)
                                   t)))))))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 软换行边界：光标块不反白下一行的字，下方向键能走下去
;;; ---------------------------------------------------------------------------
;;;
;;; 一行刚好排到「…就能看到」、句号落到下一行的行首时，光标停在「到」后面（=行尾）：
;;;   * 光标块的**格**取的是右边那个盒，也就是下一行的「。」—— 方块光标于是在行尾显示
;;;     出下一行开头的句号（用户 2026-11-04 报）；
;;;   * 下方向键：目标行只有那一个句号，按 X 定位又落回同一个位置，于是「按了不动」。
;;;   * 一个 offset 有两个显示位置（上一行行尾 / 下一行行首）：左右键要在两站之间走，
;;;     否则从行尾按右会直接落到下一行末尾，把句号跳过去（同一天用户又报）。
(let* ((text "再补齐一层，重启后就能看到好")
       (document (eikonal.document:make-text-document text)))
  (eikonal.clim.extensions:with-output-to-drawing-stream
      (stream :raster :pattern :width 400 :height 400)
    (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
           (pane (make-instance 'eikonal.editor.base::document-surface-pane
                                :width 264 :height 400)))
      (eikonal.clim:resize-sheet pane 264 400)
      (setf (eikonal.editor.base:document-surface-session pane)
            (eikonal.editor.base::make-read-only-session document)
            (slot-value pane 'eikonal.editor.base::typeset-metrics) metrics)
      (let* ((layout (eikonal.editor.base:document-surface-layout pane))
             (lines (eikonal.typesetting:layout-lines layout))
             (last-line (aref lines (1- (length lines))))
             (boundary (- (length text) (length (eikonal.editor.base::chat-presentation-line-text
                                                 last-line)))))
        (check "软换行：最后一行只剩一个字（这一版的排版前提）"
               (= 1 (length (string-trim '(#\Space)
                                         (eikonal.editor.base::chat-presentation-line-text
                                          last-line))))
               (format nil "最后一行 ~s，边界 offset ~a"
                       (eikonal.editor.base::chat-presentation-line-text last-line)
                       boundary))
        (multiple-value-bind (cell-width character)
            (eikonal.editor.base::document-surface-caret-cell layout 0 boundary)
          (check "软换行边界上光标块不反白下一行的字"
                 (and (null cell-width) (null character))
                 (format nil "格宽 ~s 字 ~s" cell-width character)))
        (multiple-value-bind (cell-width character)
            (eikonal.editor.base::document-surface-caret-cell layout 0 (1- boundary))
          (check "行内位置照旧反白光标下那个字"
                 (and (plusp (or cell-width 0)) character)
                 (format nil "格宽 ~s 字 ~s" cell-width character)))
        (multiple-value-bind (x y ascent descent boundary-p)
            (eikonal.typesetting:layout-caret
             layout (eikonal.document:make-document-position 0 boundary)
             :prefer-next-line t)
          (declare (ignore ascent descent))
          (check "边界选下一行：x 回到行首、y 是最后一行"
                 (and boundary-p
                      (= x 0)
                      (= y (eikonal.typesetting:line-box-y last-line)))
                 (format nil "x ~s y ~s 边界 ~s" x y boundary-p)))
        (multiple-value-bind (cell-width character)
            (eikonal.editor.base::document-surface-caret-cell
             layout 0 boundary t)
          (check "边界选下一行：方块反白的是最后一个字本身"
                 (and (plusp (or cell-width 0))
                      (char= character #\好))
                 (format nil "格宽 ~s 字 ~s" cell-width character)))
        (eikonal.editor.base:document-surface-set-caret
         pane (eikonal.document:make-document-position 0 boundary))
        (ignore-errors (eikonal.editor.base:document-surface-move-caret
                        pane :down))
        (let ((after (eikonal.editor.base:document-surface-caret pane)))
          (check "软换行行尾按向下：落到下一行行首（offset 不变，换一侧）"
                 (and (= boundary
                         (eikonal.document:document-position-offset after))
                      (eq (eikonal.editor.base::document-surface-caret-affinity pane)
                          :next))
                 (format nil "offset ~a → ~a，一侧 ~s"
                         boundary
                         (eikonal.document:document-position-offset after)
                         (eikonal.editor.base::document-surface-caret-affinity pane))))
        ;; 边界两侧：同一个 offset 先换到下一行行首、再按一次才跨过句号；左键对称
        ;; （用户 2026-11-04 报「在句尾按右键无反应，再按一次直接越过」）。
        (labels ((caret-offset ()
                   (eikonal.document:document-position-offset
                    (eikonal.editor.base:document-surface-caret pane)))
                 (caret-affinity ()
                   (eikonal.editor.base::document-surface-caret-affinity pane))
                 (press (direction)
                   (ignore-errors
                    (eikonal.editor.base:document-surface-move-caret pane direction))))
          (eikonal.editor.base:document-surface-set-caret
           pane (eikonal.document:make-document-position 0 boundary))
          (press :right)
          (check "边界按右：先到下一行行首，offset 不变"
                 (and (= (caret-offset) boundary) (eq (caret-affinity) :next))
                 (format nil "offset ~a，一侧 ~s" (caret-offset) (caret-affinity)))
          (press :right)
          (check "边界按右第二次：才跨过最后一个字"
                 (= (caret-offset) (1+ boundary))
                 (format nil "offset ~a" (caret-offset)))
          (press :left)
          (check "最后一个字后按左：回到下一行行首"
                 (and (= (caret-offset) boundary) (eq (caret-affinity) :next))
                 (format nil "offset ~a，一侧 ~s" (caret-offset) (caret-affinity)))
          (press :left)
          (check "再按左：回到上一行行尾"
                 (and (= (caret-offset) boundary) (null (caret-affinity)))
                 (format nil "offset ~a，一侧 ~s" (caret-offset) (caret-affinity)))
          (eikonal.editor.base:document-surface-set-caret
           pane (eikonal.document:make-document-position 0 (1- boundary)))
          (press :down)
          (check "上一行按下：也落到下一行行首（不是跳过最后一个字）"
                 (and (= (caret-offset) boundary) (eq (caret-affinity) :next))
                 (format nil "offset ~a，一侧 ~s" (caret-offset) (caret-affinity)))
          (press :up)
          (check "下一行行首按上：回到上一行同一列"
                 (= (caret-offset) 0)
                 (format nil "offset ~a" (caret-offset))))))))

;;; ---------------------------------------------------------------------------
;;; 2026-11-16 回归：空行必须占一行，空行上的光标不能画到上一行。
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-text-buffer-from-string
                (format nil "a~%~%b~%")))
       (layout nil)
       (metrics nil))
  (eikonal.clim.extensions:with-output-to-drawing-stream
      (stream :raster :pattern :width 320 :height 200)
    (setf metrics (eikonal.editor.base:make-clim-metrics stream))
    (let ((eikonal.editor.base::*document-surface-style-stream* stream))
      (setf layout
            (eikonal.typesetting:typeset-document
             buffer metrics :width 300
             :style-context #'eikonal.editor.base::document-surface-style-context))))
  (let ((lines (eikonal.typesetting:layout-lines layout)))
    (check "a / 空行 / b / 末尾空行 = 4 行"
           (= 4 (length lines))
           (format nil "~d" (length lines)))
    (check "第二行是空行（没有盒）"
           (null (eikonal.typesetting:line-box-boxes (aref lines 1)))
           (format nil "~s"
                   (eikonal.typesetting:line-box-boxes (aref lines 1))))
    (check "空行的 node-first 指向第二个 line-break（下标 2）"
           (= 2 (eikonal.typesetting:line-box-node-first (aref lines 1)))
           (format nil "~d"
                   (eikonal.typesetting:line-box-node-first (aref lines 1))))
    (multiple-value-bind (x y)
        (eikonal.typesetting:layout-caret
         layout (eikonal.document:make-document-position 2 0))
      (declare (ignore x))
      (check "空行上的光标 y 是空行，不是上一行"
             (= y (eikonal.typesetting::line-box-y (aref lines 1)))
             (format nil "caret-y=~a blank-y=~a"
                     y (eikonal.typesetting::line-box-y (aref lines 1)))))))

(unless (report-audit :label "typeset surface 检查") (uiop:quit 1))
(format t "@@@ TYPESETTING-SURFACE-OK~%")
(finish-output)
