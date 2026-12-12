;;; check-object-hit-test.lisp --- FM1.7.3：对象命中走 cursor/gap，盒只给几何。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-object-hit-test.lisp
;;;
;;; 断言：
;;;   1. 顶层行内公式：点击命中对象，caret 与 `DOCUMENT-SURFACE-GAP-AT-PANE-PIXEL`
;;;      给出的缝隙是同一个；`DOCUMENT-SURFACE-OBJECT-HIT` 返回同一个对象。
;;;   2. 块里的 display 公式（不在顶层 content line 上）：gap 命中给块的位置，
;;;      对象命中退回盒几何，但落点仍是对象的 canonical 缝隙 `(path, 0)`。
;;;   3. 点公式旁边的文字：caret 是文本缝隙，不是对象路径。
;;;   4. 从文字拖到公式：选区覆盖整个对象（起点/终点都是对象的缝隙）。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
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
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun frame-pane (frame)
  (eikonal.editor.base::document-editor-editor-pane frame))

(defun wait-session (frame)
  (wait-until (lambda ()
                (let ((pane (frame-pane frame)))
                  (and pane (eikonal.editor.surface:document-surface-session pane))))))

(defun close-frame (frame)
  (ignore-errors (eikonal.clim:frame-exit frame))
  (sleep 0.2))

(defun make-formula (style)
  "返回 (values 文档节点 公式对象)；公式对象才是 document-object-path 能找的东西。"
  (let ((formula (eikonal.math:make-math-formula (eikonal.math:seq #\x #\= 1)
                                                :style style)))
    (values (eikonal.document:make-inline-object formula) formula)))

(defun root-inline-document (formula)
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "before ")
                formula
                (eikonal.document:make-text-run " after"))))

(defun block-display-document (formula)
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "before ")
                (eikonal.document:make-block
                 :paragraph
                 (list (eikonal.document:make-text-run "see ")
                       formula
                       (eikonal.document:make-text-run " end")))
                (eikonal.document:make-text-run "after"))))

(defun call-with-prepared (document thunk)
  "打开 frame、强制排版，再对 (PANE LAYOUT) 调 THUNK；总是关 frame。"
  (let* ((session (eikonal.base:make-document-session document :backend :tree))
         (frame (eikonal.editor.surface:open-document-session
                 session :title "object hit")))
    (unless (wait-session frame)
      (close-frame frame)
      (return-from call-with-prepared nil))
    (unwind-protect
         (let ((pane (frame-pane frame)))
           (ignore-errors (eikonal.editor.surface:focus-frame-on frame :editor))
           (eikonal.editor.surface:document-surface-refresh pane)
           (funcall thunk pane
                    (eikonal.editor.surface:document-surface-layout pane)))
      (close-frame frame))))

