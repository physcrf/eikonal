;;; 审计：可复用的 document surface（roadmap Phase B）。
;;;
;;; 回答五组问题：
;;;   1. 窗格接 document-session，不再是直接接缓冲区；
;;;   2. 可编辑 session 的命令走 SESSION-EDIT（buffer 与 tree backend）；
;;;   3. 只读 session 不能写，且 frame 用只读命令表（没有编辑键）；
;;;   4. 对象命中先走 SESSION-OBJECT-AT：有 :OBJECT.EDIT 进对象编辑器，否则只选中；
;;;   5. 布局缓存、滚动、mark/选区/复制在 surface 上都成立。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-document-surface.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  ;; 树文档 IME 那一节要一棵真的 `.md` 树（块/代码块/表格），所以带 markdown 包。
  (ql:quickload "eikonal.markdown" :silent t))

;; T8：surface 只剩 typeset 路径，本审计不再关开关。

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun make-buffer (&optional (text ""))
  (let ((buffer (eikonal.base:make-text-buffer-from-string "")))
    (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) text)
    buffer))

(defun make-object-document (object)
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "a")
                (eikonal.document:make-inline-object object)
                (eikonal.document:make-text-run "b"))))

(defun p (index &optional (offset 0))
  (eikonal.document:make-document-position index offset))

(defun close-frame (frame)
  "退出 frame，并等它的线程真正结束再返回。

审计连续开/关多个 document-editor；不等的话，上一帧还在 teardown 时下一帧已经开始
repaint，两条线程会互等 CLIM 的 Mirror Lock（完整序列里偶发）。
"
  (ignore-errors (eikonal.clim:frame-exit frame))
  (let ((process (eikonal.clim.internals::frame-process frame)))
    (when process
      (loop repeat 200
            while (bordeaux-threads:thread-alive-p process)
            do (sleep 0.01))))
  (sleep 0.05))

(defun wait-for-surface (frame)
  (wait-until (lambda ()
                (let ((pane (eikonal.editor.base:document-surface-pane-of-frame frame)))
                  (and pane
                       (plusp (eikonal.editor.base:document-surface-content-height
                               pane)))))
              :seconds 15)
  (eikonal.editor.base:document-surface-pane-of-frame frame))

(defun surface-click-y (pane layout-y)
  "把 layout 坐标的 Y 换成窗格像素 Y。"
  (+ layout-y
     (- eikonal.editor.base::+document-surface-inset+
        (eikonal.base:view-state-scroll
         (eikonal.base:session-view-state
          (eikonal.editor.base:document-surface-session pane))))))

