;;; 审计：失败点上的 restart 与恢复协议（Cut 2 · slice 2）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-restarts.lisp
;;;
;;; 锁住五件事：
;;;   1. 失败点建立的 restart 会进 COMMAND-OUTCOME 的 :recoveries；
;;;   2. agent 带 :recovery 重调时，restart 在失败点上被调用、命令继续跑完；
;;;   3. 只读的 :ALLOW-ONCE 真的让这次编辑生效；
;;;   4. 保存冲突的 :OVERWRITE 真的写盘（:CANCEL 不写）；
;;;   5. 坏页面 / 包加载失败 / 损坏快照各有逃生口（:OPEN-SOURCE / :SKIP / :DISCARD）。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.package" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

(defparameter *frame* nil)
(defparameter *audit-buffer* nil)
(defparameter *audit-session* nil)
(defparameter *audit-save-buffer* nil)
(defparameter *audit-save-path* nil)

(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "restart-audit")

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(wait-until (lambda () (and *frame*
                            (eq (ignore-errors (eikonal.clim:frame-state *frame*))
                                :enabled)
                            (eikonal.clim.internals::frame-process *frame*))))

(defun call (name args &key recovery)
  (eikonal.api:platform-call-command name args :frame *frame* :recovery recovery))

(defun recovery-names (outcome)
  (loop for entry in (eikonal.editor.base:command-outcome-recoveries outcome)
        collect (getf entry :name)))

;;; ---------------------------------------------------------------------------
;;; 审计用命令
;;; ---------------------------------------------------------------------------

