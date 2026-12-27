;;; check-selection-backspace.lisp --- 有选区时退格删整段选区并把选区清掉。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-selection-backspace.lisp
;;;
;;; 用户 2026-12-27 报：有选区时按退格只删掉光标前一个字（“Bosonic 前面的 1.”），
;;; 删完选区底色还留在屏上取消不了。
;;;
;;; 判据：
;;;   1. 在焦点窗格打 16 个字符，把光标前 7 个字符选起来；
;;;   2. 跑真实的退格命令；
;;;   3. 光标正好退到选区起点（少了 7 个字符；旧代码只少 1 个）；
;;;   4. document-surface-selection 变 NIL。
;;;
;;; 不是门禁，不进 `make test`。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames
                   ".scratch/state-selection-backspace/" (uiop:getcwd))))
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
  (finish-output)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *state* nil)
(defvar *out* nil)
(defvar *error* nil)
(defvar *probe-pane* nil)

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.surface)

(define-internal-command (com-probe-selection-setup :command-table global-table) ()
  (setf cl-user::*state* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (or (eikonal.editor.surface:document-surface-current-pane)
                       (eikonal.editor.surface:document-editor-pane frame)))
             (session (and pane (eikonal.editor.surface:document-surface-session pane))))
        (setf cl-user::*probe-pane* pane)
        (when session
          (dotimes (i 16)
            (let ((p (eikonal.editor.surface:document-surface-caret pane)))
              (base:session-edit
               session :insert-text
               :range (eikonal.document:make-document-range p p)
               :nodes "a")
              (document-surface-edit-finished pane))))
        (let ((end (and pane (eikonal.editor.surface:document-surface-caret pane))))
          (when end
            (let* ((index (eikonal.document:document-position-index end))
                   (offset (eikonal.document:document-position-offset end))
                   (start (eikonal.document:make-document-position index (- offset 7))))
              (eikonal.editor.surface:document-surface-set-selection
               pane (eikonal.document:make-document-range start end))
              (setf cl-user::*state*
                    (list :end-offset offset
                          :start-offset (- offset 7)
                          :focus-is-editor
                          (eq pane (eikonal.editor.surface:document-editor-pane frame))
                          :selection-before
                          (and (eikonal.editor.surface:document-surface-selection pane) t)))))))
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-selection-check :command-table global-table) ()
  (handler-case
      (let ((pane cl-user::*probe-pane*))
        (setf cl-user::*out*
              (list :state cl-user::*state*
                    :caret-offset
                    (and pane
                         (eikonal.document:document-position-offset
                          (eikonal.editor.surface:document-surface-caret pane)))
                    :selection-after
                    (and pane (eikonal.editor.surface:document-surface-selection pane)))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "selection backspace probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.surface::com-probe-selection-setup))
       (wait-until (lambda () (or *state* *error*)) :seconds 120)
       (check "选区建立无错误" (and *state* (null *error*))
              (and *error* (princ-to-string *error*)))
       (when *state*
         (eikonal.clim:execute-frame-command
          *frame* '(eikonal.editor.surface::com-document-editor-backspace))
         (sleep 0.5)
         (eikonal.clim:execute-frame-command
          *frame* '(eikonal.editor.surface::com-probe-selection-check))
         (wait-until (lambda () (or *out* *error*)) :seconds 60))
       (when *out*
         (let* ((state* (getf *out* :state))
                (end (getf state* :end-offset))
                (want (getf state* :start-offset))
                (got (getf *out* :caret-offset)))
           (check "打了 16 个字符并做出 7 字选区" (and (eql end 16) (getf state* :selection-before))
                  (format nil "光标 ~s ~s" end state*))
           (check "退格删掉整段选区（光标退 7 格）" (eql got want)
                  (format nil "光标 ~s，期望 ~s" got want))
           (check "删完选区已清掉" (null (getf *out* :selection-after))
                  (format nil "~s" (getf *out* :selection-after))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 选区退格探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
