;;; check-structure-read-only.lisp --- DF1.4d: 结构化写路径也必须过只读门。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-structure-read-only.lisp
;;;
;;; 结构命令（标题升降/列表缩进/块移动/代码语言）直接改 document 节点，不走
;;; SESSION-EDIT；但命令在 global-table，只读页面也能从 M-x 调。这里验证
;;; REPLACE-TOP-LEVEL-BLOCK / MOVE-TOP-LEVEL-BLOCK 与 SESSION-EDIT 共用同一个
;;; PAGE-READ-ONLY-P 门，read-only 时拒绝且 document 不变。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun wait-pane (frame)
  (loop repeat 200
        for pane = (eikonal.editor.base::document-editor-editor-pane frame)
        when (and pane
                  (eikonal.editor.surface:document-surface-session pane)
                  (eikonal.editor.surface:document-surface-layout pane))
          return pane
        do (sleep 0.02)))

(defun heading-block (text)
  (eikonal.document:make-block
   :heading (list (eikonal.document:make-text-run text))
   :attributes (list :level 2)))

(defun read-only-error-p (condition)
  (and (typep condition 'eikonal.base:document-operation-not-allowed)
       (eq :document.read-only
           (eikonal.base:document-operation-not-allowed-capability condition))))

(let* ((document (eikonal.file-io:make-tree-document
                  :nodes (list (heading-block "First")
                               (eikonal.document:make-line-break)
                               (heading-block "Second"))
                  :read-only t))
       (session (eikonal.base:make-document-session
                 document :backend :tree :read-only t))
       (frame (eikonal.editor.surface:open-document-session
               session :title "structure read-only")))
  (unwind-protect
       (let ((pane (wait-pane frame)))
         (check "只读 structure frame 就绪"
                (and pane (eikonal.base:page-read-only-p session)))
         (let ((eikonal.clim:*application-frame* frame)
               (first (eikonal.document:document-node-at document 0))
               (revision (eikonal.document:document-revision document)))
           (handler-case
               (progn
                 (eikonal.editor.surface:change-heading-level first 1)
                 (check "只读标题升降被拒绝" nil "没有报错"))
             (eikonal.base:document-operation-not-allowed (condition)
               (check "只读标题升降被拒绝" (read-only-error-p condition)
                      (format nil "capability=~s"
                              (eikonal.base:document-operation-not-allowed-capability
                               condition))))
             (error (condition)
               (check "只读标题升降被拒绝" nil (princ-to-string condition))))
           (check "只读标题升降不改 revision"
                  (= revision (eikonal.document:document-revision document)))
           (check "只读标题升降不改节点"
                  (and (eq first (eikonal.document:document-node-at document 0))
                       (= 2 (eikonal.editor.surface:heading-level first))))
           (handler-case
               (progn
                 (eikonal.editor.surface:move-top-level-block first :down)
                 (check "只读块移动被拒绝" nil "没有报错"))
             (eikonal.base:document-operation-not-allowed (condition)
               (check "只读块移动被拒绝" (read-only-error-p condition)
                      (format nil "capability=~s"
                              (eikonal.base:document-operation-not-allowed-capability
                               condition))))
             (error (condition)
               (check "只读块移动被拒绝" nil (princ-to-string condition))))
           (check "只读块移动不改 revision"
                  (= revision (eikonal.document:document-revision document)))
           (check "只读块移动不改顺序"
                  (eq first (eikonal.document:document-node-at document 0)))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)))

;;; 只读页的 undo/redo 策略：undo 允许（回退不是新写），redo 拒绝。
(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "abc"))))
       (session (eikonal.base:make-document-session
                 document :backend :tree))
       (point (eikonal.document:make-document-position 0 0)))
  (eikonal.base:session-set-caret session point)
  (eikonal.base:session-edit
   session :insert-text
   :range (eikonal.document:make-document-range point point)
   :nodes (list (eikonal.document:make-text-run "X")))
  (setf (eikonal.base:session-read-only-p session) t)
  (check "只读 session undo 被允许"
         (and (eikonal.base:session-undo session)
              (string= "abc" (eikonal.document:document-plain-text document))))
  (check "只读 session redo 被拒绝"
         (and (null (eikonal.base:session-redo session))
              (string= "abc" (eikonal.document:document-plain-text document)))))

(format t "~&@@@ 结构只读写门探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
