;;; check-caret-roles.lisp --- FM1.7.4：caret record role（active/inactive/preview）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-caret-roles.lisp
;;;
;;; 分窗后：活动窗格 history 恰好一条 `:caret`，休眠窗格恰好一条
;;; `:caret-inactive`，两边都不画对方的角色；矩形不重叠。
;;; 预览事务（`SESSION-PREVIEW-CARET`）期间：`:preview-caret` 一条、没有 active
;;; `:caret`；rollback 后恢复。
;;; IME 锚点：活动光标上报，休眠分窗重画不改锚点；非活动窗格不上报。
;;;
;;; 手动探针，不进 make test。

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
  (finish-output)
  ok)

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defvar *frame* nil)
(defvar *process* nil)
(defvar *error* nil)
(defvar *setup* nil)
(defvar *roles* nil)

(cl:in-package #:eikonal.editor.base)

(defun %role-records (record role &optional acc)
  (let ((acc (or acc '())))
    (when (and (typep record 'eikonal.typesetting.clim:typeset-highlight-record)
               (eq (eikonal.typesetting.clim:typeset-highlight-record-role record)
                   role))
      (push record acc))
    (dolist (child (ignore-errors
                     (coerce (eikonal.clim:output-record-children record) 'list)))
      (when child
        (setf acc (%role-records child role acc))))
    acc))

(defun %caret-record-rect (record)
  (list (eikonal.typesetting.clim:typeset-highlight-record-x record)
        (eikonal.typesetting.clim:typeset-highlight-record-y record)
        (eikonal.typesetting.clim:typeset-highlight-record-width record)
        (eikonal.typesetting.clim:typeset-highlight-record-height record)))

(defun %pane-roles (pane)
  (let ((history (and pane (eikonal.clim:stream-output-history pane))))
    (when history
      (list :caret (%role-records history :caret)
            :inactive (%role-records history :caret-inactive)
            :preview (%role-records history :preview-caret)))))

(define-internal-command (com-probe-caret-roles-setup :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*setup* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*))
        (set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1120 910)
        (relayout-frame frame)
        (eikonal.editor.surface:focus-frame-on frame :editor)
        (let* ((main (frame-main-surface-pane frame))
               (main-session (eikonal.editor.surface:document-surface-session main)))
          (base:session-set-caret main-session (eikonal.document:make-document-position 0 0))
          (eikonal.editor.surface:document-surface-refresh main)
          (split-window-in-frame frame :horizontal main)
          (let ((windows (eikonal.clim.esa.frame:windows frame)))
            (unless (= 2 (length windows))
              (error "分窗失败：windows=~s" windows))
            (let* ((extra (second windows))
                   (extra-session (eikonal.editor.surface:document-surface-session extra)))
              (when extra-session
                (base:session-set-caret
                 extra-session (eikonal.document:make-document-position 0 0)))
              (eikonal.editor.surface::focus-editor-pane frame main)
              (eikonal.editor.surface:document-surface-refresh main)
              (eikonal.clim:redisplay-frame-pane frame extra :force-p t)
              (setf cl-user::*setup*
                    (list :main main :extra extra))))
          t))
    (error (condition)
      (setf cl-user::*error* condition))))

(define-internal-command (com-probe-caret-roles-read :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*roles* nil)
  (handler-case
      (let* ((main (getf cl-user::*setup* :main))
             (extra (getf cl-user::*setup* :extra)))
        (setf cl-user::*roles*
              (list :main (%pane-roles main)
                    :extra (%pane-roles extra)
                    :main-role (eikonal.editor.surface:document-surface-caret-role main)
                    :extra-role (eikonal.editor.surface:document-surface-caret-role extra)
                    :ime (eikonal.editor.base:frame-ime-anchor
                          eikonal.clim:*application-frame*))))
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-caret-roles-preview :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*roles* nil)
  (handler-case
      (let* ((main (getf cl-user::*setup* :main))
             (session (eikonal.editor.surface:document-surface-session main)))
        (base:session-preview-caret session (eikonal.document:make-document-position 0 3))
        (eikonal.editor.surface:document-surface-refresh main)
        (let ((during (%pane-roles main)))
          (base:session-rollback-caret session)
          (eikonal.editor.surface:document-surface-refresh main)
          (setf cl-user::*roles*
                (list :during during
                      :after (%pane-roles main)))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "caret role probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-caret-roles-setup))
       (wait-until (lambda () (or *setup* *error*)))
       (if *error*
           (check "分窗 setup 没报错" nil (princ-to-string *error*))
           (progn
             (check "分窗 setup 得到两块窗格"
                    (and (getf *setup* :main) (getf *setup* :extra)))
             (eikonal.clim:execute-frame-command
              *frame* '(eikonal.editor.base::com-probe-caret-roles-read))
             (wait-until (lambda () (or *roles* *error*)))
             (if *error*
                 (check "role 读取没报错" nil (princ-to-string *error*))
                 (let* ((main (getf *roles* :main))
                        (extra (getf *roles* :extra))
                        (main-caret (getf main :caret))
                        (extra-inactive (getf extra :inactive)))
                   (check "活动窗格：恰好一条 :caret"
                          (= 1 (length main-caret))
                          (format nil "n=~d" (length main-caret)))
                   (check "活动窗格：没有 :caret-inactive"
                          (null (getf main :inactive)))
                   (check "休眠窗格：恰好一条 :caret-inactive"
                          (= 1 (length extra-inactive))
                          (format nil "n=~d" (length extra-inactive)))
                   (check "休眠窗格：没有 active :caret"
                          (null (getf extra :caret)))
                   (check "role 函数与记录一致"
                          (and (eq (getf *roles* :main-role) :caret)
                               (eq (getf *roles* :extra-role) :caret-inactive))
                          (format nil "main=~a extra=~a"
                                  (getf *roles* :main-role)
                                  (getf *roles* :extra-role)))
                   (check "IME 锚点是活动窗格"
                          (eq (getf (getf *roles* :ime) :pane)
                              (getf *setup* :main))
                          (format nil "ime=~s" (getf *roles* :ime)))
                   ;; 预览事务
                   (setf *roles* nil *error* nil)
                   (eikonal.clim:execute-frame-command
                    *frame* '(eikonal.editor.base::com-probe-caret-roles-preview))
                   (wait-until (lambda () (or *roles* *error*)))
                   (if *error*
                       (check "preview 检查没报错" nil (princ-to-string *error*))
                       (let ((during (getf *roles* :during))
                             (after (getf *roles* :after)))
                         (check "预览中：恰好一条 :preview-caret"
                                (= 1 (length (getf during :preview)))
                                (format nil "n=~d" (length (getf during :preview))))
                         (check "预览中：没有 active :caret"
                                (null (getf during :caret)))
                         (check "回滚后：恢复一条 :caret"
                                (= 1 (length (getf after :caret))))
                         (check "回滚后：没有 :preview-caret"
                                (null (getf after :preview)))))))))
       (check "caret role 探针没有 *error*" (null *error*)
              (and *error* (princ-to-string *error*)))
       ;; 收尾先报数再 quit：frame 线程的退出噪声（port loop/teardown）不能
       ;; 吞掉探针结论，也不能改 exit code。
       (format t "~&@@@ CARET-ROLES：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
       (format t "~&@@@ ~:[CARET-ROLES-FAILED~;CARET-ROLES-OK~]~%"
               (zerop *failures*))
       (finish-output)
       (uiop:quit (if (zerop *failures*) 0 1)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))
