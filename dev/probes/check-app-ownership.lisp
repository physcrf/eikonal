;;; check-app-ownership.lisp --- APP1：Chat/Editor UI 状态由各自 app 拥有，frame 委托。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-app-ownership.lisp
;;;
;;; 手动探针，不进 make test。用 MOP 检查 frame 槽不再持有 chat/editor 状态；frame 兼容
;;; 访问器读写 app；焦点记忆、隐藏再显示后草稿/会话/标签/分窗/根窗格都留在 app 对象里。
(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "DEEPSEEK_API_KEY") "app-ownership-probe")
(let ((stamp (random 1000000)))
  (setf (uiop:getenv "EIKONAL_STATE_DIR")
        (format nil "/tmp/eikonal-app-ownership-state-~a/" stamp))
  (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR")
        (format nil "/tmp/eikonal-app-ownership-auto-~a/" stamp)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))
(defvar *checks* 0)
(defvar *failures* 0)
(defvar *probe-output* *standard-output*)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)
(defvar *frame* nil)
(defvar *process* nil)
(defparameter *files-root*
  (merge-pathnames (format nil "eikonal-app-ownership-files-~d/" (random 1000000))
                   (uiop:temporary-directory)))
(when (uiop:directory-exists-p *files-root*)
  (uiop:delete-directory-tree *files-root* :validate t))