(defun surface-object-box (layout)
  "TYPESET layout 里第一个行内对象盒；没有给 NIL。"
  (loop for line across (eikonal.typesetting:layout-lines layout)
        do (let ((box (find-if
                       (lambda (box)
                         (typep box 'eikonal.editor.base::typeset-object-box))
                       (eikonal.typesetting:line-box-boxes line))))
             (when box
               (return-from surface-object-box box)))))

(defun surface-object-box-y (layout box)
  "对象盒所在行的 layout Y（行顶）。"
  (loop for line across (eikonal.typesetting:layout-lines layout)
        do (when (member box (eikonal.typesetting:line-box-boxes line))
             (return-from surface-object-box-y
               (eikonal.typesetting:line-box-y line)))))

(eikonal.base:define-mode audit-surface-read-only-mode
    (:description "Audit surface read only" :lighter "AR")
  nil)

(defmethod eikonal.base:mode-document-capabilities
    ((mode audit-surface-read-only-mode))
  (declare (ignore mode))
  '(:document.read-only :selection :copy))

(defmethod eikonal.base:mode-document-editable-p
    ((mode audit-surface-read-only-mode))
  (declare (ignore mode))
  nil)

;;; 默认纯文本 surface 模式。
(eikonal.base:define-mode audit-surface-mode
    (:description "Audit surface" :lighter "AS")
  nil)

;;; 允许行内对象与对象编辑的模式。
(eikonal.base:define-mode audit-surface-object-mode
    (:description "Audit surface object" :lighter "AO")
  nil)

(defmethod eikonal.base:mode-document-capabilities
    ((mode audit-surface-object-mode))
  (declare (ignore mode))
  '(:text.edit :inline.object :object.edit :selection :copy))


;;; 一个最小的行内对象：有尺寸、能画、点击会被记录。
(defclass audit-surface-object ()
  ((clicked :initform nil :accessor audit-surface-object-clicked)))

(defmethod eikonal.editor.base:inline-object-p ((object audit-surface-object))
  (declare (ignore object))
  t)

(defmethod eikonal.editor.base:inline-object-metrics
    ((object audit-surface-object) stream)
  (declare (ignore object stream))
  (values 20 10 2))

(defmethod eikonal.editor.base:draw-inline-object
    ((object audit-surface-object) stream x y ascent)
  (declare (ignore ascent))
  (eikonal.clim:draw-rectangle* stream x (- y 10) (+ x 20) y
                                :filled t :ink eikonal.clim:+black+))

(defmethod eikonal.editor.base:inline-object-click
    ((object audit-surface-object) pane line column x y)
  (declare (ignore pane line column x y))
  (setf (audit-surface-object-clicked object) t)
  t)

;;; ---------------------------------------------------------------------------
;;; 1. 可编辑 buffer surface：构造、显示、编辑命令
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-surface-mode))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let ((pane (wait-for-surface frame)))
         (check "surface 的 document 就是 session 的 document"
                (eq (eikonal.editor.base:document-surface-document pane) buffer))
         (check "surface 的 session 就是传入的 session"
                (eq (eikonal.editor.base:document-surface-session pane) session))
         (check "buffer session 的 backend 是 :BUFFER"
                (eq (eikonal.base:session-backend session) :buffer))
         (check "editable surface 认出可编辑"
                (eikonal.editor.base:document-surface-editable-p pane))
         (check "display 量出了内容高度"
                (plusp (eikonal.editor.base:document-surface-content-height pane)))
         (check "display 留下了 typeset 行"
                (plusp (length (eikonal.typesetting:layout-lines
                                (eikonal.editor.base:document-surface-layout
                                 pane)))))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-insert #\X))
         (check "插入命令走 session-edit 写回缓冲区"
                (string= (eikonal.base:buffer-text buffer) "Xabc")
                (format nil "~s" (eikonal.base:buffer-text buffer)))
         (check "插入后光标在插入内容之后"
                (multiple-value-bind (index offset)
                    (eikonal.editor.base::document-editor-caret-clamped pane)
                  (and (eql index 0) (eql offset 1)))
                (format nil "~a/~a"
                        (eikonal.editor.base::document-editor-pane-caret-node pane)
                        (eikonal.editor.base::document-editor-pane-caret-offset
                         pane)))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-backspace))
         (check "Backspace 命令删掉前一个字符"
                (string= (eikonal.base:buffer-text buffer) "abc"))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-delete))
         (check "Delete 命令删掉后一个字符"
                (string= (eikonal.base:buffer-text buffer) "bc"))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-undo))
         (check "撤销命令还原缓冲区"
                (string= (eikonal.base:buffer-text buffer) "abc"))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-document-editor-redo))
         (check "重做命令重放删除"
                (string= (eikonal.base:buffer-text buffer) "bc")))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 2. tree backend：session-edit 也能在 run 中间编辑
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-text-document "abc"))
       (session (eikonal.base:make-document-session
                 document :mode audit-surface-mode :backend :tree))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let ((pane (wait-for-surface frame)))
         (eikonal.editor.base:document-surface-set-caret pane (p 0 1))
         (eikonal.base:session-edit session :insert-text
                                    :range (eikonal.document:make-document-range
                                            (p 0 1) (p 0 1))
                                    :nodes "X")
         (check "tree surface 的 session-edit 写回 document"
                (string= (eikonal.document:document-plain-text document) "aXbc"))
         (check "tree surface 的 backend 是 :TREE"
                (eq (eikonal.base:session-backend session) :tree)))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 3. 只读 session：无编辑命令，写被拒绝，但可以选区/复制
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-text-document "abcdef"))
       (session (eikonal.base:make-document-session
                 document :mode audit-surface-read-only-mode :backend :tree))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let ((pane (wait-for-surface frame)))
         (check "只读 surface 不认作可编辑"
                (not (eikonal.editor.base:document-surface-editable-p pane)))
         (check "只读 frame 用只读命令表"
                (equal (eikonal.clim:frame-command-table frame)
                       'eikonal.editor.base:document-surface-table)
                (format nil "~s" (eikonal.clim:frame-command-table frame)))
         ;; LOOKUP-KEYSTROKE-COMMAND-ITEM 没找到绑定时返回 gesture 本身，不是 NIL。
         (check "只读表没有可打印字符的编辑绑定"
                (eql (eikonal.clim:lookup-keystroke-command-item
                      #\a 'eikonal.editor.base:document-surface-table)
                     #\a))
         (check "只读 session 的写操作被拒绝"
                (handler-case
                    (progn
                      (eikonal.base:session-edit
                       session :insert-text
                       :range (eikonal.document:make-document-range (p 0 0) (p 0 0))
                       :nodes "X")
                      nil)
                  (eikonal.base:document-operation-not-allowed () t)))
         (check "拒绝后 document 没变"
                (string= (eikonal.document:document-plain-text document) "abcdef"))
         ;; 只读面板也要能选区和复制（roadmap §3.1）。
         (eikonal.editor.base:document-surface-set-caret pane (p 0 1))
         (eikonal.editor.base:document-surface-set-mark pane)
         (eikonal.editor.base:document-surface-set-caret pane (p 0 4))
         (let ((selection (eikonal.editor.base:document-surface-selection pane)))
           (check "只读 surface 能拉选区"
                  (and selection
                       (= (eikonal.document:document-position-index
                           (eikonal.document:document-range-start selection)) 0)
                       (= (eikonal.document:document-position-offset
                           (eikonal.document:document-range-start selection)) 1)
                       (= (eikonal.document:document-position-offset
                           (eikonal.document:document-range-end selection)) 4))))
         (let ((fragment (eikonal.editor.base:document-surface-copy pane)))
           (check "只读 surface 能复制选区"
                  (and fragment
                       (string= (eikonal.base:kill-ring-current-text) "bcd"))
                  (format nil "~s" (and fragment
                                        (eikonal.document:document-fragment-plain-text
                                         fragment))))))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 4. 布局缓存、滚动、mark/选区
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "~{~a~%~}"
                     (loop for i below 120 collect (format nil "line ~d" i))))
       (buffer (make-buffer text))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-surface-mode))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let ((pane (wait-for-surface frame)))
         (let ((first (eikonal.editor.base:document-surface-layout pane)))
           (check "同一内容连续取布局复用缓存"
                  (eq first (eikonal.editor.base:document-surface-layout pane)))
           ;; 换一个 revision=0、宽度/注解数相同但内容不同的 document：不能命中旧几何。
           (let* ((other-buffer (make-buffer "different"))
                  (other-session (eikonal.base:make-buffer-document-session
                                  other-buffer :mode audit-surface-mode)))
             (setf (eikonal.editor.base:document-surface-session pane) other-session)
             (let ((second (eikonal.editor.base:document-surface-layout pane)))
               (check "换 document 身份后不复用旧布局"
                      (not (eq first second))
                      (format nil "old=~s new=~s" first second)))
             (setf (eikonal.editor.base:document-surface-session pane) session)
             (eikonal.editor.base:document-surface-invalidate-layout pane)
             (check "invalidate 清掉缓存里的 document 身份"
                    (null (slot-value
                           pane 'eikonal.editor.base::layout-document)))))
         (let ((limit (eikonal.editor.base:document-surface-scroll-limit pane)))
           (check "长文档有正的滚动范围" (plusp limit)
                  (format nil "~a" limit))
           ;; 窗格在离屏里会随着内容长高，limit 在两次重画之间可能变小；所以这里只
           ;; 验“返回值就是真正生效的 scroll”“滚到底后非负”“回到 0 就是 0”。
           (let ((first (eikonal.editor.base:document-surface-scroll-to
                         pane (min 40 limit)))
                 (first-state
                   (eikonal.base:view-state-scroll
                    (eikonal.base:session-view-state session)))
                 (second (eikonal.editor.base:document-surface-scroll-to
                          pane most-positive-fixnum))
                 (second-state
                   (eikonal.base:view-state-scroll
                    (eikonal.base:session-view-state session)))
                 (third (eikonal.editor.base:document-surface-scroll-to pane 0)))
             (check "scroll-to 返回真正生效的滚动量"
                    (and (= first first-state)
                         (= second second-state)
                         (<= 0 first)
                         (<= 0 second)
                         (= third 0))
                    (format nil "~s/~s ~s/~s ~s (initial limit ~s)"
                            first first-state second second-state third limit))))
         (let ((before (eikonal.editor.base:document-surface-layout pane)))
           (eikonal.base:session-edit
            session :insert-text
            :range (eikonal.document:make-document-range (p 0 0) (p 0 0))
            :nodes "Z")
           (check "编辑后布局缓存失效"
                  (not (eq before
                           (eikonal.editor.base:document-surface-layout pane)))))
         ;; **局部重绘的光标矩形必须和画出来的方块同源**：它以前直接拿 LAYOUT-CARET 的 X，
         ;; 少了左边那 12 像素留白，于是重画时新方块被裁掉一截、旧方块右边留一条残影
         ;; （用户 2026-11-02 报「从右往左移动有残影」）。
         (eikonal.editor.base:document-surface-set-caret pane (p 0 2))
         (let* ((layout (eikonal.editor.base:document-surface-layout pane))
                (rect (eikonal.editor.base::document-surface-caret-rect pane)))
           (if (null rect)
               (check "光标矩形盖住画出来的光标块（含左边留白）" nil "矩形算不出来")
               (multiple-value-bind (x y ascent descent)
                   (eikonal.editor.base::document-surface-caret-pixels pane layout 0 2)
                 (declare (ignore y ascent descent))
                 (multiple-value-bind (cell-width)
                     (eikonal.editor.base::document-surface-caret-cell layout 0 2)
                   (multiple-value-bind (x1 y1 x2 y2)
                       (eikonal.clim:bounding-rectangle* rect)
                     (declare (ignore y1 y2))
                     (check "光标矩形盖住画出来的光标块（含左边留白）"
                            (and (<= x1 x)
                                 (>= x2 (+ x (if (and cell-width (plusp cell-width))
                                                 cell-width
                                                 0))))
                            (format nil "rect=[~s,~s] caret-x=~s cell=~s"
                                    x1 x2 x cell-width)))))))
         (eikonal.editor.base:document-surface-set-caret pane (p 0 1))
         (eikonal.editor.base:document-surface-set-mark pane)
         (eikonal.editor.base:document-surface-set-caret pane (p 0 4))
         (let ((selection (eikonal.editor.base:document-surface-selection pane)))
           (check "mark + 光标形成选区"
                  (and selection
                       (= (eikonal.document:document-position-index
                           (eikonal.document:document-range-end selection)) 0)
                       (= (eikonal.document:document-position-offset
                           (eikonal.document:document-range-end selection)) 4))))
         (let ((fragment (eikonal.editor.base:document-surface-copy pane)))
           (check "选区复制进 kill ring"
                  (and fragment
                       (string= (eikonal.base:kill-ring-current-text) "lin"))))
         (eikonal.editor.base:document-surface-clear-mark pane)
         (check "清除 mark 会清掉选区"
                (null (eikonal.editor.base:document-surface-selection pane)))
         (check "有选区时强制重画不报错"
                (handler-case
                    (progn
                      (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
                      t)
                  (error (condition)
                    (format t "~&@@@ 重画错误：~a~%" condition)
                    nil))))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 5. 对象命中：能力决定是否进对象编辑器
;;; ---------------------------------------------------------------------------

;; 允许 :OBJECT.EDIT 的 session：点击应交给 INLINE-OBJECT-CLICK。
(let* ((object (make-instance 'audit-surface-object))
       (document (make-object-document object))
       (session (eikonal.base:make-document-session
                 document :mode audit-surface-object-mode :backend :tree))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (layout (eikonal.editor.base:document-surface-layout pane))
              (box (surface-object-box layout)))
         (check "对象有一个对象框" (not (null box)))
         (check "session-object-at 能取到对象"
                (eq (eikonal.base:session-object-at session (p 1 0)) object))
         (check "对象节点在 :OBJECT.EDIT 模式下可点入"
                (eikonal.editor.base:document-surface-object-editable-p
                 pane (eikonal.document:document-node-at document 1)))
         (when box
           (let ((x (+ (eikonal.typesetting:box-x box)
                       eikonal.editor.base::+document-surface-inset+
                       5))
                 (y (surface-click-y
                     pane
                     (+ (surface-object-box-y layout box) 5))))
             (check "对象点击被 surface 消费"
                    (eikonal.editor.base:document-surface-click pane x y))
             (check "对象点击进入 INLINE-OBJECT-CLICK"
                    (audit-surface-object-clicked object))
             (check "对象点击后光标落在对象节点"
                    (= (eikonal.document:document-position-index
                        (eikonal.editor.base:document-surface-caret pane))
                       1))
             (check "对象点击后选区覆盖对象节点"
                    (let ((selection
                            (eikonal.editor.base:document-surface-selection pane)))
                      (and selection
                           (= (eikonal.document:document-position-index
                               (eikonal.document:document-range-start selection))
                              1)
                           (= (eikonal.document:document-position-index
                               (eikonal.document:document-range-end selection))
                              2)))))))
    (close-frame frame)
    (sleep 0.3)))

;; 默认能力没有 :OBJECT.EDIT：点击只选中，不调用对象自己的 click。
(let* ((object (make-instance 'audit-surface-object))
       (document (make-object-document object))
       (session (eikonal.base:make-document-session
                 document :mode audit-surface-mode :backend :tree))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (layout (eikonal.editor.base:document-surface-layout pane))
              (box (surface-object-box layout)))
         (check "默认模式不认为对象可编辑"
                (not (eikonal.editor.base:document-surface-object-editable-p
                      pane (eikonal.document:document-node-at document 1))))
         (when box
           (let ((x (+ (eikonal.typesetting:box-x box)
                       eikonal.editor.base::+document-surface-inset+
                       5))
                 (y (surface-click-y
                     pane
                     (+ (surface-object-box-y layout box) 5))))
             (eikonal.editor.base:document-surface-click pane x y)
             (check "没有 :OBJECT.EDIT 时对象 click 不被调用"
                    (not (audit-surface-object-clicked object)))
             (check "没有 :OBJECT.EDIT 时仍选中对象"
                    (let ((selection
                            (eikonal.editor.base:document-surface-selection pane)))
                      (and selection
                           (= (eikonal.document:document-position-index
                               (eikonal.document:document-range-start selection))
                              1)))))))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 6. 文本点击与 Shift 选区
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abcdef"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-surface-mode))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (layout (eikonal.editor.base:document-surface-layout pane)))
         (multiple-value-bind (x y ascent)
             (eikonal.editor.base::document-surface-caret-pixels
              pane layout 0 2)
           (check "文本点击把光标放到 (0,2)"
                  (and (eikonal.editor.base:document-surface-click
                        pane x (surface-click-y pane (+ y (/ ascent 2))))
                       (= (eikonal.document:document-position-offset
                           (eikonal.editor.base:document-surface-caret pane))
                          2))))
         (eikonal.editor.base:document-surface-set-caret pane (p 0 1))
         (eikonal.editor.base:document-surface-set-mark pane)
         (multiple-value-bind (x y ascent)
             (eikonal.editor.base::document-surface-caret-pixels
              pane layout 0 4)
           (eikonal.editor.base:document-surface-click
            pane x (surface-click-y pane (+ y (/ ascent 2))) :shift t))
         (let ((selection (eikonal.editor.base:document-surface-selection pane)))
           (check "Shift 点击从 mark 拉出选区"
                  (and selection
                       (= (eikonal.document:document-position-offset
                           (eikonal.document:document-range-start selection)) 1)
                       (= (eikonal.document:document-position-offset
                           (eikonal.document:document-range-end selection)) 4))))
         ;; 鼠标拖选：按下 → 拖动 → 松开。事件走真正的 handle-event，不直接调点击函数。
         (multiple-value-bind (x1 y1 ascent1)
             (eikonal.editor.base::document-surface-caret-pixels pane layout 0 1)
           (multiple-value-bind (x4 y4 ascent4)
               (eikonal.editor.base::document-surface-caret-pixels pane layout 0 4)
             (eikonal.clim:handle-event
              pane
              (make-instance 'eikonal.clim:pointer-button-press-event
                             :sheet pane :button 1
                             :pointer (eikonal.clim:port-pointer
                                       (eikonal.clim:port frame))
                             :x x1 :y (surface-click-y pane (+ y1 (/ ascent1 2)))))
             (eikonal.clim:handle-event
              pane
              (make-instance 'eikonal.clim:pointer-motion-event
                             :sheet pane
                             :pointer (eikonal.clim:port-pointer
                                       (eikonal.clim:port frame))
                             :x x4 :y (surface-click-y pane (+ y4 (/ ascent4 2)))))
             (eikonal.clim:handle-event
              pane
              (make-instance 'eikonal.clim:pointer-button-release-event
                             :sheet pane :button 1
                             :pointer (eikonal.clim:port-pointer
                                       (eikonal.clim:port frame))
                             :x x4 :y (surface-click-y pane (+ y4 (/ ascent4 2)))))
             (let ((selection (eikonal.editor.base:document-surface-selection pane)))
               (check "鼠标拖动拉出选区"
                      (and selection
                           (= (eikonal.document:document-position-offset
                               (eikonal.document:document-range-start selection)) 1)
                           (= (eikonal.document:document-position-offset
                               (eikonal.document:document-range-end selection)) 4))
                      (format nil "selection=~s" selection))
               (check "松开鼠标后拖选锚点清掉"
                      (null (eikonal.editor.base::document-surface-drag-anchor pane)))))))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; surface 的上下移动：按节点走，聊天里就是上/下一条消息
;;; ---------------------------------------------------------------------------

(let ((document (eikonal.document:make-simple-document
                 :nodes (list (eikonal.document:make-text-run "a")
                              (eikonal.document:make-text-run "b")
                              (eikonal.document:make-text-run "c")))))
  (check "surface 下移落到下一个节点"
         (multiple-value-bind (index offset)
             (eikonal.editor.base::%document-surface-move-down document 0 0)
           (and (= index 1) (= offset 0))))
  (check "surface 上移回到上一个节点"
         (multiple-value-bind (index offset)
             (eikonal.editor.base::%document-surface-move-up document 1 0)
           (and (= index 0) (= offset 0))))
  (check "surface 到末尾后不越界"
         (multiple-value-bind (index offset)
             (eikonal.editor.base::%document-surface-move-down document 2 0)
           (and (= index 2) (= offset 0)))))

;;; ---------------------------------------------------------------------------
;;; 每窗独立 undo 栈（共享 document，事务按栈顶守卫）
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abc"))
       (s1 (eikonal.base:make-buffer-document-session buffer :mode audit-surface-mode))
       (s2 (eikonal.base:make-buffer-document-session buffer :mode audit-surface-mode)))
  (eikonal.base:session-edit
   s1 :insert-text
   :range (eikonal.document:make-document-range
           (eikonal.document:make-document-position 0 0)
           (eikonal.document:make-document-position 0 0))
   :nodes "A")
  (eikonal.base:session-edit
   s2 :insert-text
   :range (eikonal.document:make-document-range
           (eikonal.document:document-end-position buffer)
           (eikonal.document:document-end-position buffer))
   :nodes "B")
  (check "两个 surface session 的编辑都写回同一 document"
         (string= (eikonal.base:buffer-text buffer) "AabcB"))
  (check "后编辑的窗格不能先撤别人的编辑"
         (null (eikonal.base:session-undo s1)))
  (check "撤别人的编辑失败时正文不变"
         (string= (eikonal.base:buffer-text buffer) "AabcB"))
  (check "最新编辑的窗格能撤自己的编辑"
         (and (eikonal.base:session-undo s2)
              (string= (eikonal.base:buffer-text buffer) "Aabc")))
  (check "同一窗格能重做"
         (and (eikonal.base:session-redo s2)
              (string= (eikonal.base:buffer-text buffer) "AabcB")))
  (eikonal.base:session-undo s2)
  (check "两次窗格撤销后回到各自编辑前"
         (and (eikonal.base:session-undo s1)
              (string= (eikonal.base:buffer-text buffer) "abc")))
  (check "另一个窗格重做自己的编辑"
         (and (eikonal.base:session-redo s1)
              (string= (eikonal.base:buffer-text buffer) "Aabc"))))

;;; ---------------------------------------------------------------------------
;;; 只读 surface 的复制/全选：聊天面板（只读 session）靠这两条指令
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abc def"))
       (session (eikonal.editor.base::make-read-only-session buffer))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (eikonal.clim:*application-frame* frame)
              (document (eikonal.base:session-document session)))
         (check "C-x h：选区从文档开头到结尾"
                (let ((range (eikonal.editor.base:document-surface-select-all pane)))
                  (and range
                       (eikonal.document:position=
                        (eikonal.document:document-range-start range) (p 0 0))
                       (eikonal.document:position=
                        (eikonal.document:document-range-end range)
                        (eikonal.document:document-end-position document)))))
         (check "全选之后 M-w 复制整篇"
                (let ((fragment (eikonal.editor.base:document-surface-copy pane)))
                  (and fragment
                       (string= (eikonal.document:document-fragment-plain-text fragment)
                                "abc def"))))
         (eikonal.editor.base:document-surface-clear-mark pane)
         (eikonal.editor.base:document-surface-set-caret pane (p 0 1))
         (check "C-c C-w：没有选区时复制光标所在的节点"
                (let ((fragment
                        (eikonal.editor.base:document-surface-copy-selection-or-node
                         pane)))
                  (and fragment
                       (string= (eikonal.document:document-fragment-plain-text fragment)
                                "abc def"))))
         (check "只读 surface 复制不改正文"
                (string= (eikonal.base:buffer-text buffer) "abc def")))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; IME 组合状态：preedit 进入 surface 的绘制路径
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-surface-mode))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (port (eikonal.clim:port pane)))
         (check "surface 窗格有 port 可以上报 IME"
                (not (null port)))
         (when port
           (eikonal.clim:note-text-editing port pane "ni" 2)
           (multiple-value-bind (text caret)
               (eikonal.clim:text-editing-state port pane)
             (check "IME 组合串进入 surface 状态"
                    (and (string= text "ni") (= caret 2))))
           ;; display 会走 draw-text-editing / note-caret-position；不报错就是接上了。
           (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
           (check "surface 能画出 IME preedit（display 不报错）" t)
           (eikonal.clim:note-text-editing port pane "" 0)
           (multiple-value-bind (text caret)
               (eikonal.clim:text-editing-state port pane)
             (check "IME 组合结束后状态清空"
                    (and (or (null text) (zerop (length text)))
                         (= caret 0))))))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

