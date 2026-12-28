;;; check-app-singleton.lisp --- APP1：每 frame 每类 app 恰一个，且两类可以同时可见。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-app-singleton.lisp
;;;
;;; 手动探针，不进 make test。覆盖：两个稳定 app 实例；新建标签/分窗/聊天会话/清单/
;;; dired 不产生第二个 app；第二个同类 app 构造被拒绝；Chat/Editor 可同时可见；C-x e
;;; 只改 Editor；两个都不可见仍被禁止；没有 frame-active-app / switch-app 符号。
(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "DEEPSEEK_API_KEY") "app-singleton-probe")
(let ((stamp (random 1000000)))
  (setf (uiop:getenv "EIKONAL_STATE_DIR")
        (format nil "/tmp/eikonal-app-singleton-state-~a/" stamp))
  (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR")
        (format nil "/tmp/eikonal-app-singleton-auto-~a/" stamp)))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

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
  (merge-pathnames (format nil "eikonal-app-singleton-files-~d/" (random 1000000))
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

(defun chat-app () (eikonal.editor.base:frame-chat-app *frame*))
(defun editor-app () (eikonal.editor.base:frame-editor-app *frame*))
(defun same-apps-p (chat editor)
  "CHAT/EDITOR 仍是 frame 现在持有的两个实例。"
  (and (eq chat (chat-app)) (eq editor (editor-app))))

(defun check-apps (chat editor label)
  (check label (same-apps-p chat editor)
         (format nil "chat=~a editor=~a"
                 (eikonal.editor.base:app-kind chat)
                 (eikonal.editor.base:app-kind editor))))

(defun run-app-singleton-scenario ()
  (let ((eikonal.clim:*application-frame* *frame*))
    (let ((chat (chat-app))
          (editor (editor-app)))
      (check "frame 同时持有 chat-app 与 editor-app 两个实例"
             (and chat editor (typep chat 'eikonal.editor.base:chat-app)
                  (typep editor 'eikonal.editor.base:editor-app)))
      (check "app kind 分别为 :CHAT / :EDITOR"
             (and (eq (eikonal.editor.base:app-kind chat) :chat)
                  (eq (eikonal.editor.base:app-kind editor) :editor)))
      (check "app 根窗格分别指向聊天列槽与编辑区列"
             (and (eq (eikonal.editor.base:app-root-pane chat)
                      (eikonal.editor.base::frame-chat-slot *frame*))
                  (eq (eikonal.editor.base:app-root-pane editor)
                      (eikonal.editor.base::frame-editor-column *frame*))))
      (check "无文件启动：Chat 可见、Editor 隐藏，两个 app 都存在"
             (and (eikonal.editor.base:frame-chat-visible-p *frame*)
                  (not (eikonal.editor.base:frame-editor-visible-p *frame*))
                  (eq (eikonal.editor.base:app-visible-p chat)
                      (eikonal.editor.base:frame-chat-visible-p *frame*))
                  (eq (eikonal.editor.base:app-visible-p editor)
                      (eikonal.editor.base:frame-editor-visible-p *frame*))))
      (check "frame 的可见性访问器委托给 app 状态"
             (and (eq (eikonal.editor.base:app-visible-p chat) t)
                  (eq (eikonal.editor.base:app-visible-p editor) nil)))

      ;; 第二个同类实例在结构上被拒绝；已有实例不变。
      (check "构造第二个 chat-app 被拒绝"
             (handler-case
                 (progn (make-instance 'eikonal.editor.base:chat-app :frame *frame*) nil)
               (error () t)))
      (check "构造第二个 editor-app 被拒绝"
             (handler-case
                 (progn (make-instance 'eikonal.editor.base:editor-app :frame *frame*) nil)
               (error () t)))
      (check-apps chat editor "拒绝第二个实例后两个 app 未变")

      ;; 两类可以同时可见。
      (eikonal.editor.base:set-editor-visible *frame* t)
      (sleep 0.05)
      (check "Chat 与 Editor 可以同时可见"
             (and (eikonal.editor.base:frame-chat-visible-p *frame*)
                  (eikonal.editor.base:frame-editor-visible-p *frame*)
                  (eikonal.editor.base:app-visible-p chat)
                  (eikonal.editor.base:app-visible-p editor)))
      (check-apps chat editor "同时显示后两个 app 未变")

      ;; C-x e 只切 Editor 可见性，不动 Chat。
      (let ((chat-before (eikonal.editor.base:frame-chat-visible-p *frame*))
            (editor-before (eikonal.editor.base:frame-editor-visible-p *frame*)))
        (eikonal.clim:execute-frame-command *frame*
          '(eikonal.editor.base::com-toggle-editor))
        (sleep 0.05)
        (check "C-x e 只切换 Editor，Chat 可见性不变"
               (and (eq (eikonal.editor.base:frame-chat-visible-p *frame*) chat-before)
                    (eq (eikonal.editor.base:frame-editor-visible-p *frame*)
                        (not editor-before)))))
      ;; 两个都不可见仍被禁止：只剩 Editor 时收起它，会把 Chat 放回来。
      (eikonal.editor.base:set-chat-visible *frame* nil)
      (sleep 0.05)
      (check "隐藏 Chat 不影响 Editor app 和 Editor 可见性"
             (and (not (eikonal.editor.base:frame-chat-visible-p *frame*))
                  (eikonal.editor.base:frame-editor-visible-p *frame*)
                  (eq editor (editor-app))))
      (eikonal.editor.base:set-editor-visible *frame* nil)
      (sleep 0.05)
      (check "两个都不可见被禁止：收起 Editor 后 Chat 自动放回"
             (eikonal.editor.base:frame-chat-visible-p *frame*))
      (eikonal.editor.base:set-editor-visible *frame* t)
      (eikonal.editor.base:set-chat-visible *frame* t)
      (sleep 0.05)
      (check "恢复后两列同时可见"
             (and (eikonal.editor.base:frame-chat-visible-p *frame*)
                  (eikonal.editor.base:frame-editor-visible-p *frame*)))

      ;; 新建标签、分窗、聊天会话、临时页只增加内部对象。
      (eikonal.editor.base::open-path
       (namestring (merge-pathnames "one.txt" *files-root*)))
      (sleep 0.05)
      (check "打开文件进入 Editor 标签表且 app 不变"
             (and (some (lambda (tab)
                          (equal (eikonal.editor.base::tab-title tab) "one.txt"))
                        (eikonal.editor.base::frame-tabs *frame*))
                  (same-apps-p chat editor)))
      (eikonal.editor.base::split-window-in-frame *frame* :horizontal)
      (sleep 0.05)
      (check "分窗只增加 Editor 内部窗格且 app 不变"
             (and (>= (length (eikonal.editor.base::frame-main-surface-extra-panes
                               *frame*))
                      1)
                  (same-apps-p chat editor)
                  (eq (eikonal.editor.base:app-root-pane editor)
                      (eikonal.editor.base::frame-editor-column *frame*))))
      ;; 新聊天会话（C-x n）不创建第二个 Chat app。
      (eikonal.clim:execute-frame-command *frame*
        '(eikonal.editor.chat::com-new-chat))
      (sleep 0.1)
      (check "新建聊天会话后 Chat app 仍是同一个"
             (same-apps-p chat editor))
      ;; dired 临时页与 *Chats* 清单都不是第三个 app。
      (ensure-directories-exist (merge-pathnames "sub/" *files-root*))
      (let ((tabs-before (length (eikonal.editor.base::frame-tabs *frame*))))
        (eikonal.editor.base::open-path
         (namestring (merge-pathnames "sub/" *files-root*)))
        (sleep 0.1)
        (check "dired 临时页不增加标签、不创建 app"
               (and (eikonal.editor.base::temporary-document-open-p *frame*)
                    (= (length (eikonal.editor.base::frame-tabs *frame*)) tabs-before)
                    (same-apps-p chat editor)))
        (eikonal.editor.base::close-temporary-page *frame*)
        (sleep 0.05))
      (let ((tabs-before (length (eikonal.editor.base::frame-tabs *frame*))))
        (eikonal.editor.chat:list-chats)
        (sleep 0.1)
        (check "*Chats* 清单是临时页，不创建第二个 Chat app"
               (and (or (eikonal.editor.base::%temporary-window-of-frame *frame*)
                        (eikonal.editor.base::temporary-document-open-p *frame*))
                    (= (length (eikonal.editor.base::frame-tabs *frame*)) tabs-before)
                    (same-apps-p chat editor)))
        (eikonal.editor.base::close-temporary-page *frame*)
        (sleep 0.05))

      (check "所有内部对象操作后仍是同一对稳定 app"
             (same-apps-p chat editor))
      (check "没有 frame-active-app / switch-app 的二选一 API"
             (and (null (find-symbol "FRAME-ACTIVE-APP" "EIKONAL.EDITOR.BASE"))
                  (null (find-symbol "SWITCH-APP" "EIKONAL.EDITOR.BASE"))
                  (null (find-symbol "SWITCH-APP" "EIKONAL.EDITOR.CHAT")))))
    t))

(unwind-protect
     (progn
       (write-text-file "one.txt" "one\n")
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal app singleton probe"))
       (unless (and (wait-until (lambda ()
                                  (and *frame*
                                       (eikonal.editor.api:editor-window *frame*))))
                    (wait-until (lambda () (eikonal.clim:frame-process *frame*))))
         (error "editor frame did not start"))
       (eikonal.editor.platform:editor-call-on-frame
        *frame*
        (lambda ()
          (let ((*standard-output* *probe-output*))
            (run-app-singleton-scenario)))
        :seconds 120))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree *files-root* :validate t)))

(format t "~&@@@ app 单例探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
