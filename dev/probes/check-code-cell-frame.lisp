;;; NB1.2 GUI path: document-editor commands, C-c C-c key resolution, output
;;; transactions, code-cell insertion/copy/language, and frame responsiveness.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-code-cell-frame.lisp
;;;
;;; Manual offscreen-frame probe (not part of make test).
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-nb1-code-cell-frame/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun key-sequence-p (command table gesture)
  (some (lambda (sequence) (equal sequence gesture))
        (eikonal.editor.base::command-key-sequences command table)))

(check "C-c C-c 在 document-editor 绑定 code-cell-run"
       (key-sequence-p 'eikonal.editor.surface::code-cell-run
                       'eikonal.editor.surface::document-editor
                       '((#\c :control) (#\c :control))))
(check "聊天输入框的 C-c C-c 仍绑定聊天打断"
       (key-sequence-p 'eikonal.editor.chat:chat-interrupt
                       'eikonal.editor.chat::chat-input-table
                       '((#\c :control) (#\c :control))))

(defvar *path*
  (format nil "/tmp/eikonal-nb1-frame-~d.eikon" (random 1000000)))
(defvar *shot*
  (format nil "~a" (merge-pathnames ".scratch/nb1-code-cell-frame.ppm"
                                    (uiop:getcwd))))
(with-open-file (out *path* :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
  (write-string
   (format nil "(preamble :version 1 :requires ())~%(document (block :code-cell (list (block :code (list \"(+ 1 2)\") :attributes (:language \"lisp\"))) :attributes (:id \"c-1\" :session \"default\")))~%")
   out))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *document* nil)
(defvar *slow-id* nil)
(defvar *error* nil)
(defvar *done* nil)
(defvar *results* nil)
(defvar *check1-done* nil)
(defvar *check1-results* nil)
(defvar *check2-done* nil)
(defvar *check2-results* nil)
(defvar *check3-done* nil)
(defvar *check3-results* nil)
(defvar *ping* nil)
(defvar *ping-done* nil)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun job-final-p (document id)
  (multiple-value-bind (status running)
      (eikonal.editor.surface::code-cell-run-status document id)
    (declare (ignore running))
    (not (member status '(:queued :running nil)))))

(defun output-view (document index)
  (let ((cell (eikonal.document:document-node-at document index)))
    (list :kind (eikonal.document:node-block-kind cell)
          :id (eikonal.code-cell:code-cell-id cell)
          :language (let ((source (eikonal.code-cell:code-cell-source-node cell)))
                      (and source
                           (getf (eikonal.document:node-attributes source)
                                 :language)))
          :outputs (mapcar (lambda (block)
                             (list (getf (eikonal.document:node-attributes block)
                                         :stream)
                                   (eikonal.document:node-plain-text block)))
                                   (eikonal.code-cell:code-cell-output-nodes cell)))))

(defun current-message ()
  (let ((pane (and *frame*
                   (eikonal.clim.esa.frame:minibuffer *frame*))))
    (and pane (eikonal.clim.esa.minibuffer::message-string pane))))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-nb1-setup :command-table global-table) ()
  (setf cl-user::*done* nil cl-user::*error* nil cl-user::*results* nil)
  (handler-case
      (progn
        (open-path cl-user::*path*)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (or (frame-main-surface-pane frame)
                         (editor-window frame)))
               (session (eikonal.editor.surface:document-surface-session pane))
               (document (eikonal.base:session-document session))
               (cell (eikonal.document:document-node-at document 0)))
          (setf cl-user::*document* document)
          (setf cl-user::*results*
                (list :cell-kind (eikonal.document:node-block-kind cell)
                      :cell-id (eikonal.code-cell:code-cell-id cell)
                      :source (eikonal.code-cell:code-cell-source-text cell)
                      :undo-depth
                      (eikonal.document:document-undo-depth document)))
          (let ((caret (eikonal.document:make-document-position-path #(0 0 0) 0)))
            (eikonal.base:session-set-caret session caret)
            (eikonal.editor.surface:document-surface-set-caret pane caret)
            (eikonal.editor.surface:document-surface-refresh pane))
          (eikonal.editor.surface::code-cell-run)))
    (error (condition) (setf cl-user::*error* condition)))
  (setf cl-user::*done* t))

(define-internal-command (com-probe-nb1-check1 :command-table global-table) ()
  (setf cl-user::*check1-done* nil cl-user::*check1-results* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (or (frame-main-surface-pane frame)
                       (editor-window frame)))
             (session (eikonal.editor.surface:document-surface-session pane))
             (document (eikonal.base:session-document session))
             (caret (eikonal.document:make-document-position-path #(0 0 0) 0))
             (results (list)))
        (setf (getf results :before) (cl-user::output-view document 0)
              (getf results :undo-depth) (eikonal.document:document-undo-depth document)
              (getf results :modified) (eikonal.base:tree-document-modified-p document))
        (eikonal.base:session-set-caret session caret)
        (eikonal.editor.surface:document-surface-set-caret pane caret)
        (eikonal.editor.surface::code-cell-clear-output)
        (setf (getf results :after-clear) (cl-user::output-view document 0)
              (getf results :undo-depth-after-clear)
              (eikonal.document:document-undo-depth document))
        (eikonal.base:session-undo session)
        (setf (getf results :after-undo) (cl-user::output-view document 0))
        (eikonal.base:session-set-caret session caret)
        (eikonal.editor.surface:document-surface-set-caret pane caret)
        (eikonal.editor.surface::com-document-editor-copy-code-block)
        (setf (getf results :kill-ring)
              (eikonal.base:kill-ring-current-text))
        (let* ((cell (eikonal.document:document-node-at document 0))
               (source (eikonal.code-cell:code-cell-source-node cell)))
          (eikonal.editor.surface::change-code-block-language source "common-lisp")
          (setf (getf results :after-language) (cl-user::output-view document 0)))
        (eikonal.editor.surface::code-cell-run-all)
        (setf (getf results :run-all-called) t)
        (setf cl-user::*check1-results* results))
    (error (condition) (setf cl-user::*error* condition)))
  (setf cl-user::*check1-done* t))

(define-internal-command (com-probe-nb1-check2 :command-table global-table) ()
  (setf cl-user::*check2-done* nil cl-user::*check2-results* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (or (frame-main-surface-pane frame)
                       (editor-window frame)))
             (session (eikonal.editor.surface:document-surface-session pane))
             (document (eikonal.base:session-document session))
             (results (list :after-run-all (cl-user::output-view document 0)))
             (caret (eikonal.document:make-document-position-path #(0 0 0) 0)))
        (eikonal.base:session-set-caret session caret)
        (eikonal.editor.surface:document-surface-set-caret pane caret)
        (eikonal.editor.surface::insert-code-cell)
        (setf (getf results :node-count)
              (eikonal.document:document-node-count document)
              (getf results :ids)
              (mapcar #'eikonal.code-cell:code-cell-id
                      (loop for node in (coerce (eikonal.document:document-nodes document)
                                                'list)
                            when (eikonal.code-cell:code-cell-node-p node)
                              collect node))
              (getf results :caret)
              (eikonal.base:view-state-caret
               (eikonal.base:session-view-state session)))
        (let* ((slow-cell (eikonal.document:document-node-at document 1))
               (slow-id (eikonal.code-cell:code-cell-id slow-cell))
               (position (eikonal.document:make-document-position-path #(1 0 0) 0)))
          (setf cl-user::*slow-id* slow-id)
          (eikonal.base:session-edit
           session :insert-text
           :range (eikonal.document:make-document-range position position)
           :nodes (list (eikonal.document:make-text-run
                         "(progn (sleep 2) 42)"
                         :attributes '(:code t :code-block t))))
          (eikonal.base:session-set-caret session position)
          (eikonal.editor.surface:document-surface-set-caret pane position)
          (eikonal.editor.surface::code-cell-run))
        (setf cl-user::*check2-results* results))
    (error (condition) (setf cl-user::*error* condition)))
  (setf cl-user::*check2-done* t))

(define-internal-command (com-probe-nb1-ping :command-table global-table) ()
  (setf cl-user::*ping* t)
  (setf cl-user::*ping-done* t))

(define-internal-command (com-probe-nb1-check3 :command-table global-table) ()
  (setf cl-user::*check3-done* nil cl-user::*check3-results* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (or (frame-main-surface-pane frame)
                       (editor-window frame)))
             (session (eikonal.editor.surface:document-surface-session pane))
             (document (eikonal.base:session-document session)))
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
        (eikonal.editor.platform::frame-screenshot frame :path cl-user::*shot*)
        (setf cl-user::*check3-results*
              (list :slow-id cl-user::*slow-id*
                    :slow-result (cl-user::output-view document 1)
                    :screenshot cl-user::*shot*
                    :ping cl-user::*ping*)))
    (error (condition) (setf cl-user::*error* condition)))
  (setf cl-user::*check3-done* t))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal nb1 code-cell frame probe"))
       (check "离屏 editor frame 起来"
              (wait-until (lambda ()
                            (and *frame*
                                 (eikonal.editor.api:editor-window *frame*)
                                 (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-nb1-setup))
       (check "setup 命令完成" (wait-until (lambda () (or *done* *error*))))
       (check "页面打开成代码格" (and (null *error*)
                                      (eq :code-cell (getf *results* :cell-kind))))
       (check "运行命令排队、worker 完成并交付结果"
              (wait-until (lambda () (job-final-p *document* "c-1"))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-nb1-check1))
       (check "check1 命令完成"
              (wait-until (lambda () (or *check1-done* *error*))))
       (check "输出结果已替换成 3"
              (equal '((:result "3"))
                     (getf (getf *check1-results* :before) :outputs)))
       (check "输出替换是一条撤销、并标脏"
              (and (= 1 (getf *check1-results* :undo-depth))
                   (getf *check1-results* :modified)))
       (check "clear-output 清空、undo 恢复"
              (and (null (getf (getf *check1-results* :after-clear) :outputs))
                   (equal '((:result "3"))
                          (getf (getf *check1-results* :after-undo) :outputs))))
       (check "嵌套源码块复制命令可用"
              (equal "(+ 1 2)" (getf *check1-results* :kill-ring)))
       (check "嵌套源码块改语言保留输出"
              (and (equal "common-lisp"
                          (getf (getf *check1-results* :after-language)
                                :language))
                   (equal '((:result "3"))
                          (getf (getf *check1-results* :after-language)
                                :outputs))))
       ;; run-all was queued from check1; wait for its new result.
       (check "run-all 后再次完成"
              (wait-until (lambda () (job-final-p *document* "c-1"))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-nb1-check2))
       (check "check2 命令完成"
              (wait-until (lambda () (or *check2-done* *error*))))
       (check "run-all 后输出仍在"
              (equal '((:result "3"))
                     (getf (getf *check2-results* :after-run-all) :outputs)))
       (check "insert-code-cell 插入新格并放进源码"
              (and (= 2 (getf *check2-results* :node-count))
                   (= 2 (length (getf *check2-results* :ids)))
                   (eql 1 (eikonal.document:document-position-index
                           (getf *check2-results* :caret)))))
       (multiple-value-bind (status running)
           (eikonal.editor.surface::code-cell-run-status *document* *slow-id*)
         (declare (ignore running))
         (check "慢格在 frame 返回时仍在排队/运行"
                (member status '(:queued :running))))
       (check "运行态消息显示正在运行"
              (wait-until
               (lambda ()
                 (let ((text (current-message)))
                   (and text (search "正在运行" text))))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-nb1-ping))
       (check "慢格运行时 frame 仍能执行新命令"
              (wait-until (lambda () *ping-done*)))
       (check "慢格运行完成"
              (wait-until (lambda () (job-final-p *document* *slow-id*))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-nb1-check3))
       (check "check3 命令完成"
              (wait-until (lambda () (or *check3-done* *error*))))
       (check "慢格结果是 42"
              (equal '((:result "42"))
                     (getf (getf *check3-results* :slow-result) :outputs)))
       (check "离屏 frame 截图已写入"
              (and (probe-file *shot*)
                   (with-open-file (in *shot*
                                       :element-type '(unsigned-byte 8))
                     (plusp (file-length in))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ code-cell frame：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