;;; ---------------------------------------------------------------------------
;;; IME 在树文档上：preedit 只画；提交字符走 tree session，只重写被碰的 span
;;; ---------------------------------------------------------------------------
;;;
;;; 扁平 surface 的 IME 只管「组合串能读到、能画」；`.md` 树文档还有两件事要证：
;;; 组合态不能进 document（preedit 不是内容），提交的字符必须按路径写进块/单元格，
;;; 且序列化只改被碰的那一块。line view 是同一棵树的只读 session，提交要被丢掉。

(defparameter *tree-ime-source*
  (format nil "# 标题~%~%正文 abc~%~%```lisp~%(a)~%```~%~%| 甲 | 乙 |~%|---|---|~%| 一 | 二 |~%"))

(let* ((session (eikonal.base:make-document-session
                 (eikonal.document:document-parse *tree-ime-source* :markdown)
                 :mode (eikonal.api:find-mode "markdown-mode")
                 :backend :tree))
       (document (eikonal.base:session-document session))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (port (eikonal.clim:port pane))
              (eikonal.clim:*application-frame* frame))
         (labels ((path-p (path &optional (offset 0))
                    (eikonal.document:make-document-position-path path offset))
                  (serialize ()
                    (eikonal.document:document-serialize document :markdown))
                  (node-index (predicate)
                    (position-if predicate (eikonal.document:document-nodes document)))
                  (undo-to-source ()
                    (loop repeat 4
                          until (string= *tree-ime-source* (serialize))
                          do (eikonal.editor.base::com-document-editor-undo)))
                  ;; IME 的 committed text 在真实管线里先被翻成逐字 key-press；这里
                  ;; 拿同一份翻译结果喂给命令层，等价于「输入法一次提交一串字」。
                  (commit (string)
                    (dolist (event (eikonal.clim.sdl2::translate-text-input
                                    pane string 0 0 0))
                      (eikonal.editor.base::com-document-editor-insert
                       (eikonal.clim:keyboard-event-character event)))))
           ;; 段落里：组合态只画，不进 document。
           (let ((paragraph (node-index
                             (lambda (node)
                               (and (eq (eikonal.document:node-kind node) :text)
                                    (string= "正文 abc"
                                             (eikonal.document:node-text node)))))))
             (eikonal.editor.base:document-surface-set-caret
              pane (path-p (vector paragraph) 3))
             (let ((before (serialize)))
               (when port
                 (eikonal.clim:note-text-editing port pane "ni" 2)
                 (multiple-value-bind (text caret)
                     (eikonal.clim:text-editing-state port pane)
                   (check "树文档：IME 组合串进入 surface 状态"
                          (and (string= text "ni") (= caret 2))))
                 (check "树文档：组合态不写进 document"
                        (string= before (serialize)))
                 (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
                 (check "树文档：IME preedit 能画（display 不报错）" t)
                 (eikonal.clim:note-text-editing port pane "" 0)))
             (commit "你好")
             (check "树文档：IME 提交的字符走 tree session"
                    (search "正文 你好abc" (serialize))
                    (format nil "~s" (serialize)))
             (check "树文档：提交只重写被碰的段落"
                    (string= (format nil
                                     "# 标题~%~%正文 你好abc~%~%```lisp~%(a)~%```~%~%| 甲 | 乙 |~%|---|---|~%| 一 | 二 |~%")
                             (serialize))
                    (format nil "~s" (serialize)))
             (undo-to-source)
             (check "树文档：IME 提交可撤销回原文"
                    (string= *tree-ime-source* (serialize))
                    (format nil "~s" (serialize))))
           ;; 代码块里提交：只改该块的文本。
           (let ((code (node-index
                        (lambda (node)
                          (and (eq (eikonal.document:node-kind node) :block)
                               (eq (eikonal.document:node-block-kind node) :code))))))
             (eikonal.editor.base:document-surface-set-caret
              pane (path-p (vector code 0) 1))
             (commit "中")
             (let ((out (serialize)))
               (check "树文档代码块：IME 提交只改该块"
                      (and (search "(中a)" out)
                           (search "正文 abc" out)
                           (search "| 甲 | 乙 |" out))
                      (format nil "~s" out)))
             (undo-to-source)
             (check "树文档代码块：撤销后逐字节回原文"
                    (string= *tree-ime-source* (serialize))
                    (format nil "~s" (serialize))))
           ;; 表格单元格里提交：只改该格，表头不动。
           (let ((table (node-index
                         (lambda (node)
                           (and (eq (eikonal.document:node-kind node) :block)
                                (eq (eikonal.document:node-block-kind node) :table))))))
             (eikonal.editor.base:document-surface-set-caret
              pane (path-p (vector table 1 0 0) 1))
             (commit "新")
             (let ((out (serialize)))
               (check "树文档表格：IME 提交只改该单元格"
                      (and (search "一新" out)
                           (search "| 甲 | 乙 |" out)
                           (search "正文 abc" out))
                      (format nil "~s" out)))
             (undo-to-source)
             (check "树文档表格：撤销后逐字节回原文"
                    (string= *tree-ime-source* (serialize))
                    (format nil "~s" (serialize))))
           ;; line view：同一棵树的只读 session，提交被丢弃。
           (let* ((read-only (eikonal.editor.base::make-read-only-session document))
                  (before (serialize)))
             (eikonal.editor.base:document-surface-set-session pane read-only)
             (check "树文档 line view：只读 session 不认作可编辑"
                    (not (eikonal.editor.base:document-surface-editable-p pane)))
             (commit "X")
             (check "树文档 line view：提交被丢弃、正文不变"
                    (string= before (serialize))
                    (format nil "~s" (serialize))))))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 树文档搜索：纯文本偏移 → 路径位置（块内命中不能糊成顶层下标）
;;; ---------------------------------------------------------------------------

(let* ((source (format nil
                       "# H~%~%body~%~%```lisp~%(a)~%```~%~%| 甲 | 乙 |~%|---|---|~%| 一 | 二 |~%"))
       (document (eikonal.document:document-parse source :markdown))
       (plain (eikonal.document:document-plain-text document))
       (position-of (lambda (needle)
                      (let ((offset (search needle plain)))
                        (and offset
                             (eikonal.editor.base::document-surface-position-from-flat
                              document offset))))))
  (flet ((node-of (position)
           (eikonal.document:document-node-at-path
            document (eikonal.document:document-position-path position))))
    (let ((paragraph (funcall position-of "body"))
          (code (funcall position-of "(a)"))
          (cell (funcall position-of "二")))
      (check "树文档搜索：段落命中回到自己的文本节点"
             (and paragraph
                  (string= "body" (eikonal.document:node-text
                                   (node-of paragraph))))
             (format nil "~s" paragraph))
      (check "树文档搜索：代码块命中落进块内路径"
             (and code
                  (> (length (eikonal.document:document-position-path code)) 1))
             (format nil "~s" (and code
                                   (eikonal.document:document-position-path code))))
      (check "树文档搜索：代码块命中的节点就是块里的文字"
             (and code (string= "(a)" (eikonal.document:node-text
                                       (node-of code)))))
      (check "树文档搜索：表格命中落到单元格的文字"
             (and cell (string= "二" (eikonal.document:node-text
                                      (node-of cell)))))
      (check "树文档搜索：偏移 ↔ 路径往返一致"
             (every (lambda (offset)
                      (= offset
                         (eikonal.editor.base:document-surface-flat-position
                          document
                          (eikonal.editor.base::document-surface-position-from-flat
                           document offset))))
                    (list (search "body" plain)
                          (search "(a)" plain)
                          (search "二" plain)
                          (length plain)))))))

;;; ---------------------------------------------------------------------------
;;; 行 / 词 / 段移动（C-a、C-e、C-左/右、C-上/下）：只读 surface 与聊天面板共用
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "alpha beta gamma

delta epsilon"))
       (session (eikonal.editor.base::make-read-only-session buffer))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (eikonal.clim:*application-frame* frame)
              (document (eikonal.base:session-document session)))
         (flet ((caret-offset ()
                  (eikonal.editor.base:document-surface-flat-position
                   document (eikonal.editor.base:document-surface-caret pane))))
           (eikonal.editor.base:document-surface-set-caret pane (p 0 5))
           (eikonal.editor.base:document-surface-line-edge pane :end)
           (check "C-e 到行尾" (= (caret-offset) 16) (format nil "~d" (caret-offset)))
           (eikonal.editor.base:document-surface-set-caret pane (p 0 5))
           (eikonal.editor.base:document-surface-line-edge pane :start)
           (check "C-a 到行首" (zerop (caret-offset)))
           (eikonal.editor.base:document-surface-set-caret pane (p 0 0))
           (eikonal.editor.base:document-surface-move-by-word pane :forward)
           (check "C-右 从词首到词尾（alpha）"
                  (= (caret-offset) 5) (format nil "~d" (caret-offset)))
           (eikonal.editor.base:document-surface-move-by-word pane :forward)
           (check "再按一次 C-右 到下个词尾（beta）"
                  (= (caret-offset) 10) (format nil "~d" (caret-offset)))
           (eikonal.editor.base:document-surface-move-by-word pane :backward)
           (check "C-左 回到上一个词首（beta）"
                  (= (caret-offset) 6) (format nil "~d" (caret-offset)))
           (eikonal.editor.base:document-surface-set-caret pane (p 0 0))
           (eikonal.editor.base:document-surface-move-by-paragraph pane :forward)
           (check "C-下 到下一段开头（delta）"
                  (= (caret-offset) 18) (format nil "~d" (caret-offset)))
           (eikonal.editor.base:document-surface-move-by-paragraph pane :backward)
           (check "C-上 回到上一段开头"
                  (zerop (caret-offset)) (format nil "~d" (caret-offset)))))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 软换行：C-a / C-e 走**视觉行**（不是源码行）
