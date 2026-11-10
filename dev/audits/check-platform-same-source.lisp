;;; 平台自省同源审计（LM1-B）：platform-* 与 help-data / base 直读逐字段相等。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-platform-same-source.lisp
;;;
;;; 三段：
;;;   1. 数据段：**全部**用户命令（显示名/按键/来源/行/文档/可见性/策略字段）、
;;;      全部注册模式、3 种缓冲区、文档摘要（默认不返回全树）。
;;;   2. 帧段：selection 与 session view state、node-at-point 与 node-at 相等。
;;;   3. 契约段：每个结果都带整数 `:schema-version`；harness 渲染层只消费字段，
;;;      没有从渲染文本反解析的路径。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

;;; ---------------------------------------------------------------------------
;;; 1. 数据段
;;; ---------------------------------------------------------------------------

(defparameter +schema+ eikonal.editor.base::+platform-schema-version+)

(defun schema-ok-p (row)
  (and (listp row)
       (integerp (getf row :schema-version))
       (= +schema+ (getf row :schema-version))))

(defun help-row-fields (symbol)
  "help-data 的直接结果，按 `PLATFORM-COMMAND-PLIST` 的字段名给出。"
  (list :name (string-downcase (symbol-name symbol))
        :display (eikonal.editor.base::help-command-display-name symbol)
        :keys (mapcar (lambda (binding)
                        (eikonal.editor.base::help-sequence-string
                         (eikonal.editor.base::help-binding-sequence binding)))
                      (eikonal.editor.base::help-command-bindings symbol))
        :source (eikonal.editor.base::command-source-string symbol)
        :line (eikonal.editor.base::help-command-source-line symbol)
        :doc (documentation symbol 'function)
        :visibility (eikonal.editor.base::command-visibility symbol)
        :user-command-p (not (null (eikonal.editor.base::user-command-p symbol)))))

(defparameter *command-rows* (eikonal.api:platform-commands))

(let* ((rows *command-rows*)
       (mismatches '()))
  (check "platform-commands 覆盖全部用户命令（> 50）"
         (> (length rows) 50)
         (format nil "~d" (length rows)))
  (dolist (row rows)
    (let* ((name (getf row :name))
           (symbol (eikonal.editor.base::help-find-symbol name :kind :function))
           (expected (and symbol (help-row-fields symbol))))
      (unless (and expected
                   (loop for (key value) on expected by #'cddr
                         always (equal value (getf row key))))
        (push name mismatches))))
  (check "全部用户命令的 显示名/按键/来源/行/文档/可见性 与 help-data 逐字段相等"
         (null mismatches)
         (format nil "~d 条不一致：~s" (length mismatches) (subseq mismatches 0 (min 5 (length mismatches)))))
  (check "每条命令都带整数 :schema-version"
         (every #'schema-ok-p rows))
  (check "每条命令都带策略字段与 :declared"
         (every (lambda (row)
                  (and (member (getf row :safety) '(:read :write :destructive))
                       (member (getf row :approval) '(:never :ask))
                       (member (getf row :agent-callable) '(:yes :no :conditional))
                       (member (getf row :declared) '(t nil))))
                rows)))

;;; `platform-command` 与 `platform-commands` 的同一行相等（固定 30 条）。
(dolist (name (subseq (mapcar (lambda (row) (getf row :name)) *command-rows*) 0 30))
  (let ((one (eikonal.api:platform-command name))
        (listed (find name *command-rows*
                      :key (lambda (row) (getf row :name)) :test #'string=)))
    (check (format nil "platform-command(~a) 与列表行相等" name)
           (equal one listed))))

;;; where-is：命中结果里的显示名/来源必须与那条命令自己的行一致。
;;; where-is 每次都要扫全表；抽查前 12 条有键绑定的命令就够测同源。
(let ((checked 0))
  (dolist (row (subseq *command-rows* 0 (min 40 (length *command-rows*))))
    (let ((key (first (getf row :keys))))
      (when key
        (let ((where (eikonal.api:platform-where-is key)))
          (when where
            (incf checked)
            (let ((target (eikonal.api:platform-command (getf where :command))))
              (unless (and target
                           (equal (getf where :display) (getf target :display))
                           (equal (getf where :source) (getf target :source))
                           (schema-ok-p where))
                (check (format nil "where-is(~a) 的字段与命令行不同源" key) nil
                       (format nil "~s" where)))))))))
  (check "where-is 覆盖了有键绑定的命令" (> checked 10)
         (format nil "~d" checked)))

;;; 模式：platform-modes 的每一行 == 注册表直读。
(defun expected-mode-rows ()
  (mapcar (lambda (mode)
            (list :schema-version +schema+
                  :name (or (ignore-errors (eikonal.base:mode-name mode))
                            (ignore-errors (class-name (class-of mode))))
                  :class (ignore-errors (class-name (class-of mode)))
                  ;; 2026-11-11 Q3-G4：模式文档改读模式对象的槽（之前读名字符号的
                  ;; function 文档，8 个模式全是 NIL）。
                  :doc (or (eikonal.base:mode-documentation mode)
                           (eikonal.base:mode-description mode))
                  :command-table (ignore-errors
                                   (eikonal.base:mode-command-table mode))))
          (eikonal.base:all-registered-modes)))

(let* ((actual (eikonal.api:platform-modes))
       (expected (expected-mode-rows)))
  (check "platform-modes 非空（> 5）" (> (length actual) 5)
         (format nil "~d" (length actual)))
  (check "全部模式的 名字/类/文档/命令表 与注册表逐字段相等"
         (equal actual expected)
         (format nil "~d vs ~d" (length actual) (length expected)))
  (check "每个模式行都带 :schema-version"
         (every #'schema-ok-p actual)))

;;; 缓冲区：3 种（空/命名带路径/有内容 + 模式）。
(defun expected-buffer-state (buffer)
  (list :schema-version +schema+
        :name (ignore-errors (eikonal.esclados.utils:name buffer))
        :path (let ((path (ignore-errors (eikonal.esclados.buffer:filepath buffer))))
                (and path (namestring path)))
        :modified (not (null (ignore-errors
                               (eikonal.base:buffer-modified-p buffer))))
        :format (ignore-errors (eikonal.base:buffer-file-format buffer))
        :major-mode (let ((mode (ignore-errors (eikonal.base:buffer-mode buffer))))
                      (and mode (ignore-errors (eikonal.base:mode-name mode))))
        :minor-modes (mapcar (lambda (mode)
                               (or (ignore-errors (eikonal.base:mode-name mode))
                                   mode))
                             (ignore-errors
                               (eikonal.base:active-minor-modes buffer)))))

(let* ((empty (eikonal.base:make-empty-standard-buffer))
       (named (eikonal.base:make-empty-standard-buffer))
       (with-text (eikonal.base:make-empty-standard-buffer)))
  (setf (eikonal.esclados.utils:name named) "audit-named.txt"
        (eikonal.esclados.buffer:filepath named) #p"/tmp/audit-named.txt")
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point with-text) "hello" )
  (dolist (buffer (list empty named with-text))
    (let ((actual (eikonal.api:platform-buffer-state buffer))
          (expected (expected-buffer-state buffer)))
      (check (format nil "缓冲区 ~a 的状态与直读相等"
                     (or (getf expected :name) "（未命名）"))
             (equal actual expected)
             (format nil "~s" actual))
      (check (format nil "缓冲区 ~a 带 :schema-version" (getf expected :name))
             (schema-ok-p actual)))))

;;; 文档摘要：默认只给计数/修订/脏标记，整棵树必须显式 :full t。
(let* ((document (eikonal.document:make-text-document "abcdef"))
       (default (eikonal.api:platform-document-summary document))
       (full (eikonal.api:platform-document-summary document :full t :limit 10)))
  (check "document-summary 默认 :full nil" (null (getf default :full)))
  (check "document-summary 默认不返回整棵树" (null (getf default :node-list)))
  (check "document-summary 默认有节点计数" (plusp (getf default :nodes)))
  (check "document-summary 默认有 revision/脏标记"
         (and (integerp (getf default :revision))
              (member (getf default :modified) '(t nil))))
  (check "document-summary 默认带 :schema-version" (schema-ok-p default))
  (check "document-summary :full t 才给 node-list"
         (and (plusp (length (getf full :node-list)))
              (eq t (getf full :full))))
  (check "document-summary :full t 也带 :schema-version" (schema-ok-p full)))

;;; ---------------------------------------------------------------------------
;;; 2. 帧段：selection / node-at-point
;;; ---------------------------------------------------------------------------

(defvar *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.clim:make-application-frame
                  'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "platform-same-source-audit")

(wait-until (lambda () (and *frame*
                            (eq (ignore-errors (eikonal.clim:frame-state *frame*))
                                :enabled))))

(check "离屏 frame 起来了"
       (and *frame* (eq (eikonal.clim:frame-state *frame*) :enabled)))

(defun focused-session ()
  (let* ((pane (eikonal.editor.base::document-surface-pane-of-frame *frame*))
         (session (and pane
                       (eikonal.editor.base::document-surface-session pane))))
    session))

;;; 读 session/view-state 必须在 frame 线程上（见 EDITOR-CALL-ON-FRAME），
;;; 否则会和命令循环抢同一份文档状态。
(defparameter *frame-results*
  (eikonal.editor.base::editor-call-on-frame
   *frame*
   (lambda ()
     (let* ((state (eikonal.base:session-view-state (focused-session)))
            (caret (eikonal.base:view-state-caret state))
            (selection (eikonal.base:view-state-selection state))
            (mark (eikonal.base:view-state-mark state))
            (selection-row (eikonal.api:platform-selection *frame*))
            (document (eikonal.editor.base::platform-current-document *frame*))
            (expected-node
              (and document caret
                   (eikonal.api:platform-node-at
                    document
                    (eikonal.document:document-position-index caret)
                    (eikonal.document:document-position-offset caret)))))
       (list :caret caret :selection selection :mark mark
             :selection-row selection-row
             :expected-node expected-node
             :actual-node (eikonal.api:platform-node-at-point *frame*))))))

(let* ((state :unused)
       (caret (getf *frame-results* :caret))
       (selection (getf *frame-results* :selection))
       (mark (getf *frame-results* :mark))
       (row (getf *frame-results* :selection-row)))
  (check "platform-selection 的 :point 与 view-state 相等"
         (equal (getf row :point)
                (list (eikonal.document:document-position-index caret)
                      (eikonal.document:document-position-offset caret)))
         (format nil "~s" (getf row :point)))
  (check "platform-selection 的 :selection 与 view-state 相等"
         (equal (getf row :selection)
                (and selection
                     (list (list (eikonal.document:document-position-index
                                  (eikonal.document:document-range-start selection))
                                 (eikonal.document:document-position-offset
                                  (eikonal.document:document-range-start selection)))
                           (list (eikonal.document:document-position-index
                                  (eikonal.document:document-range-end selection))
                                 (eikonal.document:document-position-offset
                                  (eikonal.document:document-range-end selection))))))
         (format nil "~s" (getf row :selection)))
  (check "platform-selection 的 :mark 与 view-state 相等"
         (equal (getf row :mark)
                (and mark
                     (list (eikonal.document:document-position-index mark)
                           (eikonal.document:document-position-offset mark))))
         (format nil "~s" (getf row :mark)))
  (check "platform-selection 带 :schema-version" (schema-ok-p row)))

(let ((actual (getf *frame-results* :actual-node))
      (expected (getf *frame-results* :expected-node)))
  (check "platform-node-at-point 与 platform-node-at 相等"
         (equal actual expected)
         (format nil "~s" actual))
  (check "platform-node-at-point 用同一份节点字段"
         (or (null actual)
             (and (member :index actual)
                  (member :offset actual)
                  (member :kind actual)
                  (schema-ok-p actual)))))

;;; ---------------------------------------------------------------------------
;;; 3. 契约段：schema 版本与「渲染只消费字段」
;;; ---------------------------------------------------------------------------

(let* ((root (merge-pathnames "../../" (uiop:pathname-directory-pathname
                                        *load-truename*)))
       (path (merge-pathnames "code/chat/harness/harness-platform-query.lisp" root))
       (text (uiop:read-file-string path)))
  (check "harness 渲染层没有从文本反解析（无 search/parse-integer/read-from-string）"
         (not (or (search "(search " text)
                  (search "(parse-integer" text)
                  (search "(read-from-string" text))))
  (check "harness 渲染层只读 plist 字段（有 getf）"
         (search "(getf row" text)))

(unless (report-audit :label "平台同源检查")
  (sb-ext:exit :code 1 :abort t))
(format t "~&@@@ PLATFORM-SAME-SOURCE-OK~%")
(finish-output)
;; 离屏 SDL 的 teardown 偶尔卡住（不是断言失败）；审计进程直接退出。
(sb-ext:exit :code 0 :abort t)
