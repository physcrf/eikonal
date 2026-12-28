;;; check-chat-page-set-node.lisp --- page-set-node 接受 (block ...) 页面短名。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-chat-page-set-node.lisp
;;;
;;; CF1.2：page-node-from-source 之前只认 doc:block，页面短名 (block ...) 求值成块
;;; 页面元素 CONS，page-set-node 报“这个形式没有造出对象或块：CONS”。这里覆盖：
;;;   1. 直接转换 list-item、heading、嵌套块，保留 kind/children/attributes；
;;;   2. 离屏 frame 里通过 agent 的 call-command 入口插入，再 undo 一条；
;;;   3. 公式仍包成 inline-object，文本节点仍明确拒绝。
(cl:in-package #:cl-user)

(defparameter *state*
  (merge-pathnames "eikonal-chat-page-set-node/" (uiop:temporary-directory)))
(defparameter *page* (merge-pathnames "page-set-node.eikon" *state*))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *page*)
(with-open-file (out *page* :direction :output :if-exists :supersede
                          :external-format :utf-8)
  (format out "(preamble :version 1 :requires ())~%(document \"hello\")~%"))

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload (list "eikonal.editor" "eikonal.editor.api"
                      "eikonal.eikon" "eikonal.math")
                :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun node-text (node)
  (and (eq (eikonal.document:node-kind node) :text)
       (eikonal.document:node-text node)))

(defun block-child-texts (node)
  (loop for child in (eikonal.document:node-children node)
        collect (node-text child)))