;;; ---------------------------------------------------------------------------

(let* ((long-line (format nil "~{~a~^ ~}" (loop repeat 60 collect "alpha")))
       (buffer (make-buffer long-line))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-surface-mode))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (eikonal.clim:*application-frame* frame)
              (layout (eikonal.editor.base:document-surface-layout pane))
              (lines (eikonal.typesetting:layout-lines layout))
              (row (and (> (length lines) 1) (aref lines 1)))
              (box (and row (first (eikonal.typesetting:line-box-boxes row))))
              (start (and box (eikonal.typesetting:text-box-start box))))
         (check "长行在 surface 上折成多行（前提）"
                (and row start (plusp start))
                (format nil "lines=~d start=~a" (length lines) start))
         (when (and row start)
           (eikonal.editor.base:document-surface-set-caret pane (p 0 (1+ start)))
           (eikonal.editor.base:document-surface-line-edge pane :start)
           (let ((offset (eikonal.document:document-position-offset
                          (eikonal.editor.base:document-surface-caret pane))))
             (check "C-a 停在第二折的行首（不是整段开头）"
                    (= offset start) (format nil "~d vs ~d" offset start))
             (check "C-a 之后记住「软断点下一侧」"
                    (eq (eikonal.editor.base::document-surface-caret-affinity pane) :next)))
           (eikonal.editor.base:document-surface-set-caret pane (p 0 (1+ start)))
           (eikonal.editor.base:document-surface-line-edge pane :end)
           (let ((offset (eikonal.document:document-position-offset
                          (eikonal.editor.base:document-surface-caret pane))))
             (check "C-e 停在第二折的行尾（不是整段末尾）"
                    (and (< offset (length long-line))
                         (> offset start))
                    (format nil "~d / ~d" offset (length long-line))))
           ;; C-k：从第二折中间杀到这一折行尾，段落后半段还在。
           (eikonal.editor.base:document-surface-set-caret pane (p 0 (1+ start)))
           (multiple-value-bind (end-index end-offset)
               (eikonal.typesetting:layout-line-edge-at
                (eikonal.editor.base:document-surface-layout pane)
                (p 0 (1+ start)) :end)
             (eikonal.editor.base::com-document-editor-kill-line)
             (let ((expected (concatenate
                              'string
                              (subseq long-line 0 (1+ start))
                              (subseq long-line end-offset))))
               (check "C-k 只杀这一折剩下的部分（不吞掉整段）"
                      (and (eikonal.document:document-position-index
                            (eikonal.document:make-document-position end-index end-offset))
                           (string= (eikonal.base:buffer-text buffer) expected))
                      (format nil "len=~d expect=~d"
                              (length (eikonal.base:buffer-text buffer))
                              (length expected)))))))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 软换行：C-k 在一折的行尾（有空白 → 删空白；CJK 无空白 → 什么都不做）
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "~{~a~^ ~}" (loop repeat 60 collect "alpha")))
       (buffer (make-buffer text))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-surface-mode))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (eikonal.clim:*application-frame* frame)
              (layout (eikonal.editor.base:document-surface-layout pane))
              (lines (eikonal.typesetting:layout-lines layout))
              (row (and (> (length lines) 1) (aref lines 0)))
              (end (and row
                        (multiple-value-bind (i o)
                            (eikonal.typesetting:layout-line-edge-at
                             layout (p 0 1) :end)
                          (and i o)))))
         (check "ASCII 长行折行（前提）" (and end (< end (length text)))
                (format nil "end=~a len=~a" end (length text)))
         (when end
           (eikonal.editor.base:document-surface-set-caret pane (p 0 end))
           (eikonal.editor.base::com-document-editor-kill-line)
           (check "C-k 在行尾删掉软换行空白（只少一个空格）"
                  (= (length (eikonal.base:buffer-text buffer)) (1- (length text)))
                  (format nil "len=~d" (length (eikonal.base:buffer-text buffer))))))
    (close-frame frame)
    (sleep 0.3)))