(eikonal.editor.base:define-user-command
    (audit-restart-synthetic
     :name "Audit restart synthetic"
     :command-table eikonal.editor.base::global-table
     :safety :read :approval :never :agent-callable :yes) ()
  "审计用：失败点上给 :RETRY / :CANCEL。"
  (restart-case (error 'eikonal.base:eikonal.error)
    (:retry () :retried)
    (:cancel () :cancelled)))

(eikonal.editor.base:define-user-command
    (audit-restart-save
     :name "Audit restart save"
     :command-table eikonal.editor.base::global-table
     :safety :write :approval :never :agent-callable :yes) ()
  "审计用：存一块有盘上冲突的缓冲区。"
  (eikonal.editor.base:save-buffer-file *audit-save-buffer*))

(defparameter *audit-bad-path* nil)

(eikonal.editor.base:define-user-command
    (audit-open-bad-page
     :name "Audit open bad page"
     :command-table eikonal.editor.base::global-table
     :safety :read :approval :never :agent-callable :yes) ()
  "审计用：打开一个解析会失败的页面。"
  (let* ((object (eikonal.editor.base::open-path *audit-bad-path*))
         (buffer (and object
                      (eikonal.editor.base::find-buffer-for-object object))))
    (list object (and buffer (eikonal.base:buffer-text buffer)))))

(eikonal.editor.base:define-user-command
    (audit-autosave-entries
     :name "Audit autosave entries"
     :command-table eikonal.editor.base::global-table
     :safety :read :approval :never :agent-callable :yes) ()
  "审计用：读一遍自动保存目录（损坏的快照会挂 :discard）。"
  (length (eikonal.editor.base::autosave-entries)))

(eikonal.package:define-runtime-package "audit-restart-package"
    :description "Audit package that cannot load"
    :version "1.0"
    :api-version 1
    :systems ("eikonal.no.such.restart.system"))

(eikonal.editor.base:define-user-command
    (audit-load-bad-package
     :name "Audit load bad package"
     :command-table eikonal.editor.base::global-table
     :safety :read :approval :never :agent-callable :yes) ()
  "审计用：加载一个 ASDF 系统不存在的包（失败点挂 :skip）。"
  (eikonal.package:load-package "audit-restart-package"))

;;; ---------------------------------------------------------------------------
;;; 1. 合成 restart：:recoveries 与 :recovery 重调
;;; ---------------------------------------------------------------------------

(let ((outcome (eikonal.editor.base::editor-call-command-in-frame
                *frame* 'audit-restart-synthetic '())))
  (check "失败结果带 :recoveries（:retry / :cancel）"
         (and (eq :failed (eikonal.editor.base:command-outcome-status outcome))
              (equal '(:retry :cancel)
                     (recovery-names outcome)))
         (format nil "~s" (eikonal.editor.base:command-outcome-recoveries outcome))))

(let ((row (call "audit-restart-synthetic" '() :recovery :retry)))
  (check "agent 带 :recovery 重调：restart 被调用、命令继续"
         (and (eq :ok (getf row :status))
              (eq :retried (getf row :value)))
         (format nil "~s" row)))

(let ((row (call "audit-restart-synthetic" '() :recovery :cancel)))
  (check "agent 选 :cancel：restart 的返回值进 :value"
         (and (eq :ok (getf row :status))
              (eq :cancelled (getf row :value)))
         (format nil "~s" row)))

(let ((outcome (eikonal.editor.base::editor-call-command-in-frame
                *frame* 'audit-restart-synthetic '() :recovery :no-such-restart)))
  (check "未知 recovery 名字：仍按失败返回"
         (eq :failed (eikonal.editor.base:command-outcome-status outcome))))

;;; ---------------------------------------------------------------------------
;;; 2. 只读：:ALLOW-ONCE（直接验失败点，不经过命令边界 —— 命令边界已经用合成
;;;    restart 验过；这里换一块「不是当前缓冲区」的文档，边界的事务会跨 document）
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (session (eikonal.base:make-document-session
                 buffer :mode (eikonal.base:find-mode "text-mode")
                 :backend :buffer :read-only t)))
  (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) "abc")
  (labels ((edit ()
             (eikonal.base:session-edit
              session :insert-text
              :range (eikonal.document:make-document-range
                      (eikonal.document:make-document-position 0 0)
                      (eikonal.document:make-document-position 0 0))
              :nodes "X")))
    (let ((found nil))
      ;; 在 handler-bind 里看：handler-case 会先展开栈，restart 那时候已经没了。
      (ignore-errors
        (handler-bind ((eikonal.base:document-operation-not-allowed
                         (lambda (condition)
                           (setf found (not (null (find-restart :allow-once condition)))))))
          (edit)))
      (check "只读编辑失败：条件上挂着 :allow-once" found))
    (check "只读失败时正文没变"
           (string= "abc" (eikonal.base:buffer-text buffer)))
    (handler-bind ((eikonal.base:document-operation-not-allowed
                     (lambda (condition)
                       (let ((restart (find-restart :allow-once condition)))
                         (when restart (invoke-restart restart))))))
      (edit))
    (check "invoke :allow-once 后编辑生效"
           (string= "Xabc" (eikonal.base:buffer-text buffer))
           (format nil "~s" (eikonal.base:buffer-text buffer)))))

;;; ---------------------------------------------------------------------------
;;; 3. 保存冲突：:OVERWRITE / :CANCEL
;;; ---------------------------------------------------------------------------

(let* ((path (merge-pathnames "eikonal-restart-save.txt"
                              (uiop:temporary-directory)))
       (buffer (eikonal.base:make-empty-standard-buffer)))
  (unwind-protect
       (progn
         (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) "buf")
         (with-open-file (out path :direction :output :if-exists :supersede
                                  :external-format :utf-8)
           (write-string "disk" out))
         ;; 盘上那份比缓冲区「新」：写盘时间记成比磁盘旧一秒。
         (setf (eikonal.esclados.buffer:filepath buffer) path
               (eikonal.esclados.buffer:file-write-time buffer)
               (1- (file-write-date path)))
         (setf *audit-save-buffer* buffer *audit-save-path* path)
         (let ((outcome (eikonal.editor.base::editor-call-command-in-frame
                         *frame* 'audit-restart-save '())))
           (check "保存冲突：:recoveries 有 :overwrite / :save-as / :cancel"
                  (and (eq :failed (eikonal.editor.base:command-outcome-status outcome))
                       (subsetp '(:overwrite :save-as :cancel)
                                (recovery-names outcome)))
                  (format nil "~s" (eikonal.editor.base:command-outcome-recoveries outcome)))
           (check "保存冲突：未恢复时不写盘"
                  (string= "disk"
                           (with-open-file (in path :external-format :utf-8)
                             (let ((text (make-string (file-length in))))
                               (read-sequence text in)
                               text)))))
         (let ((row (call "audit-restart-save" '() :recovery :overwrite)))
           (check "带 :overwrite 重调：缓冲区内容写盘"
                  (and (eq :ok (getf row :status))
                       (string= "buf"
                                (with-open-file (in path :external-format :utf-8)
                                  (let ((text (make-string (file-length in))))
                                    (read-sequence text in)
                                    text)))))))
    (ignore-errors (delete-file path))))

;;; ---------------------------------------------------------------------------
;;; 4. 坏页面：:OPEN-SOURCE
;;; ---------------------------------------------------------------------------

(let ((path (merge-pathnames "eikonal-restart-bad-page.eikon"
                             (uiop:temporary-directory))))
  (unwind-protect
       (progn
         (with-open-file (out path :direction :output :if-exists :supersede
                                  :external-format :utf-8)
           (write-string "(this is not (a valid page" out))
         (setf *audit-bad-path* (namestring path))
         (let ((outcome (eikonal.editor.base::editor-call-command-in-frame
                         *frame* 'audit-open-bad-page '())))
           (check "坏页面：:recoveries 有 :open-source"
                  (and (eq :failed (eikonal.editor.base:command-outcome-status outcome))
                       (member :open-source (recovery-names outcome)))
                  (format nil "~s" (eikonal.editor.base:command-outcome-recoveries
                                    outcome))))
         (let ((row (call "audit-open-bad-page" '() :recovery :open-source)))
           (check "带 :open-source 重调：以纯文本打开源码"
                  (and (eq :ok (getf row :status))
                       (let ((value (getf row :value)))
                         (and (consp value)
                              (search "not (a valid page" (second value)))))
                  (format nil "~s" (getf row :value)))))
    (ignore-errors (delete-file path))))

;;; ---------------------------------------------------------------------------
;;; 5. 包加载失败：:SKIP
;;; ---------------------------------------------------------------------------

(let ((outcome (eikonal.editor.base::editor-call-command-in-frame
                *frame* 'audit-load-bad-package '())))
  (check "包加载失败：:recoveries 有 :skip"
         (and (eq :failed (eikonal.editor.base:command-outcome-status outcome))
              (member :skip (recovery-names outcome)))
         (format nil "~s" (eikonal.editor.base:command-outcome-recoveries outcome))))

(let* ((row (call "audit-load-bad-package" '() :recovery :skip))
       (descriptor (getf row :value)))
  (check "带 :skip 重调：包标成失败、启动继续"
         (and (eq :ok (getf row :status))
              (typep descriptor 'eikonal.package:package-desc)
              (eq :failed (eikonal.package:package-desc-status descriptor))
              (equal "skipped by restart"
                     (eikonal.package:package-desc-error descriptor)))
         (format nil "~s" row)))

;;; ---------------------------------------------------------------------------
;;; 6. 自动保存：损坏的快照 :DISCARD
;;; ---------------------------------------------------------------------------

(let* ((root (merge-pathnames "eikonal-restart-autosave/"
                              (uiop:temporary-directory)))
       (old (uiop:getenv "EIKONAL_AUTOSAVE_DIR")))
  (unwind-protect
       (progn
         (ignore-errors
          (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))
         (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR") (namestring root))
         (ensure-directories-exist (merge-pathnames "autosave/" root))
         (let ((file (merge-pathnames "autosave/corrupt.autosave" root)))
           (with-open-file (out file :direction :output :if-exists :supersede
                                    :external-format :utf-8)
             (write-string "garbage" out))
           (let ((outcome (eikonal.editor.base::editor-call-command-in-frame
                           *frame* 'audit-autosave-entries '())))
             (check "损坏快照：:recoveries 有 :discard"
                    (and (eq :failed (eikonal.editor.base:command-outcome-status outcome))
                         (member :discard (recovery-names outcome)))
                    (format nil "~s" (eikonal.editor.base:command-outcome-recoveries
                                      outcome)))
             (check "损坏快照：未恢复时不删"
                    (probe-file file)))
           (let ((row (call "audit-autosave-entries" '() :recovery :discard)))
             (check "带 :discard 重调：删掉损坏快照并读完"
                    (and (eq :ok (getf row :status))
                         (eql 0 (getf row :value))
                         (null (directory (merge-pathnames "autosave/*.autosave"
                                                           root))))
                    (format nil "~s" row)))))
    (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR") (or old ""))
    (ignore-errors (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))))

(unless (report-audit :label "命令恢复项")
  (uiop:quit 1))
(format t "~&@@@ CHECK-RESTARTS-OK~%")
(finish-output)
(uiop:quit 0)
