;;; 审计：T5a 只读 typeset surface。
;;;
;;; 开关打开、session 只读时，版面必须是 eikonal.typesetting:layout；文本点击、
;;; 链接命中、滚动不重排、缓存命中都要工作；开关关闭仍走旧 document-layout。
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
       (eikonal.editor.base:*document-surface-typeset-p* t)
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

         ;; 几何差：同一节点位置的新/旧 caret 像素，打印并记录。
         (let* ((old (eikonal.editor.base:layout-document
                      document pane
                      :x eikonal.editor.base::+document-surface-inset+
                      :y 0
                      :width (or (eikonal.editor.base::document-surface-wrap-width
                                  pane)
                                 800))))
           (multiple-value-bind (nx ny na nd)
               (eikonal.editor.base::document-surface-caret-pixels
                pane layout 1 0)
             (multiple-value-bind (ox oy oa od)
                 (eikonal.editor.base:document-layout-position-pixels
                  old 1 0 pane)
               (format t "@@@ GEOM caret-new=(~a,~a,~a,~a) old=(~a,~a,~a,~a)~%"
                       nx ny na nd ox oy oa od)
               (check "typeset caret 与旧实现纵向差 <= 1px"
                      (and ny oy (<= (abs (- ny oy)) 1.0))
                      (format nil "new-y=~a old-y=~a" ny oy))
               (check "typeset caret x 差 <= 1px"
                      (and nx ox (<= (abs (- nx ox)) 1.0))
                      (format nil "new-x=~a old-x=~a" nx ox)))))
         ;; 滚动只改 origin，不重排。
         (eikonal.editor.base:document-surface-scroll-to pane 40)
         (check "滚动后 layout 对象不变"
                (eq layout (eikonal.editor.base:document-surface-layout pane)))
         ;; 开关关闭，旧路径还在。
         (let ((eikonal.editor.base:*document-surface-typeset-p* nil))
           (eikonal.editor.base:document-surface-invalidate-layout pane)
           (check "开关关闭回到旧 document-layout"
                  (not (eikonal.typesetting:layout-p
                        (eikonal.editor.base:document-surface-layout pane))))))
    (close-frame frame)
    (sleep 0.3)))



;;; 可编辑 surface：默认开关打开时也走 typeset，编辑语义仍由 session-edit 负责。
(let* ((document (eikonal.document:make-text-document "abc"))
       (session (eikonal.base:make-document-session
                 document :mode audit-typeset-editable-mode :backend :tree))
       (eikonal.editor.base:*document-surface-typeset-p* t)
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
       (eikonal.editor.base:*document-surface-typeset-p* t)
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


;;; document-window：同一开关下只读窗口也走 typeset。
(let* ((document
         (eikonal.document:make-simple-document
          :nodes (list (eikonal.document:make-text-run
                        "hello "
                        :attributes (list :link "window-target"))
                       (eikonal.document:make-text-run "world"))))
       (frame (progn
                (setf eikonal.editor.base:*document-surface-typeset-p* t)
                (eikonal.editor.base::open-document-window document))))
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
    (setf eikonal.editor.base:*document-surface-typeset-p* nil)
    (sleep 0.3)))

(unless (report-audit :label "typeset surface 检查") (uiop:quit 1))
(format t "@@@ TYPESETTING-SURFACE-OK~%")
(finish-output)
