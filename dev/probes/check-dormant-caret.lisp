;;; check-dormant-caret.lisp --- FM1.5：休眠分窗的 caret 在文档变短后惰性校验。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-dormant-caret.lisp
;;;
;;; 两个分窗共享 document、各有 session caret。让休眠窗的 caret 留在末尾，再在活动窗
;;; 删掉一个字符；读休眠窗的 `session-focus-cursor` 时必须 clamp 到合法末尾。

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

(defvar *frame* nil)
(defvar *process* nil)
(defvar *error* nil)
(defvar *setup* nil)
(defvar *dormant* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun push-key (key-name &key character (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name key-name :key-character character)))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-dormant-setup :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let ((frame eikonal.clim:*application-frame*))
        (set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1120 910)
        (relayout-frame frame)
        (eikonal.editor.surface:focus-frame-on frame :editor)
        t)
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-dormant-split :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (main (frame-main-surface-pane frame)))
        (split-window-in-frame frame :horizontal main)
        (let* ((windows (eikonal.clim.esa.frame:windows frame))
               (extra (second windows))
               (dormant (eikonal.editor.surface:document-surface-session extra))
               (document (eikonal.base:session-document dormant)))
          ;; 休眠 caret 放在文本末尾（"abc" 后，规范位置 1:0）；活动窗把全文删空后，
          ;; 这个位置越界，map 应主动 clamp。
          (setf (eikonal.base:view-state-caret
                 (eikonal.base:session-view-state dormant))
                (eikonal.document:make-document-position 0 3))
          (eikonal.editor.surface::focus-editor-pane frame main)
          (setf cl-user::*dormant*
                (list :main main :extra extra :dormant dormant :document document)))
        t)
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-dormant-read :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let* ((dormant (getf cl-user::*dormant* :dormant))
             (document (getf cl-user::*dormant* :document))
             (raw-before (eikonal.base:view-state-caret
                          (eikonal.base:session-view-state dormant)))
             (cursor (eikonal.base:session-focus-cursor dormant))
             (position (eikonal.focus:location-position
                        (eikonal.focus:cursor-location cursor))))
        (setf cl-user::*setup*
              (list :raw-before raw-before
                    :raw (eikonal.base:view-state-caret
                          (eikonal.base:session-view-state dormant))
                    :count (eikonal.document:document-node-count document)
                    :text (eikonal.document:document-plain-text document)
                    :offset (eikonal.document:document-position-offset position)
                    :valid (not (null (ignore-errors
                                        (eikonal.buffer:document-position-line-column
                                         document position))))))
        t)
    (error (condition) (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "dormant caret probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-dormant-setup))
       (dolist (char '(#\a #\b #\c))
         (push-key (intern (string-upcase (string char)) :keyword) :character char)
         (sleep 0.05))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-dormant-split))
       (wait-until (lambda () (or *dormant* *error*)))
       (if *error*
           (check "休眠分窗设置没报错" nil (princ-to-string *error*))
           (progn
             (check "两个窗格共享同一个 document"
                    (eq (eikonal.base:session-document
                         (eikonal.editor.surface:document-surface-session
                          (getf *dormant* :main)))
                        (getf *dormant* :document)))
             (push-key :a :character #\a
                       :modifier-state (eikonal.clim:make-modifier-state :control))
             (dotimes (index 3)
               (declare (ignore index))
               (push-key :d :character #\d
                         :modifier-state (eikonal.clim:make-modifier-state :control))
               (sleep 0.05))
             (sleep 0.3)
             (setf *setup* nil)
             (eikonal.clim:execute-frame-command
              *frame* '(eikonal.editor.base::com-probe-dormant-read))
             (wait-until (lambda () (or *setup* *error*)))
             (if *error*
                 (check "休眠 caret 读取没报错" nil (princ-to-string *error*))
                 (let ((result *setup*))
                   (check "活动窗删除后文档变空"
                          (string= "" (getf result :text))
                          (format nil "~s" (getf result :text)))
                   (check "休眠 caret 被主动 clamp（读之前）"
                          (and (zerop (eikonal.document:document-position-index
                                       (getf result :raw-before)))
                               (zerop (eikonal.document:document-position-offset
                                       (getf result :raw-before))))
                          (format nil "raw-before=~s" (getf result :raw-before)))
                   (check "休眠 caret 被 clamp 成合法位置"
                          (getf result :valid))
                   (check "休眠 caret 停在新的文档末尾"
                          (zerop (getf result :offset))
                          (format nil "~s" result))))))
       (check "休眠 caret 探针没有 *error*" (null *error*)
              (and *error* (princ-to-string *error*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ DORMANT-CARET：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DORMANT-CARET-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DORMANT-CARET-FAILED~%") (uiop:quit 1)))