(let* ((text (make-string 80 :initial-element #\中))
       (buffer (make-buffer text))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-surface-mode))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (eikonal.clim:*application-frame* frame)
              (layout (eikonal.editor.base:document-surface-layout pane))
              (end (multiple-value-bind (i o)
                       (eikonal.typesetting:layout-line-edge-at layout (p 0 1) :end)
                     (and i o))))
         (check "CJK 长行折行且断点处没有空白（前提）"
                (and end (< end (length text))
                     (multiple-value-bind (ni no)
                         (eikonal.typesetting:layout-line-next-row-start
                          layout (p 0 end))
                       (and ni (= no end))))
                (format nil "end=~a" end))
         (when end
           (eikonal.editor.base:document-surface-set-caret pane (p 0 end))
           (eikonal.editor.base::com-document-editor-kill-line)
           (check "CJK 断点行尾 C-k 什么都不删（不吞掉后半段）"
                  (string= (eikonal.base:buffer-text buffer) text)
                  (format nil "len=~d" (length (eikonal.base:buffer-text buffer))))))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 同一块 surface 换 session（行视图 / 主编辑区 / 聊天面板共用一块窗格的底座）
;;; ---------------------------------------------------------------------------

(let* ((first (make-buffer "first document"))
       (second (make-buffer "second document"))
       (s1 (eikonal.base:make-buffer-document-session
            first :mode audit-surface-mode))
       (s2 (eikonal.editor.base::make-read-only-session second))
       (frame (eikonal.editor.base:open-document-session s1)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (eikonal.clim:*application-frame* frame))
         (eikonal.editor.base:document-surface-set-caret pane (p 0 3))
         (eikonal.editor.base:document-surface-set-session
          pane s2 :caret (p 0 1) :scroll 0)
         (check "换 session 后窗格显示新 session"
                (eq (eikonal.editor.base:document-surface-session pane) s2))
         (check "换 session 后 document 也换了"
                (string= (eikonal.base:buffer-text
                          (eikonal.base:session-document
                           (eikonal.editor.base:document-surface-session pane)))
                         "second document"))
         (check "换 session 后光标按参数恢复"
                (multiple-value-bind (index offset)
                    (let ((caret (eikonal.editor.base:document-surface-caret pane)))
                      (values (eikonal.document:document-position-index caret)
                              (eikonal.document:document-position-offset caret)))
                  (and (zerop index) (= offset 1))))
         (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
         (check "换 session 后重新量出了版面"
                (plusp (eikonal.editor.base:document-surface-content-height pane)))
         ;; 再换回去：两边都能来回切。
         (eikonal.editor.base:document-surface-set-session
          pane s1 :caret (p 0 3))
         (check "换回原 session"
                (eq (eikonal.editor.base:document-surface-session pane) s1)))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; surface 上的 C-_ / C-?（K6）：撤销走 session 的 document 历史
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-surface-mode))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (eikonal.clim:*application-frame* frame))
         (eikonal.base:session-edit
          session :insert-text
          :range (eikonal.document:make-document-range (p 0 0) (p 0 0))
          :nodes "X")
         (check "surface 编辑后正文有 X"
                (string= (eikonal.base:buffer-text buffer) "Xabc"))
         (eikonal.editor.base::com-undo)
         (check "surface 上 C-_ 撤销了这次编辑"
                (string= (eikonal.base:buffer-text buffer) "abc")
                (eikonal.base:buffer-text buffer))
         (eikonal.editor.base::com-redo)
         (check "surface 上 C-? 重做了这次编辑"
                (string= (eikonal.base:buffer-text buffer) "Xabc")
                (eikonal.base:buffer-text buffer)))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; K6：surface 上的 C-x C-w（另存为）与 C-x C-s 的公共部分
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "write me"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-surface-mode))
       (path (merge-pathnames "eikonal-surface-write-file.txt"
                              (uiop:temporary-directory))))
  (unwind-protect
       (progn
         (eikonal.editor.base:document-surface-write-file session path)
         (check "surface 的 C-x C-w 把 buffer document 写到文件"
                (and (probe-file path)
                     (string= (uiop:read-file-string path) "write me"))
                (and (probe-file path) (uiop:read-file-string path)))
         (check "tree document 不能另存（给 NIL）"
                (null (eikonal.editor.base:document-surface-write-file
                       (eikonal.base:make-document-session
                        (eikonal.document:make-simple-document
                         :nodes (list (eikonal.document:make-text-run "x")))
                        :backend :tree)
                       path))))
    (ignore-errors (delete-file path))))

