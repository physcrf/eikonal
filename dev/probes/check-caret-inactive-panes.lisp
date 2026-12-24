;;; check-caret-inactive-panes.lisp --- 焦点在对话区/编辑区之间切换时，
;;; 非焦点窗格保留灰色实心光标（:caret-inactive），而不是直接不要光标。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-caret-inactive-panes.lisp
;;;
;;; 用户 2026-12-23：「光标在不同面板跳转的时候，焦点不在的面板光标应该变灰，
;;; 而不是直接消失」。旧代码只给编辑区分窗画 :caret-inactive，焦点一到对话区，
;;; 编辑区的光标就没了。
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
(defvar *state* nil)
(defvar *roles* nil)

(cl:in-package #:eikonal.editor.base)

(defun %probe-fn (name)
  (loop for p in (list-all-packages)
        for s = (find-symbol name p)
        when (and s (fboundp s)) return (symbol-function s)))

(defun %role-decorations (pane role)
  (remove-if-not (lambda (decoration)
                   (eq (eikonal.clim:decoration-role decoration) role))
                 (eikonal.clim:pane-decorations pane)))

(defun %pane-roles (pane)
  (when pane
    (list :caret (length (%role-decorations pane :caret))
          :inactive (length (%role-decorations pane :caret-inactive)))))

(defun %probe-transcript-pane (frame)
  (funcall (%probe-fn "FRAME-CHAT-TRANSCRIPT-SURFACE-PANE") frame))

(defun %probe-redisplay (frame pane)
  (ignore-errors (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))

(define-internal-command (com-probe-inactive-setup :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*state* nil cl-user::*roles* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*))
        (set-chat-visible frame t :refresh-panes nil)
        (set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1200 900)
        (relayout-frame frame)
        ;; 空对话区拿不住焦点（FOCUS-TARGET 会把焦点退回输入框）：先灌几条内容。
        (let ((chat (eikonal.editor.chat::frame-chat-session frame)))
          (eikonal.editor.chat:enable-chat-transcript-surface frame)
          (dotimes (i 3)
            (eikonal.chat:chat-append-message
             chat :assistant "probe transcript line with a little body text"))
          (eikonal.editor.chat:refresh-chat-transcript frame :force-follow t)
          (sleep 0.2))
        (let* ((editor (frame-main-surface-pane frame))
               (transcript (%probe-transcript-pane frame)))
          (unless (and editor transcript)
            (error "窗格缺失：editor=~s transcript=~s" editor transcript))
          (let ((es (eikonal.editor.surface:document-surface-session editor))
                (ts (eikonal.editor.surface:document-surface-session transcript)))
            (when es
              (base:session-set-caret es (eikonal.document:make-document-position 0 0)))
            (when ts
              (let ((n (eikonal.document:document-node-count
                        (eikonal.editor.surface:document-surface-document transcript))))
                (base:session-set-caret
                 ts (eikonal.document:make-document-position (max 0 (1- n)) 0)))))
          ;; 焦点先落到对话区：编辑区应该保留一根灰光标。
          (eikonal.editor.surface:focus-frame-on frame :transcript)
          (%probe-redisplay frame editor)
          (%probe-redisplay frame transcript)
          (setf cl-user::*state*
                (list :editor editor :transcript transcript
                      :editor-role (eikonal.editor.surface:document-surface-caret-role editor)
                      :transcript-role (eikonal.editor.surface:document-surface-caret-role transcript)
                      :editor-roles (%pane-roles editor)
                      :transcript-roles (%pane-roles transcript)))
          t))
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-inactive-focus-editor :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*roles* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (editor (getf cl-user::*state* :editor))
             (transcript (getf cl-user::*state* :transcript)))
        (eikonal.editor.surface:focus-frame-on frame :editor)
        (%probe-redisplay frame editor)
        (%probe-redisplay frame transcript)
        (setf cl-user::*roles*
              (list :editor-role (eikonal.editor.surface:document-surface-caret-role editor)
                    :transcript-role (eikonal.editor.surface:document-surface-caret-role transcript)
                    :editor-roles (%pane-roles editor)
                    :transcript-roles (%pane-roles transcript))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "caret inactive panes probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-inactive-setup))
       (wait-until (lambda () (or *state* *error*)))
       (if *error*
           (check "setup 没报错" nil (princ-to-string *error*))
           (let ((er (getf *state* :editor-roles))
                 (tr (getf *state* :transcript-roles)))
             (check "焦点在对话区：对话区恰好一条 :caret"
                    (= 1 (getf tr :caret))
                    (format nil "n=~d" (getf tr :caret)))
             (check "焦点在对话区：编辑区保留一条 :caret-inactive"
                    (= 1 (getf er :inactive))
                    (format nil "n=~d" (getf er :inactive)))
             (check "焦点在对话区：编辑区不再画 :caret"
                    (zerop (getf er :caret))
                    (format nil "n=~d" (getf er :caret)))
             (check "焦点在对话区：role 一致"
                    (and (eq (getf *state* :editor-role) :caret-inactive)
                         (eq (getf *state* :transcript-role) :caret))
                    (format nil "editor=~a transcript=~a"
                            (getf *state* :editor-role)
                            (getf *state* :transcript-role)))
             (eikonal.clim:execute-frame-command
              *frame* '(eikonal.editor.base::com-probe-inactive-focus-editor))
             (wait-until (lambda () (or *roles* *error*)))
             (if *error*
                 (check "焦点切到编辑区没报错" nil (princ-to-string *error*))
                 (let ((er (getf *roles* :editor-roles))
                       (tr (getf *roles* :transcript-roles)))
                   (check "焦点在编辑区：编辑区恰好一条 :caret"
                          (= 1 (getf er :caret))
                          (format nil "n=~d" (getf er :caret)))
                   (check "焦点在编辑区：对话区保留一条 :caret-inactive"
                          (= 1 (getf tr :inactive))
                          (format nil "n=~d" (getf tr :inactive)))
                   (check "焦点在编辑区：对话区不再画 :caret"
                          (zerop (getf tr :caret))
                          (format nil "n=~d" (getf tr :caret)))
                   (check "焦点在编辑区：role 一致"
                          (and (eq (getf *roles* :editor-role) :caret)
                               (eq (getf *roles* :transcript-role) :caret-inactive))
                          (format nil "editor=~a transcript=~a"
                                  (getf *roles* :editor-role)
                                  (getf *roles* :transcript-role))))))))
       (check "探针没有 *error*" (null *error*)
              (and *error* (princ-to-string *error*)))
       (format t "~&@@@ CARET-INACTIVE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
       (format t "~&@@@ ~:[CARET-INACTIVE-FAILED~;CARET-INACTIVE-OK~]~%"
               (zerop *failures*))
       (finish-output)
       (uiop:quit (if (zerop *failures*) 0 1)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))
