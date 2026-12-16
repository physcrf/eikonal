;;; check-child-focus-routing.lisp --- UC1.5：子环境移动的单入口。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-child-focus-routing.lisp
;;;
;;; 合同（batch11 包内 UC1 任务页 §D5、UC1.5）：
;;;   - 表格 Tab/Shift-Tab 与公式方向键都走 `DOCUMENT-SURFACE-FOCUS-MOVE`；
;;;   - `INLINE-OBJECT-MOVE` 只做公式内部实现/进入退出边界，不再是并行路由；
;;;   - 只读 session 可定位/移动/选择，编辑拒绝；
;;;   - 位置派生 scope 的 capabilities 决定单位所有权。
;;;
;;; 不是门禁，不进 `make test`。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ignore-errors (ql:quickload "eikonal.math" :silent t)))

;; 探针模式：真实 .eikon 页面的 eikon-mode 才有 :object.edit；这里只声明
;; 公式进入/移动需要的 document 能力，不引入 GUI 模式包。
(eikonal.base:define-mode probe-router-mode
    (:description "Probe router" :lighter "PR"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-router-mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun wait-pane (frame)
  (loop repeat 100
        for pane = (eikonal.editor.base::document-editor-editor-pane frame)
        when (and pane
                  (eikonal.editor.surface:document-surface-layout pane))
          return pane
        do (sleep 0.02)))

(defun pos= (document first second)
  (and first second
       (eikonal.document:position-same-gap-p document first second)))

;;; ---------------------------------------------------------------------------
;;; 1. 表格 Tab：document-surface-focus-move 是真入口
;;; ---------------------------------------------------------------------------

(defun make-table-document ()
  (let ((cell (lambda (text)
                (eikonal.document:make-block
                 :table-cell
                 (list (eikonal.document:make-text-run text))))))
    (eikonal.file-io:make-tree-document
     :nodes
     (list (eikonal.document:make-block
            :table
            (list (eikonal.document:make-block
                   :table-row (list (funcall cell "a") (funcall cell "b")))
                  (eikonal.document:make-block
                   :table-row (list (funcall cell "c") (funcall cell "d")))))))))

(let* ((document (make-table-document))
       (session (eikonal.base:make-document-session document :backend :tree))
       (frame (eikonal.editor.surface:open-document-session
               session :title "child focus routing table")))
  (unwind-protect
       (let ((pane (wait-pane frame)))
         (check "table surface 就绪" (not (null pane)))
         (let* ((state (eikonal.base:session-view-state session))
                (cell-0 (eikonal.buffer:document-table-cell-position
                         document #(0 0 0)))
                (cell-1 (eikonal.buffer:document-table-cell-position
                         document #(0 0 1)))
                (cell-2 (eikonal.buffer:document-table-cell-position
                         document #(0 1 0))))
           (eikonal.base:session-set-caret session cell-0)
           (check "table：caret 在首格"
                  (pos= document (eikonal.editor.surface:document-surface-caret pane)
                        cell-0))
           (check "table：Tab 由 focus-move 消费"
                  (eikonal.editor.surface:document-surface-focus-move
                   pane :cell :forward))
           (check "table：Tab 移到第二格"
                  (pos= document (eikonal.editor.surface:document-surface-caret pane)
                        cell-1)
                  (format nil "caret=~s"
                          (eikonal.editor.surface:document-surface-caret pane)))
           (check "table：再 Tab 换到下一行首格"
                  (and (eikonal.editor.surface:document-surface-focus-move
                        pane :cell :forward)
                       (pos= document
                             (eikonal.editor.surface:document-surface-caret pane)
                             cell-2)))
           (check "table：Shift-Tab 回上一行末格"
                  (and (eikonal.editor.surface:document-surface-focus-move
                        pane :cell :backward)
                       (pos= document
                             (eikonal.editor.surface:document-surface-caret pane)
                             cell-1)))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 2. 公式方向键：走 inline-object-move / formula-editor-move（MC3）
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:seq #\x #\= 1) :style :inline))
       (document (eikonal.file-io:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "x")
                               (eikonal.document:make-inline-object formula)
                               (eikonal.document:make-text-run "y"))))
       (session (eikonal.base:make-document-session
                 document :backend :tree :mode probe-router-mode))
       (frame (eikonal.editor.surface:open-document-session
               session :title "child focus routing formula")))
  (unwind-protect
       (let ((pane (wait-pane frame)))
         (check "formula surface 就绪" (not (null pane)))
         (let ((eikonal.clim:*application-frame* frame))
           (let* ((state (eikonal.base:session-view-state session))
                  (edit-state (eikonal.math:ensure-formula-edit-state state)))
             (eikonal.base:session-set-caret
              session (eikonal.document:make-document-position 1 0))
             (let ((eikonal.math::*formula-edit-document* document))
               (eikonal.math:formula-editor-focus edit-state formula nil)
               (eikonal.math:formula-editor-focus-child edit-state 0))
             (let* ((caret (eikonal.base:view-state-caret state))
                    (scope (eikonal.base:document-navigable-at
                            document caret :view-state state)))
               (check "formula：结构编辑活跃时位置派生 formula scope"
                      (typep scope 'eikonal.math::formula-navigable))
               (check "formula：scope 声明 :token"
                      (member :token (eikonal.focus:navigable-capabilities scope)
                              :test #'eq))
               (check "formula：GUI Right 走 formula-editor-move"
                      (and (eikonal.editor.surface:document-surface-try-inline-object-move
                            pane :right)
                           (equal '(1)
                                  (eikonal.math:formula-edit-state-path edit-state))))
               (let ((gui-path (eikonal.math:formula-edit-state-path edit-state)))
                 (let ((eikonal.math::*formula-edit-document* document))
                   (eikonal.math:formula-editor-focus edit-state formula '(0) 0))
                 (check "formula：旧入口同步与 GUI 一致"
                        (and (eikonal.math:formula-editor-move edit-state :right)
                             (equal gui-path
                                    (eikonal.math:formula-edit-state-path
                                     edit-state)))))
               (let ((eikonal.math::*formula-edit-document* document))
                 (eikonal.math:formula-editor-focus edit-state formula '(0) 0))
               (check "formula：单行 seq Down 退出并 deactivate"
                      (and (not (eikonal.editor.surface:document-surface-try-inline-object-move
                                 pane :down))
                           (not (eikonal.math:formula-editor-active-p
                                 edit-state))))))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 3. 只读：可定位/移动/选择，编辑拒绝
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.file-io:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "read only"))
                  :read-only t))
       (session (eikonal.base:make-document-session
                 document :backend :tree :read-only t))
       (point (eikonal.document:make-document-position 0 3))
       (cursor (eikonal.base:session-focus-cursor session)))
  (check "只读：document navigable-focus-mode = :read-only"
         (eq :read-only (eikonal.focus:navigable-focus-mode document)))
  (eikonal.base:session-set-caret session point)
  (check "只读：仍可移动 caret"
         (pos= document (eikonal.base:view-state-caret
                         (eikonal.base:session-view-state session))
               point))
  (eikonal.focus:cursor-select
   cursor (eikonal.focus:make-select-operation :kind :anchor :position point))
  (check "只读：仍可选择（anchor 是 cursor 状态）"
         (eikonal.focus:cursor-selection-active-p cursor))
  (handler-case
      (progn
        (eikonal.base:session-edit
         session :insert-text
         :range (eikonal.document:make-document-range point point)
         :nodes (list (eikonal.document:make-text-run "X")))
        (check "只读：编辑被拒绝" nil "session-edit 没有报错"))
    (error () (check "只读：编辑被拒绝" t))))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ 子环境路由探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CHILD-FOCUS-ROUTING-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHILD-FOCUS-ROUTING-FAILED~%") (uiop:quit 1)))
