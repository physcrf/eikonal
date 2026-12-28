;;; check-chat-persona.lisp --- GM2.2: 顶栏与 M-x chat-persona 共用身份选择卡。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-persona.lisp
;;;
;;; 用临时 chat session，不改真实 ~/.eikonal.d；STORE-NOTE-CHANGE 被计数桩替换。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

;; Personal identities are registered by the user's card file, not the core.
(let ((personal (merge-pathnames ".eikonal.d/personas.lisp" (user-homedir-pathname))))
  (when (probe-file personal)
    (load personal)))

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

(defvar *frame* nil)
(defvar *process* nil)
(defvar *session* nil)
(defvar *old-session* nil)
(defvar *state* nil)
(defvar *store-notes* 0)
(defvar *before-focus* nil)

(defun call-on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame *frame* thunk :seconds 60))

(defun key-event (key-name &optional character)
  (make-instance 'eikonal.clim:key-press-event
                 :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                 :x 0 :y 0 :modifier-state 0
                 :key-name key-name :key-character character))

(defun press (key-name &optional character)
  (eikonal.editor.base::chooser-pane-key-press *state* (key-event key-name character)))

(defun overlay-state ()
  (let* ((entry (first (eikonal.editor.base::frame-chat-overlays *frame*)))
         (pane (getf entry :pane)))
    (and (eq (getf entry :kind) :chooser)
         pane
         (eikonal.editor.base::chooser-pane-state pane))))

(defun choice-label (item)
  (and item (eikonal.editor.base::chooser-item-label item)))

(defun choice-value (item)
  (and item (eikonal.editor.base::chooser-item-value item)))

(defun store-note-original ()
  (symbol-function 'eikonal.chat:chat-store-note-change))

(defun install-store-stub ()
  (setf (symbol-function 'eikonal.chat:chat-store-note-change)
        (lambda (&rest args)
          (declare (ignore args))
          (incf *store-notes*))))

(defun start-frame ()
  (setf *process*
        (eikonal.clim.sys:make-process
         (lambda ()
           (setf *frame* (eikonal.editor.api:make-editor-frame))
           (eikonal.clim:run-frame-top-level *frame*))
         :name "chat persona probe"))
  (and (wait-until (lambda () (and *frame*
                                   (eikonal.editor.api:editor-window *frame*))))
       (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))

(let ((original-store (store-note-original)))
  (unwind-protect
       (progn
         (install-store-stub)
         (check "offline editor frame 起来" (start-frame))
         (when *frame*
           (call-on-frame
            (lambda ()
              (setf *old-session* (eikonal.editor.base:frame-chat-session *frame*))
              (setf *session* (eikonal.chat:make-chat-session :persona :general))
              (setf (eikonal.editor.base:frame-chat-session *frame*) *session*)
              (setf *before-focus*
                    (eikonal.clim:port-keyboard-input-focus
                     (eikonal.clim:port *frame*)))
              nil))
           ;; --- M-x chat-persona：命令走同一张卡。
           (call-on-frame
            (lambda ()
              (let ((eikonal.clim:*application-frame* *frame*))
                (eikonal.editor.base:execute-command
                 *frame* 'eikonal.editor.chat::com-chat-persona))
              (setf *state* (overlay-state))
              nil))
           (check "M-x chat-persona 打开 :chooser 卡"
                  (and *state* (eq :chooser (first (eikonal.editor.base::overlay-z-order *frame*)))))
           (check "当前身份 general（状态栏短标签 assistant）是默认高亮"
                  (and (equal "assistant" (choice-label
                                           (eikonal.editor.base::chooser-pane-current-item
                                            *state*)))
                       (eq :general (choice-value
                                     (eikonal.editor.base::chooser-pane-current-item
                                      *state*))))
                  (format nil "~s" (choice-label
                                    (eikonal.editor.base::chooser-pane-current-item *state*))))
             (let* ((items (eikonal.editor.base::chooser-pane-state-items *state*))
                  (position (position :general items :key #'choice-value)))
             (check "条目数 = 登记身份数，当前项 general 有标记"
                    (and (= (length items)
                            (length (rest (eikonal.chat:chat-persona-names))))
                         position
                         (eikonal.editor.base::chooser-item-current-p
                          (nth position items)))))
           (let ((notes-before *store-notes*))
             (let* ((items (eikonal.editor.base::chooser-pane-state-items *state*))
                    (position (position :general items :key #'choice-value))
                    (expected (nth (1- position) items))
                    (expected-value (choice-value expected))
                    (expected-label (choice-label expected)))
             (call-on-frame
              (lambda ()
                (press :up)
                (check (format nil "↑ 从 general 到 ~a" expected-label)
                       (equal expected-label
                              (choice-label
                               (eikonal.editor.base::chooser-pane-current-item *state*))))
                (press :return #\Return)
                nil))
             (check "选完写回 session persona"
                    (eq expected-value (eikonal.chat:chat-session-persona *session*)))
             (check "选完调用 CHAT-STORE-NOTE-CHANGE"
                    (= (1+ notes-before) *store-notes*))
             (check "卡片关闭且焦点恢复"
                    (and (null (eikonal.editor.base::overlay-z-order *frame*))
                         (eq *before-focus*
                             (eikonal.clim:port-keyboard-input-focus
                              (eikonal.clim:port *frame*)))))))
           ;; --- 顶栏身份标签：同一张卡，从首个登记身份开始。
           (call-on-frame
            (lambda ()
              (setf (eikonal.chat:chat-session-persona *session*) nil)
              (eikonal.editor.base::ai-status-choose-persona *frame*)
              (setf *state* (overlay-state))
              nil))
           (check "顶栏打开同一张身份卡"
                  (and *state* (eq :chooser (first (eikonal.editor.base::overlay-z-order *frame*)))))
           (check "身份为 NIL 时默认选中第一个登记身份"
                  (let ((items (eikonal.editor.base::chooser-pane-state-items *state*)))
                    (equal (choice-label (first items))
                           (choice-label
                            (eikonal.editor.base::chooser-pane-current-item *state*)))))
           (let ((notes-before *store-notes*))
             (call-on-frame
              (lambda ()
                (press :down)
                (press :return #\Return)
                nil))
             (check "顶栏选 Lisp master 写回"
                    (and (eq :lisp-master (eikonal.chat:chat-session-persona *session*))
                         (= (1+ notes-before) *store-notes*))))
           ;; --- Esc 不改 session。
           (call-on-frame
            (lambda ()
              (eikonal.editor.base::ai-status-choose-persona *frame*)
              (setf *state* (overlay-state))
              nil))
           (let ((notes-before *store-notes*))
             (call-on-frame (lambda () (press :escape)))
             (check "Esc 取消不改 persona、不落盘"
                    (and (eq :lisp-master (eikonal.chat:chat-session-persona *session*))
                         (= notes-before *store-notes*)
                         (null (eikonal.editor.base::overlay-z-order *frame*)))))
           ;; 还原现场。
           (call-on-frame
            (lambda ()
              (setf (eikonal.editor.base:frame-chat-session *frame*) *old-session*)
              nil))))
    (setf (symbol-function 'eikonal.chat:chat-store-note-change) original-store)
    (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
    (when *process* (ignore-errors (eikonal.clim.sys::destroy-process *process*)))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