(ensure-directories-exist *files-root*)
(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))
(defun write-text-file (name text)
  (let ((path (merge-pathnames name *files-root*)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (write-string text out))
    path))

(defun slot-names (class-designator)
  (let ((class (if (symbolp class-designator)
                   (find-class class-designator)
                   class-designator)))
    (mapcar #'sb-mop:slot-definition-name
            (sb-mop:class-slots class))))
(defun slot-named-p (slots name)
  (some (lambda (slot) (string= (symbol-name slot) name)) slots))

(defun run-app-ownership-scenario ()
  (let* ((eikonal.clim:*application-frame* *frame*)
         (chat (eikonal.editor.base:frame-chat-app *frame*))
         (editor (eikonal.editor.base:frame-editor-app *frame*))
         (frame-slots (slot-names (class-of *frame*)))
         (chat-slots (slot-names 'eikonal.editor.base:chat-app))
         (editor-slots (slot-names 'eikonal.editor.base:editor-app)))
    ;; frame 只留共享服务与两个 app 引用；Chat/Editor 状态在各自 app 上。
    (check "frame 槽含两个 app 引用和共享服务"
           (and (slot-named-p frame-slots "CHAT-APP")
                (slot-named-p frame-slots "EDITOR-APP")
                (slot-named-p frame-slots "FOCUS-MANAGER")
                (slot-named-p frame-slots "USER-QUESTION")
                (slot-named-p frame-slots "COMPLETION-SESSION")
                (slot-named-p frame-slots "WINDOW-SIZE")))
    (check "frame 不再有 Chat/Editor 状态槽"
           (and (not (slot-named-p frame-slots "CHAT-SESSION"))
                (not (slot-named-p frame-slots "CHAT-FOCUS"))
                (not (slot-named-p frame-slots "CHAT-VISIBLE-P"))
                (not (slot-named-p frame-slots "CHAT-RACK"))
                (not (slot-named-p frame-slots "QUESTION-FOCUS"))
                (not (slot-named-p frame-slots "TABS"))
                (not (slot-named-p frame-slots "SPLIT-RACK"))
                (not (slot-named-p frame-slots "EDITOR-VISIBLE-P"))
                (not (slot-named-p frame-slots "EDITOR-COLUMN"))
                (not (slot-named-p frame-slots "MAIN-SURFACE-PANE"))
                (not (slot-named-p frame-slots "ACTIVE-APP"))))
    (check "Chat app 拥有 Chat 状态与 focus-memory/root-pane/visible-p"
           (and (slot-named-p chat-slots "CHAT-SESSION")
                (slot-named-p chat-slots "CHAT-INPUT-DRAFTS")
                (slot-named-p chat-slots "CHAT-FOCUS")
                (slot-named-p chat-slots "QUESTION-FOCUS")
                (slot-named-p chat-slots "CHAT-RACK")
                (slot-named-p chat-slots "ROOT-PANE")
                (slot-named-p chat-slots "VISIBLE-P")
                (slot-named-p chat-slots "FOCUS-MEMORY")
                (not (slot-named-p chat-slots "TABS"))))
    (check "Editor app 拥有 Editor 状态与 focus-memory/root-pane/visible-p"
           (and (slot-named-p editor-slots "TABS")
                (slot-named-p editor-slots "TAB-HISTORY")
                (slot-named-p editor-slots "SPLIT-RACK")
                (slot-named-p editor-slots "MAIN-SURFACE-PANE")
                (slot-named-p editor-slots "EDITOR-COLUMN")
                (slot-named-p editor-slots "BUFFER-ORDER")
                (slot-named-p editor-slots "ROOT-PANE")
                (slot-named-p editor-slots "VISIBLE-P")
                (slot-named-p editor-slots "FOCUS-MEMORY")
                (not (slot-named-p editor-slots "CHAT-SESSION"))))

    ;; frame 兼容访问器与 app 槽双向一致。
    (let ((old-chat (eikonal.editor.base:frame-chat-input-intent-draft *frame*))
          (old-editor (eikonal.editor.base:frame-main-surface-auto-p *frame*)))
      (setf (eikonal.editor.base:frame-chat-input-intent-draft *frame*) "from-frame")
      (check "frame Chat 兼容访问器写进 Chat app"
             (equal (eikonal.editor.base::app-chat-input-intent-draft chat)
                    "from-frame"))
      (setf (eikonal.editor.base::app-chat-input-intent-draft chat) "from-app")
      (check "Chat app 槽变化由 frame 兼容访问器读到"
             (equal (eikonal.editor.base:frame-chat-input-intent-draft *frame*)
                    "from-app"))
      (setf (eikonal.editor.base:frame-chat-input-intent-draft *frame*) old-chat)
      (setf (eikonal.editor.base:frame-main-surface-auto-p *frame*) (not old-editor))
      (check "frame Editor 兼容访问器写进 Editor app"
             (eq (eikonal.editor.base::app-main-surface-auto-p editor)
                 (not old-editor)))
      (setf (eikonal.editor.base::app-main-surface-auto-p editor) old-editor)
      (check "Editor app 槽变化由 frame 兼容访问器读到"
             (eq (eikonal.editor.base:frame-main-surface-auto-p *frame*) old-editor)))

    ;; 可见性也是 app 的状态，frame 兼容访问器只是委托。
    (eikonal.editor.base:set-editor-visible *frame* t)
    (eikonal.editor.base:set-chat-visible *frame* t)
    (check "可见性兼容访问器与 app-visible-p 一致"
           (and (eq (eikonal.editor.base:frame-chat-visible-p *frame*)
                    (eikonal.editor.base:app-visible-p chat))
                (eq (eikonal.editor.base:frame-editor-visible-p *frame*)
                    (eikonal.editor.base:app-visible-p editor))))

    ;; 焦点记忆：Chat 记 :INPUT 不被隐藏清掉；Editor 记当前编辑窗格。
    (eikonal.editor.surface:focus-frame-on *frame* :input)
    (check "Chat app 的 focus-memory 记录当前聊天焦点"
           (and (eq (eikonal.editor.base:frame-chat-focus *frame*) :input)
                (eq (eikonal.editor.base:app-focus-memory chat) :input)))
    (eikonal.editor.surface:focus-frame-on *frame* :editor)
    (check "去 Editor 后 Chat 当前焦点清空但记忆仍在"
           (and (null (eikonal.editor.base:frame-chat-focus *frame*))
                (eq (eikonal.editor.base:app-focus-memory chat) :input)))
    (check "Editor app 的 focus-memory 记录当前编辑窗格"
           (and (eikonal.editor.base:app-focus-memory editor)
                (or (eq (eikonal.editor.base:app-focus-memory editor)
                        (eikonal.editor.api:editor-window *frame*))
                    (eq (eikonal.editor.base:app-focus-memory editor)
                        (eikonal.editor.base:frame-main-surface-pane *frame*)))))

    ;; 开一个标签、一个新聊天会话，再隐藏再显示，状态都留在 app 内。
    (eikonal.editor.base::open-path
     (namestring (merge-pathnames "one.txt" *files-root*)))
    (sleep 0.05)
    (eikonal.clim:execute-frame-command *frame*
      '(eikonal.editor.chat::com-new-chat))
    (sleep 0.1)
    (setf (eikonal.editor.base:frame-chat-input-intent-draft *frame*) "keep-this-draft")
    (let ((tabs (eikonal.editor.base::frame-tabs *frame*))
          (page (eikonal.editor.base::frame-current-tab *frame*))
          (session (eikonal.editor.base:frame-chat-session *frame*))
          (main-pane (eikonal.editor.base:frame-main-surface-pane *frame*))
          (main-session (eikonal.editor.base:frame-main-surface-session *frame*))
          (chat-root (eikonal.editor.base:app-root-pane chat))
          (editor-root (eikonal.editor.base:app-root-pane editor)))
      (check "隐藏前有会话/标签/根窗格可供保留"
             (and session (eikonal.editor.base::frame-tab-bar *frame*)
                  tabs page main-pane main-session chat-root editor-root))
      (eikonal.editor.base:set-chat-visible *frame* nil)
      (sleep 0.05)
      (check "隐藏 Chat 保留 app、会话、草稿、根窗格"
             (and (not (eikonal.editor.base:frame-chat-visible-p *frame*))
                  (eq chat (eikonal.editor.base:frame-chat-app *frame*))
                  (eq session (eikonal.editor.base:frame-chat-session *frame*))
                  (equal (eikonal.editor.base:frame-chat-input-intent-draft *frame*)
                         "keep-this-draft")
                  (eq chat-root (eikonal.editor.base:app-root-pane chat))
                  (eq (eikonal.editor.base:app-focus-memory chat) :input)))
      (eikonal.editor.base:set-chat-visible *frame* t)
      (sleep 0.05)
      (check "显示回 Chat 后会话/草稿/焦点记忆仍在"
             (and (eq session (eikonal.editor.base:frame-chat-session *frame*))
                  (equal (eikonal.editor.base:frame-chat-input-intent-draft *frame*)
                         "keep-this-draft")
                  (eq (eikonal.editor.base:app-focus-memory chat) :input)))
      (eikonal.editor.base:set-editor-visible *frame* nil)
      (sleep 0.05)
      (check "隐藏 Editor 保留 app、标签、当前页、主窗格、根窗格"
             (and (not (eikonal.editor.base:frame-editor-visible-p *frame*))
                  (eq editor (eikonal.editor.base:frame-editor-app *frame*))
                  (eq tabs (eikonal.editor.base::frame-tabs *frame*))
                  (eq page (eikonal.editor.base::frame-current-tab *frame*))
                  (eq main-pane (eikonal.editor.base:frame-main-surface-pane *frame*))
                  (eq main-session (eikonal.editor.base:frame-main-surface-session *frame*))
                  (eq editor-root (eikonal.editor.base:app-root-pane editor))
                  (eq (eikonal.editor.base:app-focus-memory editor) main-pane)))
      (eikonal.editor.base:set-editor-visible *frame* t)
      (sleep 0.05)
      (check "显示回 Editor 后标签/当前页/主窗格仍在"
             (and (eq tabs (eikonal.editor.base::frame-tabs *frame*))
                  (eq page (eikonal.editor.base::frame-current-tab *frame*))
                  (eq main-pane (eikonal.editor.base:frame-main-surface-pane *frame*))
                  (eq main-session (eikonal.editor.base:frame-main-surface-session *frame*))))
      (setf (eikonal.editor.base:frame-chat-input-intent-draft *frame*) nil))
    t))

(unwind-protect
     (progn
       (write-text-file "one.txt" "one\n")
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal app ownership probe"))
       (unless (and (wait-until (lambda ()
                                  (and *frame*
                                       (eikonal.editor.api:editor-window *frame*))))
                    (wait-until (lambda () (eikonal.clim:frame-process *frame*))))
         (error "editor frame did not start"))
       (eikonal.editor.platform:editor-call-on-frame
        *frame*
        (lambda ()
          (let ((*standard-output* *probe-output*))
            (run-app-ownership-scenario)))
        :seconds 120))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree *files-root* :validate t)))

(format t "~&@@@ app 所有权探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
