;;; NB2.2: offscreen-frame evidence that a Loom code cell writes a formula node
;;; (not a quoted text result) into :code-output :result.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-loom-code-cell-frame.lisp
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-loom-code-cell-frame/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.loom" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun job-final-p (document id)
  (multiple-value-bind (status running)
      (eikonal.editor.surface::code-cell-run-status document id)
    (declare (ignore running))
    (not (member status '(:queued :running nil)))))

(defvar *path*
  (format nil "/tmp/eikonal-nb22-loom-frame-~d.eikon" (random 1000000)))
(defvar *shot*
  (format nil "~a" (merge-pathnames ".scratch/loom-code-cell-frame.ppm"
                                    (uiop:getcwd))))
(defvar *frame* nil)
(defvar *process* nil)
(defvar *document* nil)
(defvar *done* nil)
(defvar *check-done* nil)
(defvar *error* nil)
(defvar *results* nil)

(with-open-file (out *path* :direction :output
                          :if-exists :supersede
                          :if-does-not-exist :create
                          :external-format :utf-8)
  (write-string
   (format nil "(preamble :version 1 :requires ())~%(document (block :code-cell (list (block :code (list \"(with-symbols (x) (diff (^ x 2) x))\") :attributes (:language \"loom\"))) :attributes (:id \"c-1\" :session \"default\")))~%")
   out))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-loom-setup :command-table global-table) ()
  (setf cl-user::*done* nil cl-user::*error* nil)
  (handler-case
      (progn
        (open-path cl-user::*path*)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (or (frame-main-surface-pane frame)
                         (editor-window frame)))
               (session (eikonal.editor.surface:document-surface-session pane))
               (document (eikonal.base:session-document session))
               (caret (eikonal.document:make-document-position-path #(0 0 0) 0)))
          (setf cl-user::*document* document)
          (eikonal.base:session-set-caret session caret)
          (eikonal.editor.surface:document-surface-set-caret pane caret)
          (eikonal.editor.surface:document-surface-refresh pane)
          (eikonal.editor.surface::code-cell-run)))
      (error (condition) (setf cl-user::*error* condition)))
  (setf cl-user::*done* t))

(define-internal-command (com-probe-loom-check :command-table global-table) ()
  (setf cl-user::*check-done* nil cl-user::*error* nil cl-user::*results* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (or (frame-main-surface-pane frame)
                       (editor-window frame)))
             (document cl-user::*document*)
             (cell (eikonal.document:document-node-at document 0))
             (outputs (eikonal.code-cell:code-cell-output-nodes cell))
             (block (first outputs))
             (child (first (and block
                                (eikonal.document:node-children block)))))
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
        (eikonal.editor.platform::frame-screenshot frame :path cl-user::*shot*)
        (setf cl-user::*results*
              (list :output-count (length outputs)
                    :stream (and block
                                 (getf (eikonal.document:node-attributes block)
                                       :stream))
                    :child-kind (and child
                                     (eikonal.document:node-kind child))
                    :formula-p
                    (and child
                         (eq (eikonal.document:node-kind child) :inline-object)
                         (typep (eikonal.document:node-object child)
                                'eikonal.math:formula))
                    :plain (and block
                                (eikonal.document:node-plain-text block))
                    :screenshot cl-user::*shot*)))
    (error (condition) (setf cl-user::*error* condition)))
  (setf cl-user::*check-done* t))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal nb22 loom frame"))
       (check "离屏 editor frame 起来"
              (wait-until (lambda ()
                            (and *frame*
                                 (eikonal.editor.api:editor-window *frame*)
                                 (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-loom-setup))
       (check "setup 命令完成"
              (wait-until (lambda () (or *done* *error*))))
       (check "页面打开成 Loom 代码格"
              (and (null *error*)
                   (eq :code-cell
                       (eikonal.document:node-block-kind
                        (eikonal.document:document-node-at *document* 0)))))
       (check "Loom 运行完成并交付"
              (wait-until (lambda () (job-final-p *document* "c-1"))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-loom-check))
       (check "check 命令完成"
              (wait-until (lambda () (or *check-done* *error*))))
       (check "结果写成 :code-output :result"
              (and (null *error*)
                   (= 1 (getf *results* :output-count))
                   (eq :result (getf *results* :stream))))
       (check "结果子节点是公式节点，不是引号字符串"
              (and (eq :inline-object (getf *results* :child-kind))
                   (getf *results* :formula-p)
                   (not (search "\"" (or (getf *results* :plain) "")))))
       (check "离屏 frame 截图已写入"
              (and (probe-file *shot*)
                   (with-open-file (in *shot*
                                       :element-type '(unsigned-byte 8))
                     (plusp (file-length in))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ loom code-cell frame：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
