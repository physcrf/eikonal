;;; 审计：T5a 只读 typeset surface。
;;;
;;; surface 只走 eikonal.typesetting:layout；文本点击、链接命中、滚动不重排、
;;; 缓存命中都要工作。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-typeset-surface.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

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

(unless (report-audit :label "typeset surface 检查") (uiop:quit 1))
(format t "@@@ TYPESETTING-SURFACE-OK~%")
(finish-output)
