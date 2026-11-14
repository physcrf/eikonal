;;; 平台查询面审计：命令/模式/缓冲区/选区/节点/文档的数据与工具接线。
;;;
;;;   sbcl --non-interactive --load check-platform-query.lisp
;;;
;;; 分两段：
;;;   1. 数据段（无 frame）：命令、where-is、模式、文档摘要、节点；
;;;      同源：平台结果 == help-data 的直接结果。
;;;   2. 接线段（假桥 + minimal 树）：8 个 editor-* 工具注册并渲染。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

;;; ---------------------------------------------------------------------------
;;; 1. 数据段
;;; ---------------------------------------------------------------------------

(let ((find-file (eikonal.api:platform-command "find-file")))
  (check "platform-command 找得到 find-file"
         (and find-file (string= "find-file" (getf find-file :name))))
  (check "find-file 显示名是 Find file"
         (string= "Find file" (getf find-file :display))
         (getf find-file :display))
  (check "find-file 的按键含 C-x C-f"
         (member "C-x C-f" (getf find-file :keys) :test #'string=)
         (getf find-file :keys))
  (check "platform-command 拒绝内部命令"
         (null (eikonal.api:platform-command "com-find-file"))))

(check "声明过的 undo 可调用"
       (eq :yes (getf (eikonal.api:platform-command "undo") :agent-callable)))
(check "声明过的 undo 标 :declared t"
       (eq t (getf (eikonal.api:platform-command "undo") :declared)))
(check "没声明的 find-file 不可调用"
       (eq :no (getf (eikonal.api:platform-command "find-file") :agent-callable)))
(check "没声明的 find-file 标 :declared nil"
       (null (getf (eikonal.api:platform-command "find-file") :declared)))
;; LM1-A：策略只读命令元数据，不再有第二张白名单表。
(check "platform 没有硬编码白名单表"
       (null (ignore-errors
               (symbol-value 'eikonal.editor.base::*platform-command-policy*))))
(check "revert-buffer 要审批且是条件调用"
       (let ((row (eikonal.api:platform-command "revert-buffer")))
         (and (eq :ask (getf row :approval))
              (eq :conditional (getf row :agent-callable)))))
(check "save-buffer 是条件调用但不问"
       (let ((row (eikonal.api:platform-command "save-buffer")))
         (and (eq :never (getf row :approval))
              (eq :conditional (getf row :agent-callable)))))
(check "非白名单命令的调用被拒"
       (handler-case
           (progn (eikonal.api:platform-call-command "find-file" '() :frame nil) nil)
         (error (condition)
           (search "COMMAND_NOT_AGENT_CALLABLE" (princ-to-string condition)))))
(check "白名单命令没有窗口时报错"
       (handler-case
           (progn (eikonal.api:platform-call-command "undo" '() :frame nil) nil)
         (error (condition)
           (search "窗口" (princ-to-string condition)))))

(let ((rows (eikonal.api:platform-commands)))
  (check "platform-commands 覆盖全部用户命令（> 50）" (> (length rows) 50)
         (format nil "~d" (length rows)))
  (check "platform-commands 按名字排序"
         (equal (mapcar (lambda (row) (getf row :name)) rows)
                (sort (mapcar (lambda (row) (getf row :name)) rows)
                      #'string-lessp)))
  (check "filter 生效"
         (let ((filtered (eikonal.api:platform-commands :filter "save")))
           (and filtered
                (every (lambda (row)
                         (or (search "save" (getf row :name) :test #'char-equal)
                             (search "save" (getf row :display) :test #'char-equal)))
                       filtered)))))

(let ((where (eikonal.api:platform-where-is "C-x C-f")))
  (check "where-is C-x C-f → find-file"
         (and where (string= "find-file" (getf where :command)))
         (and where (getf where :command))))
(let ((where (eikonal.api:platform-where-is "c-x c-s")))
  (check "where-is 大小写不敏感且空格规范"
         (and where (string= "save-buffer" (getf where :command)))
         (and where (getf where :command))))
(check "where-is 未知键返回 NIL"
       (null (eikonal.api:platform-where-is "C-c C-q")))

(let ((modes (eikonal.api:platform-modes)))
  (check "platform-modes 非空" (and modes (> (length modes) 5))
         (format nil "~d" (length modes)))
  (check "platform-modes 每项有 name"
         (every (lambda (row) (getf row :name)) modes)))

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (state (eikonal.api:platform-buffer-state buffer)))
  (check "platform-buffer-state 是 plist"
         (and (listp state) (member :modified state)))
  (check "未命名缓冲区没有 path"
         (null (getf state :path))))

(let* ((document (eikonal.document:make-text-document "abc"))
       (summary (eikonal.api:platform-document-summary document)))
  (check "document-summary 节点数 > 0"
         (and summary (> (getf summary :nodes) 0))
         (and summary (format nil "~d" (getf summary :nodes))))
  (check "document-summary 的 kinds 非空"
         (getf summary :kinds)))

;;; 脏标记不能只看 buffer：tree document（.eikon）没有 cluffer 正文，
;;; BUFFER-MODIFIED-P 会报错并被 IGNORE-ERRORS 吞成 NIL。用最小 tree document
;;; 验「干净 / 改过」两态，别再让「dirty state」工具字段静默常假。
(let* ((format (eikonal.base::%make-document-format
                :name "probe" :types '("probe")
                :form-function #'eikonal.document:document-plain-text))
       (document (eikonal.base:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "abc"))
                  :format format)))
  (eikonal.base:tree-document-note-saved document)
  (check "tree document 刚载入时不脏"
         (null (getf (eikonal.api:platform-document-summary document) :modified)))
  (eikonal.document:document-insert
   document (eikonal.document:document-end-position document)
   (list (eikonal.document:make-text-run "d")))
  (check "tree document 改过之后是脏的"
         (getf (eikonal.api:platform-document-summary document) :modified)))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) "abc")
  (eikonal.base:note-buffer-saved buffer)
  (check "buffer document 存盘后不脏"
         (null (getf (eikonal.api:platform-document-summary buffer) :modified)))
  (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) "d")
  (check "buffer document 改过之后是脏的"
         (getf (eikonal.api:platform-document-summary buffer) :modified))
  (check "document-summary 带 buffer revision"
         (= (eikonal.document:document-revision buffer)
            (getf (eikonal.api:platform-document-summary buffer) :revision))
         (format nil "~s" (eikonal.api:platform-document-summary buffer))))

(let* ((document (eikonal.document:make-text-document "abc"))
       (revision (eikonal.document:document-revision document)))
  (check "document-summary 带 tree document revision"
         (and (= revision
                 (getf (eikonal.api:platform-document-summary document) :revision))
              (integerp revision))
         (format nil "~s" (eikonal.api:platform-document-summary document))))

(let* ((document (eikonal.document:make-text-document "abc"))
       (node (eikonal.api:platform-node-at document 0 0)))
  (check "node-at 返回 kind"
         (and node (getf node :kind))
         (and node (getf node :kind)))
  (check "node-at 返回 offset"
         (and node (= 0 (getf node :offset)))))

;;; 内省不再探 math 包：对象自己通过 DOCUMENT-OBJECT-DETAILS 给字段。
(defclass audit-details-object () ())

(defmethod eikonal.document:document-object-kind ((object audit-details-object))
  :audit-details)

(defmethod eikonal.document:document-object-details
    ((object audit-details-object) &key offset)
  (declare (ignore object))
  (list :audit-offset offset))

(let* ((object (make-instance 'audit-details-object))
       (document
         (eikonal.document:make-simple-document
          :nodes (list (eikonal.document:make-inline-object object))))
       (node (eikonal.api:platform-node-at document 0 7)))
  (check "node-at 带 object-kind"
         (eq :audit-details (getf node :object-kind))
         (getf node :object-kind))
  (check "node-at 并入 document-object-details"
         (= 7 (getf node :audit-offset))
         (getf node :audit-offset)))

;;; 同源：平台结果 == help-data 的直接结果（10 条命令）
(dolist (name '("find-file" "save-buffer" "comment-line" "undo" "redo"
                "split-window" "set-mode" "toggle-read-only"
                "delete-window" "delete-other-windows"))
  (let* ((row (eikonal.api:platform-command name))
         (symbol (eikonal.editor.base::help-find-symbol name :kind :function)))
    (check (format nil "同源：~a 的显示名" name)
           (and row (equal (getf row :display)
                           (eikonal.editor.base::help-command-display-name symbol))))
    (check (format nil "同源：~a 的按键" name)
           (and row
                (equal (getf row :keys)
                       (mapcar (lambda (binding)
                                 (eikonal.editor.base::help-sequence-string
                                  (eikonal.editor.base::help-binding-sequence binding)))
                               (eikonal.editor.base::help-command-bindings symbol)))))
    (check (format nil "同源：~a 的来源" name)
           (and row (equal (getf row :source)
                           (eikonal.editor.base::command-source-string symbol))))))

;;; ---------------------------------------------------------------------------
;;; 2. 接线段：假桥 → 8 个工具
;;; ---------------------------------------------------------------------------

(defparameter *row*
  (list :name "find-file" :display "Find file" :keys '("C-x C-f")
        :source "/tmp/files.lisp" :line 42 :visibility :user :doc "Open a file."
        :approval :never :agent-callable :yes :safety :write :undo-group nil))

(defun fake-query (op args)
  (case op
    (:commands (list *row*))
    (:command (let ((row (copy-list *row*)))
                (when (string= (getf args :name) "revert-buffer")
                  (setf (getf row :name) "revert-buffer"
                        (getf row :approval) :ask
                        (getf row :agent-callable) :conditional))
                row))
    (:call-command (list :command "undo" :undo-group nil))
    (:where-is (list :sequence "C-x C-f" :command "find-file" :display "Find file"))
    (:modes (list (list :name "text-mode" :doc "Plain text.")))
    (:buffer (list :name "scratch" :path nil :modified t
                   :major-mode "text-mode" :minor-modes '("read-only")))
    (:selection (list :buffer "scratch" :point (list 0 0) :selection nil :mark nil))
    (:node-at-point (list :index 2 :offset 0 :kind :text :type 'text-run :text "hello"))
    (:document (list :nodes 3 :objects 0 :kinds '((:text . 3)) :modified nil
                     :revision 9
                     :full nil :truncated nil :node-list nil))
    (:page (list :path "/tmp/fake-page.png" :page 1 :dpi 96))
    (:lisp-describe (list :name "car" :kind :function :package "COMMON-LISP"
                          :arglist "(X)" :documentation "First of a list."))
    (:lisp-arglist (list :name "car" :arglist "(X)"))
    (:lisp-callers (list :name "foo" :count 1 :truncated nil
                         :callers (list (list :name "bar" :path "/tmp/x.lisp" :line 3))))
    (:lisp-macroexpand (list :form "(when x 1)" :expanded "(if x 1)" :expanded-p t))
    (:lisp-class (list :name "foo" :superclasses '("bar") :slots '("a")
                       :documentation "A class."))
    (:lisp-system (list :implementation "SBCL" :version "2.6.0"
                        :packages 10 :systems '("eikonal")))
    (:lisp-compile (list :form "(defun f (x) x)" :value "f"))
    (:lisp-eval (list :form "(+ 1 2)" :value "3"))
    (:lisp-load-system (list :system "eikonal.typesetting" :version "0.3.0"))
    (:lisp-build (list :system "eikonal.editor" :ok t :exit 0 :output "BUILD-OK"))
    (:lisp-load-file (list :file "/tmp/x.lisp" :forms 2
                           :definitions '("foo") :generation 3))
    (:lisp-generation (list :generation 2 :cold-p nil
                            :loads (list (list :kind :file :name "/tmp/x.lisp"))))
    (otherwise nil)))

(setf eikonal.chat:*editor-bridge*
      (eikonal.chat:make-editor-bridge
       :list-buffers (lambda () '())
       :read-buffer (lambda (name) (declare (ignore name)) nil)
       :current-buffer (lambda () nil)
       :query #'fake-query))

(defparameter *config*
  (eikonal.harness.boot.minimal:resolve-config (list :workspace "/tmp")))
(defparameter *ctx* (eikonal.harness.boot.minimal:boot-tree *config*))
(defparameter *registry*
  (cordis:context-get *ctx* eikonal.harness.core.tools:+tool-runtime-service-name+))
(defparameter *signal* (eikonal.harness.util.timeout:make-abort-signal))

(defun run-tool (name &optional arguments)
  (eikonal.harness.core.tools:tool-runtime-execute
   *registry*
   (list :call-id (format nil "platform-probe-~a" name)
         :name name
         :arguments (or arguments eikonal.harness.util.json:+empty-object+)
         :signal *signal*)))

(defun tool-text (name &optional arguments)
  (princ-to-string (run-tool name arguments)))

(unwind-protect
     (progn
       (eikonal.chat.harness::%install-editor-tools *ctx*)
       ;; AM1：27 个平台工具按四档分组。注册集合是各档允许集的并集；
       ;; :runtime-dev = :editor-act ∪ :runtime-read + 5 个写工具（§3.1）。
       (let* ((by-mode
                '((:editor-read
                   "editor-buffers" "editor-read" "editor-commands" "editor-command"
                   "editor-where-is" "editor-modes" "editor-mode" "editor-selection"
                   "editor-node-at-point" "editor-document" "editor-page")
                  (:editor-act
                   "editor-buffers" "editor-read" "editor-commands" "editor-command"
                   "editor-where-is" "editor-modes" "editor-mode" "editor-selection"
                   "editor-node-at-point" "editor-document" "editor-page"
                   "editor-edit" "editor-call-command" "editor-undo" "editor-redo")
                  (:runtime-read
                   "editor-buffers" "editor-read" "editor-commands" "editor-command"
                   "editor-where-is" "editor-modes" "editor-mode" "editor-selection"
                   "editor-node-at-point" "editor-document" "editor-page"
                   "lisp-describe" "lisp-arglist" "lisp-callers" "lisp-macroexpand"
                   "lisp-class" "lisp-system" "lisp-generation")
                  (:runtime-dev
                   "editor-buffers" "editor-read" "editor-commands" "editor-command"
                   "editor-where-is" "editor-modes" "editor-mode" "editor-selection"
                   "editor-node-at-point" "editor-document" "editor-page"
                   "editor-edit" "editor-call-command" "editor-undo" "editor-redo"
                   "lisp-describe" "lisp-arglist" "lisp-callers" "lisp-macroexpand"
                   "lisp-class" "lisp-system" "lisp-generation"
                   "lisp-compile" "lisp-eval" "lisp-load-system" "lisp-load-file"
                   "lisp-build")))
              (expected-counts '((:editor-read . 11) (:editor-act . 15)
                                 (:runtime-read . 18) (:runtime-dev . 27)))
              (all (remove-duplicates
                    (loop for entry in by-mode append (cdr entry))
                    :test #'equal)))
         (check "四档合计 27 个平台工具（去重）"
                (= 27 (length all))
                (format nil "~d" (length all)))
         (dolist (mode by-mode)
           (let ((expected (cdr (assoc (car mode) expected-counts))))
             (check (format nil "~a 允许集 = §3.1 的 ~d 个，且全部注册成功"
                            (car mode) expected)
                    (and (= expected (length (cdr mode)))
                         (every (lambda (name)
                                  (eikonal.harness.core.tools:tool-runtime-get
                                   *registry* name nil))
                                (cdr mode))))))
         (dolist (name all)
           (check (format nil "~a 注册进了工具运行时" name)
                  (not (null (eikonal.harness.core.tools:tool-runtime-get
                              *registry* name nil))))))
       (check "editor-commands 渲染命令行"
              (search "find-file" (tool-text "editor-commands" '("filter" ""))))
       (check "editor-command 渲染文档"
              (search "Open a file." (tool-text "editor-command" '("name" "find-file"))))
       (check "editor-where-is 渲染命令"
              (search "find-file" (tool-text "editor-where-is" '("sequence" "C-x C-f"))))
       (check "editor-modes 渲染模式"
              (search "text-mode" (tool-text "editor-modes"))
              (tool-text "editor-modes"))
       (check "editor-mode 渲染当前模式"
              (search "text-mode" (tool-text "editor-mode"))
              (tool-text "editor-mode"))
       (check "editor-selection 渲染光标"
              (search "0, 0" (tool-text "editor-selection"))
              (tool-text "editor-selection"))
       (check "editor-node-at-point 渲染节点"
              (search "hello" (tool-text "editor-node-at-point"))
              (tool-text "editor-node-at-point"))
       (check "editor-document 渲染计数"
              (search "节点 3" (tool-text "editor-document"))
              (tool-text "editor-document"))
       (check "editor-document 渲染 revision"
              (search "revision 9" (tool-text "editor-document"))
              (tool-text "editor-document"))
       (check "editor-call-command 渲染成功"
              (search "已执行 undo"
                      (tool-text "editor-call-command" '("name" "undo")))
              (tool-text "editor-call-command" '("name" "undo")))
       (check "lisp-describe 渲染 arglist"
              (search "(X)" (tool-text "lisp-describe" '("name" "car"))))
       (check "lisp-callers 渲染调用方"
              (search "bar" (tool-text "lisp-callers" '("name" "foo"))))
       (check "lisp-macroexpand 渲染 IF"
              (search "(if x 1)" (tool-text "lisp-macroexpand" '("form" "(when x 1)"))))
       (check "lisp-class 渲染父类"
              (search "bar" (tool-text "lisp-class" '("name" "foo"))))
       (check "lisp-build 渲染成功"
              (search "成功" (tool-text "lisp-build" '("system" "eikonal.editor"))))
       (let ((text (tool-text "lisp-eval" '("form" "(+ 1 2)"))))
         (check "lisp-eval 在无审批人时被拒"
                (or (search "继续吗" text)
                    (search "EIKONAL_AGENT_RUNTIME_WRITE" text))
                text))
       (let ((text (tool-text "lisp-load-system" '("system" "eikonal.typesetting"))))
         (check "lisp-load-system 在无审批人时被拒"
                (or (search "继续吗" text)
                    (search "EIKONAL_AGENT_RUNTIME_WRITE" text))
                text))
       (let ((text (tool-text "lisp-load-file" '("file" "/tmp/x.lisp"))))
         (check "lisp-load-file 在无审批人时被拒"
                (or (search "继续吗" text)
                    (search "EIKONAL_AGENT_RUNTIME_WRITE" text))
                text))
       (check "lisp-generation 渲染代际"
              (search "第 2 代" (tool-text "lisp-generation"))
              (tool-text "lisp-generation"))
       (check "审批门对 lisp-eval 返回 :ask"
              (let ((old (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE")))
                (unwind-protect
                     (progn
                       (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1")
                       (eq :ask
                           (getf (eikonal.chat.harness::%editor-command-gate
                                  (list :name "lisp-eval" :arguments (list "form" "(+ 1 2)"))
                                  (lambda () (list :kind :allow)))
                                 :kind)))
                  (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") (or old "")))))
       (check "审批门对 lisp-compile 返回 :ask"
              (let ((old (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE")))
                (unwind-protect
                     (progn
                       (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1")
                       (eq :ask
                           (getf (eikonal.chat.harness::%editor-command-gate
                                  (list :name "lisp-compile" :arguments (list "form" "(defun f () 1)"))
                                  (lambda () (list :kind :allow)))
                                 :kind)))
                  (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") (or old "")))))
       (check "部署闸关着时 live 写直接拒绝、不弹审批"
              (let ((old (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE")))
                (unwind-protect
                     (progn
                       (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "0")
                       (eq :deny
                           (getf (eikonal.chat.harness::%editor-command-gate
                                  (list :name "lisp-eval" :arguments (list "form" "(+ 1 2)"))
                                  (lambda () (list :kind :allow)))
                                 :kind)))
                  (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") (or old "")))))
       (check "lisp-system 渲染 SBCL"
              (search "SBCL" (tool-text "lisp-system")))
       (check "editor-undo 渲染成功"
              (search "已撤销" (tool-text "editor-undo")))
       (check "editor-redo 渲染成功"
              (search "已重做" (tool-text "editor-redo")))
       (check "审批门对 revert-buffer 返回 :ask"
              (eq :ask
                  (getf (eikonal.chat.harness::%editor-command-gate
                         (list :name "editor-call-command"
                               :arguments (list "name" "revert-buffer"))
                         (lambda () (list :kind :allow)))
                        :kind)))
       (check "审批门对 undo 放行"
              (eq :allow
                  (getf (eikonal.chat.harness::%editor-command-gate
                         (list :name "editor-call-command"
                               :arguments (list "name" "undo"))
                         (lambda () (list :kind :allow)))
                        :kind)))
       (check "editor-page 渲染路径"
              (search "/tmp/fake-page.png"
                      (tool-text "editor-page" '("pdf" "/tmp/paper.pdf")))
              (tool-text "editor-page" '("pdf" "/tmp/paper.pdf")))))

;;; ---------------------------------------------------------------------------
;;; 3. 线程策略：哪些查询必须在 frame 线程上跑
;;; ---------------------------------------------------------------------------
;;; 回合线程调用 EDITOR-QUERY；GUI 的桥只把这张表里的 op 包进 EDITOR-CALL-ON-FRAME。
;;; 少一个（以前连 :buffer 都不包）就会在回合线程上读 Cluffer/document。

(dolist (op '(:commands :command :where-is :modes :buffer :selection
              :node-at-point :document :inspect))
  (check (format nil "~a 是 frame 局部查询" op)
         (eikonal.editor.base::platform-frame-local-op-p op)))
(dolist (op '(:page :call-command :runtime-available :lisp-eval))
  (check (format nil "~a 不在这里包（有自己的交接/耗时路径）" op)
         (not (eikonal.editor.base::platform-frame-local-op-p op))))

(unless (report-audit :label "平台查询")
  (uiop:quit 1))
(format t "~&@@@ PLATFORM-QUERY-OK~%")
(finish-output)