;;; ---------------------------------------------------------------------------
;;; 整篇末尾 / 方块光标 / 换行 / 空文档（2026-10-31 回归，复用同一块 frame）
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "abc"))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode audit-surface-mode))
       (frame (eikonal.editor.base:open-document-session session)))
  (unwind-protect
       (let* ((pane (wait-for-surface frame))
              (eikonal.clim:*application-frame* frame)
              (document (eikonal.base:session-document session)))
         ;; 回归：surface 取代 text-pane 后漏了 :text-style 默认值，正文落到 CLIM
         ;; 的 :SANS-SERIF :NORMAL（18px），比老界面（:FIX 26）小一大截。
         (let ((style (eikonal.clim:medium-text-style pane)))
           (check "surface 正文是 :FIX / 26px（老界面的样子）"
                  (and style
                       (eq :fix (eikonal.clim:text-style-family style))
                       (eql eikonal.editor.base::*font-size*
                            (eikonal.clim:text-style-size style)))
                  (format nil "~s" style)))
         (check "整篇末尾映射到 DOCUMENT-END-POSITION"
                (multiple-value-bind (index offset)
                    (let ((position
                            (eikonal.editor.base:document-surface-position-from-flat
                             document 3)))
                      (values (eikonal.document:document-position-index position)
                              (eikonal.document:document-position-offset position)))
                  (and (= index (eikonal.document:document-node-count document))
                       (zerop offset))))
         (eikonal.editor.base:document-surface-set-caret pane (p 0 3))
         (check "光标停在末尾时不被夹回开头"
                (multiple-value-bind (index offset)
                    (let ((caret (eikonal.editor.base:document-surface-caret pane)))
                      (values (eikonal.document:document-position-index caret)
                              (eikonal.document:document-position-offset caret)))
                  (and (zerop index) (= offset 3))))
         ;; (count,0) 是 BUFFER-DOCUMENT-POSITION 给出的整篇末尾；surface 要把它折成
         ;; 最后一个文字节点的末尾，而不是折回 (0,0)。
         (setf (eikonal.base:view-state-caret
                (eikonal.base:session-view-state session)) (p 1 0))
         (let ((caret (eikonal.editor.base:document-surface-caret pane)))
           (check "末尾位置 (count,0) 折成最后一个文字节点的末尾"
                  (and (zerop (eikonal.document:document-position-index caret))
                       (= 3 (eikonal.document:document-position-offset caret)))
                  (format nil "(~a,~a)"
                          (eikonal.document:document-position-index caret)
                          (eikonal.document:document-position-offset caret))))
         (let ((layout (eikonal.editor.base:document-surface-layout pane)))
           (multiple-value-bind (x y ascent descent)
               (eikonal.editor.base::document-surface-caret-pixels pane layout 0 3)
             (check "末尾光标有像素位置"
                    (and x (plusp x) y (plusp ascent) (>= descent 0))
                    (format nil "x=~a y=~a" x y)))
           ;; 光标格子：宽是字符格宽，字符是光标下那个字。
           (multiple-value-bind (width character style)
               (eikonal.editor.base::document-surface-caret-cell layout 0 1)
             (declare (ignore style))
             (check "光标格子有正宽、字"
                    (and width (plusp width) character)
                    (format nil "w=~a char=~a" width character))))
         ;; 打字顺序：在 0 处插 X，光标要走到 X 之后；再插 Y 得 XYabc（旧实现 YXabc）。
         (eikonal.editor.base:document-surface-set-caret pane (p 0 0))
         (let ((position (eikonal.editor.base:document-surface-caret pane)))
           (eikonal.base:session-edit
            session :insert-text
            :range (eikonal.document:make-document-range position position)
            :nodes "X"))
         (eikonal.editor.base:document-surface-set-caret
          pane (eikonal.editor.base:document-surface-caret pane))
         (let ((position (eikonal.editor.base:document-surface-caret pane)))
           (eikonal.base:session-edit
            session :insert-text
            :range (eikonal.document:make-document-range position position)
            :nodes "Y"))
         (check "连续插字按输入顺序（XYabc）"
                (string= "XYabc"
                         (eikonal.document:document-plain-text buffer))
                (eikonal.document:document-plain-text buffer))
         ;; 颜色：块用主题 cursor 的 :background（蓝），不是 :foreground（白）。
         (let ((ink (eikonal.editor.base::document-surface-caret-ink))
               (text-ink (eikonal.editor.base::document-surface-caret-text-ink)))
           (check "光标块用主题 cursor 的背景色（不是白）"
                  (and ink
                       (not (eikonal.editor.base::theme-color-equal-p
                             ink eikonal.clim:+white+)))
                  (format nil "ink=~s" ink))
           (check "反白字用主题 cursor 的前景色"
                  (and text-ink
                       (eikonal.editor.base::theme-color-equal-p
                        text-ink eikonal.clim:+white+))
                  (format nil "text-ink=~s" text-ink)))
         ;; 换行节点上的光标 = 前一行行尾；整篇末尾 = 最后一行行尾。
         (let* ((buffer2 (make-buffer (format nil "abc~%def")))
                (session2 (eikonal.base:make-buffer-document-session
                           buffer2 :mode audit-surface-mode)))
           (eikonal.editor.base:document-surface-set-session pane session2)
           (eikonal.editor.base::document-surface-invalidate-layout pane)
           (let* ((layout2 (eikonal.editor.base:document-surface-layout pane))
                  (line0 (aref (eikonal.typesetting:layout-lines layout2) 0))
                  (line1 (aref (eikonal.typesetting:layout-lines layout2) 1)))
             (multiple-value-bind (x y)
                 (eikonal.editor.base::document-surface-caret-pixels
                  pane layout2 1 0)
               (check "换行节点的光标落在前一行行尾"
                      (and x
                           (= x (+ eikonal.editor.base::+document-surface-inset+
                                   (eikonal.typesetting:box-width line0)))
                           (= y (eikonal.typesetting:line-box-y line0)))
                      (format nil "x=~a y=~a" x y)))
             (multiple-value-bind (x y)
                 (eikonal.editor.base::document-surface-caret-pixels
                  pane layout2 3 0)
               (check "整篇末尾的光标落在最后一行行尾"
                      (and x
                           (= x (+ eikonal.editor.base::+document-surface-inset+
                                   (eikonal.typesetting:box-width line1)))
                           (= y (eikonal.typesetting:line-box-y line1)))
                      (format nil "x=~a y=~a" x y)))))
         ;; 空文档：没有行也要有光标（否则点进空缓冲区不知道往哪打字）。
         (let* ((buffer3 (make-buffer ""))
                (session3 (eikonal.base:make-buffer-document-session
                           buffer3 :mode audit-surface-mode)))
           (eikonal.editor.base:document-surface-set-session pane session3)
           (eikonal.editor.base::document-surface-invalidate-layout pane)
           (let ((layout3 (eikonal.editor.base:document-surface-layout pane)))
             (multiple-value-bind (x y ascent descent)
                 (eikonal.editor.base::document-surface-caret-pixels
                  pane layout3 0 0)
               (check "空文档的光标按字体行高给位置"
                      (and x y (plusp ascent))
                      (format nil "x=~a y=~a ascent=~a descent=~a"
                              x y ascent descent))))))
    (close-frame frame)
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 位置 → (行, 列)：LINE-BREAK 上的位置是本行行尾
;;;
;;; surface、adapter（DOCUMENT-POSITION-BUFFER-LOCATION）和 DOCUMENT-POSITION-
;;; LINE-COLUMN 必须是同一个定义。这里锁住「行尾仍是本行」：返回下一行行首会让
;;; C-e 停在行尾再回默认编辑区时把 point 写到错行。
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer (format nil "abc~%de~%fghi"))))
  (flet ((line-column (line column)
           (multiple-value-list
            (eikonal.editor.base::document-position-line-column
             buffer
             (eikonal.base:document-line-column-position buffer line column)))))
    (check "位置映射：行首回到行首"
           (equal (line-column 0 0) '(0 0))
           (format nil "~s" (line-column 0 0)))
    (check "位置映射：行尾在 LINE-BREAK 上仍是本行行尾"
           (equal (line-column 0 3) '(0 3))
           (format nil "~s" (line-column 0 3)))
    (check "位置映射：下一行行首是另一个位置"
           (equal (line-column 1 0) '(1 0))
           (format nil "~s" (line-column 1 0)))
    (check "位置映射：末行行尾"
           (equal (line-column 1 2) '(1 2))
           (format nil "~s" (line-column 1 2))))
  ;; 小范围属性测试：每个 (行, 列) 经 position 再回来必须不变。行尾（列 = 行长）
  ;; 正是 LINE-BREAK 上的位置，旧实现会在这里整体右移一行。
  (let ((mismatches '()))
    (loop for line below 3
          for text in '("abc" "de" "fghi")
          do (loop for column from 0 to (length text)
                   do (multiple-value-bind (got-line got-column)
                          (eikonal.editor.base::document-position-line-column
                           buffer
                           (eikonal.base:document-line-column-position
                            buffer line column))
                        (unless (and (= got-line line)
                                     (= got-column column))
                          (push (list line column got-line got-column)
                                mismatches)))))
    (check "位置映射：所有 (行, 列) 往返不变"
           (null mismatches)
           (format nil "~s" (reverse mismatches))))
  ;; surface 的整篇末尾用「最后一个文本节点 + length」表示（见
  ;; DOCUMENT-SURFACE-POSITION-FROM-FLAT）；交给 adapter 前要折成协议写法，不能报
  ;; 非边界位置。
  (check "位置映射：文本节点末尾的非规范写法折成行尾"
         (equal (multiple-value-list
                 (eikonal.editor.base::document-position-line-column
                  buffer (eikonal.document:make-document-position 4 4)))
                '(2 4))
         (format nil "~s"
                 (multiple-value-list
                  (eikonal.editor.base::document-position-line-column
                   buffer (eikonal.document:make-document-position 4 4))))))

(report-audit :label "document surface 检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ DOCUMENT-SURFACE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DOCUMENT-SURFACE-FAILED~%") (uiop:quit 1)))
