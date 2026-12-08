;;; check-command-accept.lisp --- CG1.1: M-x fallback reads through CLIM accept.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-command-accept.lisp
;;;
;;; The smex overlay is still the default M-x provider; this covers the fallback
;;; used when no provider is registered.  It types a command name through
;;; READ-EXTENDED-COMMAND-FALLBACK on the real minibuffer and checks the returned
;;; command, Escape cancellation and empty Return.  Manual probe.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.smex" :silent t))

(let* ((reset (find-symbol "SMEX-RESET" "EIKONAL.SMEX"))
       (record (find-symbol "SMEX-RECORD-INVOCATION" "EIKONAL.SMEX")))
  (check "smex 候选引擎可用" (and reset (fboundp reset) record (fboundp record)))
  (when (and reset record)
    (funcall reset)
    (funcall record "undo")
    (let ((names (eikonal.editor.base::extended-command-completion-names
                  'eikonal.editor.base:global-table "")))
      (check "空查询按 smex 历史把 undo 排第一"
             (and names (string= "undo" (first names)))
             (format nil "first=~s count=~d" (first names) (length names))))
    (let ((names (eikonal.editor.base::extended-command-completion-names
                  'eikonal.editor.base:global-table "lsthm")))
      (check "fuzzy 查询 lsthm 命中 list-themes"
             (and names (string= "list-themes" (first names)))
             (format nil "first=~s" (first names))))))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *error* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-read-mx :command-table global-table) ()
  (setf cl-user::*result* nil
        cl-user::*error* nil)
  (handler-case
      (multiple-value-bind (command name)
          (read-extended-command-fallback
           eikonal.esclados.frame:applicable-command-table
           (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*))
        (setf cl-user::*result* (list command name)))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun push-key (pane key-name char &key (modifier-state 0))
  (eikonal.clim:dispatch-event
   pane
   (make-instance 'eikonal.clim:key-press-event
                  :sheet pane :x 0 :y 0
                  :modifier-state modifier-state
                  :key-name key-name
                  :key-character char))
  (sleep 0.05))

(defun push-text (pane text)
  (loop for char across text
        do (push-key pane (intern (string-upcase (string char)) :keyword) char)))

(defun run-case (keys &key (returnp t))
  (setf *result* nil *error* nil)
  (eikonal.clim:execute-frame-command *frame*
                                      '(eikonal.editor.base::com-probe-read-mx))
  (sleep 0.4)
  (let ((pane (eikonal.clim:frame-standard-input *frame*)))
    (dolist (key keys)
      (push-key pane (first key) (second key)))
    (when returnp
      (push-key pane :return #\Return)))
  (wait-until (lambda () (or *result* *error*)) :seconds 5)
  (values *result* *error*))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal command accept probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (multiple-value-bind (result error)
           (run-case (loop for char across "Undo"
                           collect (list (intern (string-upcase (string char)) :keyword) char)))
         (check "输入命令名后返回命令符号" (and (null error) (first result))
                (format nil "result=~s error=~s" result (and error (princ-to-string error))))
         (check "返回 Emacs 风格命令名" (and (first result) (string= "undo" (second result)))
                (format nil "name=~s" (second result))))
       (multiple-value-bind (result error)
           (run-case nil :returnp nil)
         (push-key (eikonal.clim:frame-standard-input *frame*) :escape #\Escape)
         (wait-until (lambda () (or *result* *error*)) :seconds 5)
         (check "Escape 取消返回 NIL" (and (null error) (null result))
                (format nil "result=~s error=~s" result (and error (princ-to-string error)))))
       (multiple-value-bind (result error)
           (run-case nil)
         (check "空 Return 不选命令" (and (null error) (or (null result) (null (first result))))
                (format nil "result=~s error=~s" result (and error (princ-to-string error))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ M-x accept：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ COMMAND-ACCEPT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ COMMAND-ACCEPT-FAILED~%") (uiop:quit 1)))