;;; --- 1. 直接转换页面块。
(let ((node (eikonal.editor.surface:page-node-from-source
             "(block :list-item (list \"x\"))")))
  (check "页面列表项块转为 DOC:BLOCK"
         (and (eq (eikonal.document:node-kind node) :block)
              (eq (eikonal.document:node-block-kind node) :list-item)
              (equal (block-child-texts node) '("x")))
         (format nil "kind=~s block-kind=~s children=~s"
                 (eikonal.document:node-kind node)
                 (eikonal.document:node-block-kind node)
                 (block-child-texts node))))

(let ((node (eikonal.editor.surface:page-node-from-source
             "(block :heading (list \"Title\") :attributes (:level 1))")))
  (check "heading 块保留属性和文本"
         (and (eq (eikonal.document:node-block-kind node) :heading)
              (equal (eikonal.document:node-attributes node) '(:level 1))
              (equal (block-child-texts node) '("Title")))
         (format nil "block-kind=~s attrs=~s children=~s"
                 (eikonal.document:node-block-kind node)
                 (eikonal.document:node-attributes node)
                 (block-child-texts node))))

(let* ((node (eikonal.editor.surface:page-node-from-source
              "(block :list-item (list (block :list-item (list \"inner\"))))"))
       (outer-children (eikonal.document:node-children node))
       (inner (first outer-children)))
  (check "嵌套块递归转换"
         (and (eq (eikonal.document:node-kind node) :block)
              (eq (eikonal.document:node-block-kind node) :list-item)
              (eql 1 (length outer-children))
              (eq (eikonal.document:node-kind inner) :block)
              (eq (eikonal.document:node-block-kind inner) :list-item)
              (equal (block-child-texts inner) '("inner")))
         (format nil "children=~s" outer-children)))

(check "公式仍为 inline-object"
       (let ((node (eikonal.editor.surface:page-node-from-source
                    "(math (seq \"x\"))"
                    :requires (list "eikonal.math"))))
         (and (eq (eikonal.document:node-kind node) :inline-object)
              (typep (eikonal.document:node-object node)
                     'eikonal.math:formula)))
       (format nil "~s" (eikonal.document:node-kind
                         (eikonal.editor.surface:page-node-from-source
                          "(math (seq \"x\"))"
                          :requires (list "eikonal.math")))))

(check "文本节点仍被拒绝且提示下一步"
       (handler-case
           (progn
             (eikonal.editor.surface:page-node-from-source "\"plain text\"")
             nil)
         (error (condition)
           (let ((text (princ-to-string condition)))
             (and (search "文本" text)
                  (search "editor-act" text)
                  (search "edit" text)))))
       "text-node")

;;; --- 2. 离屏 frame 的 agent 入口：call-command -> page-set-node -> undo。
(defvar *frame* nil)
(defvar *process* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-open :command-table global-table)
    ((path 'string))
  (open-path path))
(cl:in-package #:cl-user)

(defun call-command (name &optional argument)
  (eikonal.editor.platform:platform-call-command
   name (if argument (list argument) '()) :frame *frame*))

(defun document-snapshot ()
  (eikonal.editor.platform::editor-call-on-frame
   *frame*
   (lambda ()
     (let* ((pane (eikonal.editor.base:frame-main-surface-pane *frame*))
            (session (and pane
                          (eikonal.editor.surface:document-surface-session pane)))
            (document (and session
                           (eikonal.editor.base::session-document session))))
       (list :count (and document
                         (eikonal.document:document-node-count document))
             :kinds (and document
                         (loop for index below
                               (eikonal.document:document-node-count document)
                               collect (eikonal.document:node-kind
                                        (eikonal.document:document-node-at
                                         document index))))
             :first (and document
                         (let ((node (eikonal.document:document-node-at
                                      document 0)))
                           (and node
                                (list :kind (eikonal.document:node-kind node)
                                      :block-kind
                                      (and (eq (eikonal.document:node-kind node)
                                               :block)
                                           (eikonal.document:node-block-kind node))
                                      :children
                                      (and (eq (eikonal.document:node-kind node)
                                               :block)
                                           (block-child-texts node)))))))))))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat page set node"))
       (check "离屏 editor frame 起来"
              (loop repeat 9000
                    until (and *frame* (eikonal.editor.api:editor-window *frame*))
                    do (sleep 0.01)
                    finally (return (and *frame*
                                         (eikonal.editor.api:editor-window *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* (list 'eikonal.editor.base::com-probe-open (namestring *page*)))
       (loop repeat 600
             until (let ((description
                           (ignore-errors
                             (eikonal.editor.chat:editor-page-description *frame*))))
                     (and description
                          (string= (namestring (getf description :path))
                                   (namestring *page*))))
             do (sleep 0.02))
       (sleep 0.2)
       (let ((before (document-snapshot)))
         (check "初始页面只有文本节点"
                (and (eql 1 (getf before :count))
                     (equal (getf before :kinds) '(:text)))
                (format nil "~s" before))
         ;; 第一步：插入列表项，然后一次 undo。
         (let ((result (call-command "page-set-node"
                                     "+0 (block :list-item (list \"x\"))")))
           (declare (ignore result))
           (let ((after (document-snapshot)))
             (check "agent 入口插入 list-item 块"
                    (and (eql 2 (getf after :count))
                         (equal (getf after :kinds) '(:block :text))
                         (eq (getf (getf after :first) :block-kind) :list-item)
                         (equal (getf (getf after :first) :children) '("x")))
                    (format nil "~s" after))
             (call-command "undo")
             (let ((undo (document-snapshot)))
               (check "一次 undo 撤回块插入"
                      (and (eql 1 (getf undo :count))
                           (equal (getf undo :kinds) '(:text)))
                      (format nil "~s" undo)))))
         ;; 第二步：heading + 嵌套块。
         (call-command "page-set-node"
                       "+0 (block :heading (list \"Title\") :attributes (:level 1))")
         (call-command "page-set-node"
                       "+1 (block :list-item (list (block :list-item (list \"inner\"))))")
         (let ((after (document-snapshot)))
           (check "agent 入口插入 heading 与嵌套块"
                  (and (eql 3 (getf after :count))
                       (equal (getf after :kinds) '(:block :block :text)))
                  (format nil "~s" after)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(ignore-errors (uiop:delete-directory-tree *state* :validate t))

(format t "~&@@@ CHAT-PAGE-SET-NODE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ CHAT-PAGE-SET-NODE-~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