(defmacro with-prepared ((pane layout) document &body body)
  `(call-with-prepared ,document (lambda (,pane ,layout) ,@body)))

(defun object-pane-point (pane layout object)
  "对象盒中心 → (values X Y CONTENT-Y LAYOUT-X)。"
  (multiple-value-bind (box layout-x content-y)
      (eikonal.editor.surface:document-surface-object-box-by-object layout object)
    (when box
      (let* ((layout-x (+ layout-x (/ (eikonal.typesetting:box-width box) 2)))
             (content-y (+ content-y (/ (eikonal.typesetting:box-height box) 2))))
        (values (eikonal.editor.surface:document-surface-layout-x->pane-x layout-x pane)
                (eikonal.editor.surface:document-surface-content-y->pane-y content-y 0)
                content-y
                layout-x)))))

(defun caret-path (pane)
  (eikonal.document:document-position-path
   (eikonal.editor.surface:document-surface-caret pane)))

(defun caret-offset (pane)
  (eikonal.document:document-position-offset
   (eikonal.editor.surface:document-surface-caret pane)))

(defun same-gap (document a b)
  (and a b (not (null (eikonal.document:position= a b)))))

;;; ---------------------------------------------------------------------------
;;; 1. 顶层行内公式：gap 命中就是对象命中
;;; ---------------------------------------------------------------------------

(defun test-root-inline ()
  (multiple-value-bind (node formula) (make-formula :inline)
    (with-prepared (pane layout) (root-inline-document node)
      (check "行内公式 frame/session/版面就绪" (and pane layout))
      (when (and pane layout)
        (let* ((document (eikonal.base:session-document
                          (eikonal.editor.surface:document-surface-session pane)))
               (object-path (eikonal.document:document-object-path document formula))
               (expected (eikonal.document:make-document-position-path object-path 0)))
          (multiple-value-bind (x y content-y layout-x)
              (object-pane-point pane layout formula)
            (let ((position (eikonal.editor.surface:document-surface-position-at-pixel-position
                             document layout layout-x content-y pane)))
              (check "gap 命中落在公式的 canonical 缝隙"
                     (same-gap document position expected)
                     (format nil "hit=~a expected=~a" position expected)))
            (multiple-value-bind (hit-object hit-box hit-index hit-path hit-position)
                (eikonal.editor.surface:document-surface-object-hit
                 pane layout document x content-y layout-x)
              (declare (ignore hit-box hit-index hit-path))
              (check "object-hit 返回同一个公式对象"
                     (eq hit-object formula))
              (check "object-hit 的位置就是 gap 命中的位置"
                     (same-gap document hit-position
                               (eikonal.editor.surface:document-surface-position-at-pixel-position
                                document layout layout-x content-y pane))))
            (eikonal.editor.surface:document-surface-click pane x y)
            (check "点击行内公式后 caret 在对象缝隙"
                   (same-gap document
                             (eikonal.editor.surface:document-surface-caret pane)
                             expected)
                   (format nil "caret=~a"
                           (eikonal.editor.surface:document-surface-caret pane)))))))))

;;; ---------------------------------------------------------------------------
;;; 2. 块里的 display 公式：gap 给块位置，盒几何兜住对象
;;; ---------------------------------------------------------------------------

(defun test-block-display ()
  (multiple-value-bind (node formula) (make-formula :display)
    (with-prepared (pane layout) (block-display-document node)
      (check "块内 display 公式 frame/session/版面就绪" (and pane layout))
      (when (and pane layout)
        (let* ((document (eikonal.base:session-document
                          (eikonal.editor.surface:document-surface-session pane)))
               (object-path (eikonal.document:document-object-path document formula))
               (expected (eikonal.document:make-document-position-path object-path 0)))
          (multiple-value-bind (x y content-y layout-x)
              (object-pane-point pane layout formula)
            (let ((gap (eikonal.editor.surface:document-surface-position-at-pixel-position
                        document layout layout-x content-y pane)))
              (check "块内公式的 gap 命中也是对象缝隙"
                     (same-gap document gap expected)
                     (format nil "gap=~a object=~a" gap expected)))
            (multiple-value-bind (hit-object hit-box hit-index hit-path hit-position)
                (eikonal.editor.surface:document-surface-object-hit
                 pane layout document x content-y layout-x)
              (declare (ignore hit-box hit-index))
              (check "object-hit 用盒几何找到块内公式"
                     (and (eq hit-object formula)
                          (equalp hit-path object-path)
                          (same-gap document hit-position expected))
                     (format nil "object=~a path=~a" hit-object hit-path)))
            (eikonal.editor.surface:document-surface-click pane x y)
            (check "点击块内公式后 caret 在对象缝隙"
                   (same-gap document
                             (eikonal.editor.surface:document-surface-caret pane)
                             expected)
                   (format nil "caret=~a expected=~a"
                           (eikonal.editor.surface:document-surface-caret pane)
                           expected))))))))

;;; ---------------------------------------------------------------------------
;;; 3. 点公式旁边的文字：文本 caret，不是对象
;;; ---------------------------------------------------------------------------

(defun test-text-click ()
  (multiple-value-bind (node formula) (make-formula :display)
    (with-prepared (pane layout) (block-display-document node)
      (when (and pane layout)
        (let* ((position (eikonal.document:make-document-position-path
                          (vector 1 0) 2))
               (index (eikonal.document:document-position-index position))
               (offset (eikonal.document:document-position-offset position)))
          (multiple-value-bind (x y ascent)
              (eikonal.editor.surface:document-surface-caret-pixels
               pane layout index offset nil position)
            (declare (ignore ascent))
            (eikonal.editor.surface:document-surface-click
             pane x
             (eikonal.editor.surface:document-surface-content-y->pane-y y 0))
            (check "点公式旁文字落在文本路径"
                   (and (equalp (caret-path pane) (vector 1 0))
                        (= (caret-offset pane) 2))
                   (format nil "caret=~a offset=~d"
                           (caret-path pane) (caret-offset pane)))))))))

;;; ---------------------------------------------------------------------------
;;; 4. 从文字拖到公式：选区覆盖整个对象
;;; ---------------------------------------------------------------------------

(defun test-drag-over-object ()
  (multiple-value-bind (node formula) (make-formula :display)
    (with-prepared (pane layout) (block-display-document node)
      (when (and pane layout)
        (let* ((document (eikonal.base:session-document
                          (eikonal.editor.surface:document-surface-session pane)))
               (object-path (eikonal.document:document-object-path document formula))
               (anchor (eikonal.document:make-document-position-path (vector 1 0) 0)))
          (eikonal.editor.surface:document-surface-goto-position pane anchor)
          (setf (eikonal.editor.surface:document-surface-drag-anchor pane) anchor)
          (multiple-value-bind (x y content-y layout-x)
              (object-pane-point pane layout formula)
            (declare (ignore content-y layout-x))
            (eikonal.editor.surface:document-surface-drag-to pane x y))
          (let* ((selection (eikonal.editor.surface:document-surface-selection pane))
                 (start (and selection
                             (eikonal.document:document-range-start selection)))
                 (end (and selection
                           (eikonal.document:document-range-end selection)))
                 (expected-end
                   (eikonal.document:make-document-position-path
                    (eikonal.editor.surface:%document-path-after-node object-path) 0)))
            (check "拖过块内公式选中整个对象"
                   (and (same-gap document start anchor)
                        (same-gap document end expected-end)
                        (eikonal.document:position<=
                         start (eikonal.document:make-document-position-path
                                object-path 0))
                        (eikonal.document:position<=
                         (eikonal.document:make-document-position-path
                          object-path 0)
                         end))
                   (format nil "start=~a end=~a" start end))))))))

(test-root-inline)
(test-block-display)
(test-text-click)
(test-drag-over-object)

(format t "~&@@@ OBJECT-HIT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ OBJECT-HIT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ OBJECT-HIT-FAILED~%") (uiop:quit 1)))
