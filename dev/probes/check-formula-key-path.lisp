;;; check-formula-key-path.lisp --- MC3: 实际 SDL 方向键走 eikonal frame 的 GUI 路径。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-formula-key-path.lisp
;;;   DISPLAY=:0 SDL_VIDEODRIVER=x11 sbcl --non-interactive \
;;;     --load dev/probes/check-formula-key-path.lisp
;;;
;;; check-formula-surface-move.lisp 直接调 surface 入口；本探针补真实键盘事件：
;;; 在 eikonal frame 的 main editor 里放一条公式，把 focus-target 切到 :editor，
;;; 用 SDL keydown/keyup 走命令循环，断言：
;;;   - 文本叶内 Right 逐字符，offset 1 -> 2；
;;;   - 第一格 Left 退出并 deactivate，document caret 落到公式前；
;;;   - 单行 seq Down 退出并 deactivate，不再被公式吞掉。
;;; 也同时验证 focus-target / current-document-session 对公式编辑可见。
;;;
;;; 手动探针，不进 make test。
(unless (uiop:getenv "SDL_VIDEODRIVER")
  (setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"))
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames ".scratch/state-formula-key-path/"
                                   (uiop:getcwd))))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ignore-errors (ql:quickload "eikonal.math" :silent t)))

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
(defvar *session* nil)
(defvar *formula* nil)
(defvar *state* nil)
(defvar *ready* nil)
(defvar *report* nil)
(defvar *error* nil)
(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(eikonal.base:define-mode probe-formula-key-mode
    (:description "Probe formula key path" :lighter "PFK"))
(defmethod eikonal.base:mode-document-capabilities ((mode probe-formula-key-mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(defun probe-formula-key-setup ()
  (let* ((frame eikonal.clim:*application-frame*)
         (pane (frame-main-surface-pane frame))
         (formula (eikonal.math:make-math-formula
                   (eikonal.math:seq (eikonal.math:text "abc")
                                     (eikonal.math:var "x"))
                   :style :inline))
         (document (eikonal.file-io:make-tree-document
                    :nodes (list (eikonal.document:make-text-run "a")
                                 (eikonal.document:make-inline-object formula)
                                 (eikonal.document:make-text-run "b"))))
         (session (eikonal.base:make-document-session
                   document :backend :tree :mode probe-formula-key-mode))
         (view-state (eikonal.base:session-view-state session))
         (state (eikonal.math:ensure-formula-edit-state view-state)))
    (setf cl-user::*session* session
          cl-user::*formula* formula
          cl-user::*state* state)
    (eikonal.editor.surface:document-surface-set-session pane session)
    (set-editor-visible frame t)
    (eikonal.editor.surface:focus-frame-on frame :editor)
    (eikonal.base:session-set-caret
     session (eikonal.document:make-document-position 1 0))
    (let ((eikonal.math::*formula-edit-document* document))
      (eikonal.math:formula-editor-focus state formula '(0) 1))
    (eikonal.editor.surface:document-surface-refresh pane)
    (eikonal.clim:redisplay-frame-panes frame :force-p t)))

(define-internal-command (com-probe-formula-key-setup :command-table global-table) ()
  (handler-case (progn (probe-formula-key-setup)
                       (setf cl-user::*ready* t))
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-formula-key-reset :command-table global-table) ()
  (handler-case
      (let* ((state cl-user::*state*)
             (formula cl-user::*formula*)
             (document (eikonal.base:session-document cl-user::*session*)))
        (let ((eikonal.math::*formula-edit-document* document))
          (eikonal.math:formula-editor-focus state formula '(0) 0))
        (eikonal.editor.surface:document-surface-refresh
         (frame-main-surface-pane eikonal.clim:*application-frame*))
        (setf cl-user::*ready* :reset))
    (error (condition) (setf cl-user::*error* condition))))

(define-internal-command (com-probe-formula-key-report :command-table global-table) ()
  (handler-case
      (let* ((state cl-user::*state*)
             (session cl-user::*session*)
             (frame eikonal.clim:*application-frame*))
        (setf cl-user::*report*
              (list :path (eikonal.math:formula-edit-state-path state)
                    :offset (eikonal.math:formula-edit-state-offset state)
                    :active (eikonal.math:formula-editor-active-p state)
                    :focus (eikonal.editor.surface:focus-target-kind
                            (eikonal.editor.surface:focus-target frame))
                    :caret (eikonal.base:view-state-caret
                            (eikonal.base:session-view-state session)))))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)
(defun push-arrow (key)
  (let* ((top (eikonal.clim:frame-top-level-sheet *frame*))
         (mirror (or (eikonal.clim:sheet-direct-mirror top)
                     (eikonal.clim:sheet-mirrored-ancestor top))))
    (funcall (or (eikonal.editor.platform::%sdl-backend-function
                  "PUSH-KEY-EVENT" mirror)
                 (error "This image has no SDL input backend."))
             mirror key)))

(defun frame-report (label)
  (setf *report* nil)
  (eikonal.clim:execute-frame-command
   *frame* '(eikonal.editor.base::com-probe-formula-key-report))
  (wait-until (lambda () (or *report* *error*)) :seconds 10)
  (format t "~&@@@ ~a：~s~%" label *report*)
  *report*)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "formula key path probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.clim:frame-process *frame*))))
                   (wait-until (lambda () (eikonal.editor.api:editor-window *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-formula-key-setup))
       (wait-until (lambda () (or *ready* *error*)) :seconds 30)
       (check "公式 main editor 就绪且 focus 在编辑区"
              (and (null *error*)
                   (let ((report (frame-report "setup")))
                     (and report
                          (eq :editor (getf report :focus))
                          (eq t (getf report :active))
                          (equal '(0) (getf report :path))
                          (= 1 (getf report :offset))))))
       (when (and *ready* (null *error*))
         (setf *report* nil)
         (push-arrow :scancode-right)
         (sleep 0.5)
         (let ((report (frame-report "after-right")))
           (check "实际 Right：文本叶 offset 1 -> 2"
                  (and (= 2 (getf report :offset))
                       (eq t (getf report :active)))))
         (eikonal.clim:execute-frame-command
          *frame* '(eikonal.editor.base::com-probe-formula-key-reset))
         (sleep 0.5)
         (push-arrow :scancode-left)
         (sleep 0.5)
         (let ((report (frame-report "after-left-boundary")))
           (check "实际 Left：第一格退出并 deactivate"
                  (and (null (getf report :active))
                       (not (eikonal.document:position<
                             (eikonal.document:make-document-position 1 0)
                             (getf report :caret))))))
         (eikonal.clim:execute-frame-command
          *frame* '(eikonal.editor.base::com-probe-formula-key-reset))
         (sleep 0.5)
         (push-arrow :scancode-down)
         (sleep 0.5)
         (let ((report (frame-report "after-down")))
           (check "实际 Down：单行 seq 退出并 deactivate"
                  (null (getf report :active))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 公式实际方向键探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
