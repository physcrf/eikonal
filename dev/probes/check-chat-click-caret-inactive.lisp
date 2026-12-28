;;; check-chat-click-caret-inactive.lisp --- 点对话区后旧编辑区光标必须失焦变灰。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-chat-click-caret-inactive.lisp
;;;
;;; 用户 2026-12-28：聊天面板和编辑面板的光标同时都是激活的蓝色。
;;; 点对话区的 :after 处理器只重画输入框与对话区，旧编辑区没有重画，
;;; 所以编辑区 decoration 里还留着 :caret，dialogue 又画了新的 :caret。
;;; 这里在焦点位于编辑区时真的排一个对话区左键事件，随后**不强制重画**，
;;; 直接读两块窗格的 decoration role：
;;;   编辑区：:caret-inactive 一条、:caret 零条；对话区：:caret 一条。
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

(defun %probe-role-decorations (pane role)
  (remove-if-not (lambda (decoration)
                   (eq (eikonal.clim:decoration-role decoration) role))
                 (eikonal.clim:pane-decorations pane)))

(defun %probe-pane-roles (pane)
  (when pane
    (list :caret (length (%probe-role-decorations pane :caret))
          :inactive (length (%probe-role-decorations pane :caret-inactive)))))

(define-internal-command (com-probe-chat-click-setup :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*state* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*))
        (set-chat-visible frame t :refresh-panes nil)
        (set-editor-visible frame t :refresh-panes nil)
        (eikonal.clim:layout-frame frame 1200 900)
        (relayout-frame frame)
        (let ((chat (eikonal.editor.chat::frame-chat-session frame)))
          (eikonal.editor.chat:enable-chat-transcript-surface frame)
          (dotimes (i 3)
            (eikonal.chat:chat-append-message
             chat :assistant "probe transcript line with a little body text"))
          (eikonal.editor.chat:refresh-chat-transcript frame :force-follow t)
          (sleep 0.2))
        (let* ((editor (frame-main-surface-pane frame))
               (transcript
                 (eikonal.editor.chat::frame-chat-transcript-surface-pane frame)))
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
          ;; 起点：焦点在编辑区，编辑区是活动蓝光标，对话区是失焦灰光标。
          (eikonal.editor.surface:focus-frame-on frame :editor)
          (eikonal.clim:redisplay-frame-pane frame editor :force-p t)
          (eikonal.clim:redisplay-frame-pane frame transcript :force-p t)
          (setf cl-user::*state*
                (list :editor editor
                      :transcript transcript
                      :pre-editor (%probe-pane-roles editor)
                      :pre-transcript (%probe-pane-roles transcript))))
        t)
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-chat-click-transcript :command-table global-table) ()
  (setf cl-user::*error* nil)
  (handler-case
      (let* ((transcript (getf cl-user::*state* :transcript))
             (region (eikonal.clim:sheet-region transcript)))
        (unless transcript (error "没有对话区窗格"))
        (multiple-value-bind (x0 y0 x1 y1)
            (eikonal.clim:bounding-rectangle* region)
          (declare (ignore x0 y0))
          (eikonal.clim:queue-event
           transcript
           (make-instance 'eikonal.clim:pointer-button-press-event
                          :sheet transcript
                          :x (round x1 2)
                          :y (round y1 2)
                          :button eikonal.clim:+pointer-left-button+
                          :modifier-state 0))))
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-chat-click-read :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*roles* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (editor (getf cl-user::*state* :editor))
             (transcript (getf cl-user::*state* :transcript)))
        (setf cl-user::*roles*
              (list :focus (eikonal.editor.surface:focus-target-kind
                            (eikonal.editor.surface:focus-target frame))
                    :editor (%probe-pane-roles editor)
                    :transcript (%probe-pane-roles transcript))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat click caret probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-chat-click-setup))
       (wait-until (lambda () (or *state* *error*)))
       (if *error*
           (check "setup 没报错" nil (princ-to-string *error*))
           (let ((pre-editor (getf *state* :pre-editor))
                 (pre-transcript (getf *state* :pre-transcript)))
             (check "起点：编辑区恰好一条 :caret"
                    (= 1 (getf pre-editor :caret))
                    (format nil "~s" pre-editor))
             (check "起点：对话区恰好一条 :caret-inactive"
                    (= 1 (getf pre-transcript :inactive))
                    (format nil "~s" pre-transcript))
             (eikonal.clim:execute-frame-command
              *frame* '(eikonal.editor.base::com-probe-chat-click-transcript))
             (check "点对话区后焦点到对话区"
                    (wait-until
                     (lambda ()
                       (eq :transcript
                           (eikonal.editor.surface:focus-target-kind
                            (eikonal.editor.surface:focus-target *frame*))))
                     :seconds 5))
             (eikonal.clim:execute-frame-command
              *frame* '(eikonal.editor.base::com-probe-chat-click-read))
             (wait-until (lambda () (or *roles* *error*)))
             (if *error*
                 (check "点击后读角色没报错" nil (princ-to-string *error*))
                 (let ((editor (getf *roles* :editor))
                       (transcript (getf *roles* :transcript)))
                   (check "点对话区后焦点是对话区"
                          (eq :transcript (getf *roles* :focus))
                          (format nil "focus=~s" (getf *roles* :focus)))
                   (check "点对话区后编辑区不再有活动蓝光标"
                          (zerop (getf editor :caret))
                          (format nil "~s" editor))
                   (check "点对话区后编辑区保留一条失焦灰光标"
                          (= 1 (getf editor :inactive))
                          (format nil "~s" editor))
                   (check "点对话区后对话区恰好一条活动蓝光标"
                          (= 1 (getf transcript :caret))
                          (format nil "~s" transcript)))))))
       (check "探针没有 *error*" (null *error*)
              (and *error* (princ-to-string *error*)))
       (format t "~&@@@ CHAT-CLICK-CARET：检查数 = ~d，失败数 = ~d~%"
               *checks* *failures*)
       (finish-output)
       (uiop:quit (if (zerop *failures*) 0 1)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))
