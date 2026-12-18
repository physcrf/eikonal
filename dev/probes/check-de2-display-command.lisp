;;; check-de2-display-command.lisp -- real-frame probe for DE2.3 display edit commands.
;;;
;;;   SDL_VIDEODRIVER=offscreen EIKONAL_AUTOSAVE=0 \
;;;     sbcl --non-interactive --disable-debugger --load dev/probes/check-de2-display-command.lisp
;;;
;;; Opens a page in an offscreen editor frame, stubs the prompt reader, invokes
;;; EIKON-SET-DISPLAY-FUNCTION and EIKON-SET-DISPLAY-HELPER through the editor
;;; frame, and verifies the page heading label, save/reopen and command path.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-de2-display-command/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.eikon.generic" :silent t))

(defun probe-text (string)
  (eikonal.document:make-text-run string))

(defun first-heading (document)
  (find-if (lambda (node)
             (and (typep node 'eikonal.document:block)
                  (eq (eikonal.document:node-block-kind node) :heading)))
           (coerce (eikonal.document:document-nodes document) 'list)))

(defparameter *document-path*
  (format nil "/tmp/eikonal-de2-display-command-~d.eikon" (random 1000000)))
(defparameter *saved-path*
  (format nil "/tmp/eikonal-de2-display-command-saved-~d.eikon" (random 1000000)))
(defparameter *shot*
  (namestring (merge-pathnames ".scratch/de2-display-command.ppm" (uiop:getcwd))))
(let* ((document
         (eikonal.eikon:make-eikon-document
          :fields (list (cons "title" "Display Command"))
          :nodes (list
                  (eikonal.document:make-block
                   :heading (list (probe-text "Body Section"))
                   :attributes '(:heading-level 1)))
          :style (eikonal.eikon:find-eikon-style "generic")
          :style-name "generic")))
  (eikonal.eikon:eikon-document-save document *document-path*))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *done* nil)
(defvar *error* nil)
(defvar *function-label* nil)
(defvar *helper-label* nil)
(defvar *reloaded-label* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-de2-display-command :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*done* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*document-path*)
        (let* ((frame eikonal.clim:*application-frame*)
               (pane (or (eikonal.editor.api:frame-main-surface-pane frame)
                         (eikonal.editor.api:editor-window frame)))
               (session (eikonal.editor.surface:document-surface-session pane))
               (document (eikonal.editor.api:session-document session))
               (heading (cl-user::first-heading document))
               (original-read
                 (symbol-function 'eikonal.eikon::eikon-read-line))
               (responses nil))
          (unwind-protect
               (progn
                 (setf (symbol-function 'eikonal.eikon::eikon-read-line)
                       (lambda (&rest arguments)
                         (declare (ignore arguments))
                         (pop responses)))
                 (setf responses
                       (list "heading-label"
                             "(lambda (ctx) \"CMD \")"))
                 (funcall (symbol-function
                           'eikonal.eikon::eikon-set-display-function))
                 (setf cl-user::*function-label*
                       (eikonal.eikon:eikon-heading-label-for-node
                        document heading))
                 (setf responses
                       (list "mark"
                             "(lambda () \"HLP \")"))
                 (funcall (symbol-function
                           'eikonal.eikon::eikon-set-display-helper))
                 (setf responses
                       (list "heading-label"
                             "(lambda (ctx) (mark))"))
                 (funcall (symbol-function
                           'eikonal.eikon::eikon-set-display-function))
                 (setf cl-user::*helper-label*
                       (eikonal.eikon:eikon-heading-label-for-node
                        document heading))
                 (eikonal.eikon:eikon-document-save
                  document cl-user::*saved-path*)
                 (let ((reloaded
                         (eikonal.eikon:eikon-document-load
                          cl-user::*saved-path*)))
                   (setf cl-user::*reloaded-label*
                         (eikonal.eikon:eikon-heading-label-for-node
                          reloaded (cl-user::first-heading reloaded)))))
            (setf (symbol-function 'eikonal.eikon::eikon-read-line)
                  original-read))
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
          (eikonal.editor.platform::frame-screenshot
           frame :path cl-user::*shot*)))
    (error (condition) (setf cl-user::*error* condition)))
  (setf cl-user::*done* t))
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal de2 display command probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until
                    (lambda ()
                      (and *frame*
                           (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-de2-display-command))
       (wait-until (lambda () (or *done* *error*)))
       (if *error*
           (check "展示命令 GUI 探针没有报错" nil (princ-to-string *error*))
           (progn
             (check "命令改函数后标题标签生效"
                    (equal *function-label* "CMD ")
                    (format nil "label=~s" *function-label*))
             (check "命令改 helper 后标题标签生效"
                    (equal *helper-label* "HLP ")
                    (format nil "label=~s" *helper-label*))
             (check "命令修改可保存重开"
                    (equal *reloaded-label* "HLP ")
                    (format nil "label=~s" *reloaded-label*))
             (check "命令探针截图已写入"
                    (and (probe-file *shot*)
                         (with-open-file (in *shot*
                                             :element-type '(unsigned-byte 8))
                           (plusp (file-length in))))
                    *shot*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ DE2-DISPLAY-COMMAND：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DE2-DISPLAY-COMMAND-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DE2-DISPLAY-COMMAND-FAILED~%") (uiop:quit 1)))
