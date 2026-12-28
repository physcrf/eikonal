;;; check-app-behavior.lisp --- APP1：两 app 并存时的启动/显隐/焦点/快捷键行为保持。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-app-behavior.lisp
;;;
;;; 手动探针，不进 make test。本探针用 EIKONAL_OPEN_FILE 启动，验证「有文件启动 = Chat +
;;; Editor 同时可见」；无文件启动（Chat 可见、Editor 隐藏）由 check-app-singleton 覆盖。
;;; 再验证 C-x e 不动 Chat、聊天里打开文件保留 Chat、M-左右搬焦点、Escape 只开/收
;;; Editor，以及帮助/临时页只作为辅助视图、不创建第三个 app。
(cl:in-package #:cl-user)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "DEEPSEEK_API_KEY") "app-behavior-probe")
(let ((stamp (random 1000000)))
  (setf (uiop:getenv "EIKONAL_STATE_DIR")
        (format nil "/tmp/eikonal-app-behavior-state-~a/" stamp))
  (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR")
        (format nil "/tmp/eikonal-app-behavior-auto-~a/" stamp)))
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
  (merge-pathnames (format nil "eikonal-app-behavior-files-~d/" (random 1000000))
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

(defun app-pair ()
  (values (eikonal.editor.base:frame-chat-app *frame*)
          (eikonal.editor.base:frame-editor-app *frame*)))
(defun same-apps-p (chat editor)
  (and (eq chat (eikonal.editor.base:frame-chat-app *frame*))
       (eq editor (eikonal.editor.base:frame-editor-app *frame*))))
(defun current-title ()
  (let ((tab (eikonal.editor.base::frame-current-tab *frame*)))
    (and tab (eikonal.editor.base::tab-title tab))))

(defun run-app-behavior-scenario ()
  (let ((eikonal.clim:*application-frame* *frame*))
    (multiple-value-bind (chat editor) (app-pair)
      (check "有文件启动：两个 app 实例都存在"
             (and chat editor
                  (eq (eikonal.editor.base:app-kind chat) :chat)
                  (eq (eikonal.editor.base:app-kind editor) :editor)))
      (check "有文件启动：Chat 与 Editor 同时可见，文件成为当前页"
             (and (eikonal.editor.base:frame-chat-visible-p *frame*)
                  (eikonal.editor.base:frame-editor-visible-p *frame*)
                  (equal (current-title) "one.txt"))
             (format nil "chat=~s editor=~s current=~a"
                     (eikonal.editor.base:frame-chat-visible-p *frame*)
                     (eikonal.editor.base:frame-editor-visible-p *frame*)
                     (current-title)))

      ;; C-x e 只动 Editor，不搬 Chat 焦点。
      (eikonal.editor.surface:focus-frame-on *frame* :input)
      (let ((chat-before (eikonal.editor.base:frame-chat-visible-p *frame*))
            (focus-before (eikonal.editor.base:frame-chat-focus *frame*)))
        (eikonal.clim:execute-frame-command *frame*
          '(eikonal.editor.base::com-toggle-editor))
        (sleep 0.05)
        (check "C-x e 只切 Editor，不隐藏 Chat、不搬走聊天焦点"
               (and (eq (eikonal.editor.base:frame-chat-visible-p *frame*) chat-before)
                    (not (eikonal.editor.base:frame-editor-visible-p *frame*))
                    (eq (eikonal.editor.base:frame-chat-focus *frame*) focus-before)))
        (eikonal.clim:execute-frame-command *frame*
          '(eikonal.editor.base::com-toggle-editor))
        (sleep 0.05))
      (check "C-x e 再次切换后两列同时可见"
             (and (eikonal.editor.base:frame-chat-visible-p *frame*)
                  (eikonal.editor.base:frame-editor-visible-p *frame*)))

      ;; 从聊天焦点打开文件：Editor 补显示，Chat 保持自己的可见性。
      (eikonal.editor.base:set-editor-visible *frame* nil)
      (eikonal.editor.surface:focus-frame-on *frame* :input)
      (sleep 0.05)
      (eikonal.editor.base::open-path
       (namestring (merge-pathnames "two.txt" *files-root*)))
      (sleep 0.05)
      (check "聊天里打开文件：Editor 显示，Chat 不被关闭"
             (and (eikonal.editor.base:frame-chat-visible-p *frame*)
                  (eikonal.editor.base:frame-editor-visible-p *frame*)
                  (equal (current-title) "two.txt")
                  (same-apps-p chat editor)))

      ;; M-左 / M-右 只搬焦点；不隐藏另一个 app。
      (eikonal.editor.surface:focus-frame-on *frame* :editor)
      (eikonal.editor.chat::window-focus-left *frame*)
      (sleep 0.05)
      (check "M-左 从 Editor 进 Chat，两列都还在"
             (and (eikonal.editor.base:frame-chat-focus *frame*)
                  (eikonal.editor.base:frame-chat-visible-p *frame*)
                  (eikonal.editor.base:frame-editor-visible-p *frame*)
                  (same-apps-p chat editor))
             (format nil "focus=~s" (eikonal.editor.base:frame-chat-focus *frame*)))
      (eikonal.editor.chat::window-focus-right *frame*)
      (sleep 0.05)
      (check "M-右 回 Editor，不关闭 Chat"
             (and (null (eikonal.editor.base:frame-chat-focus *frame*))
                  (eikonal.editor.base:frame-chat-visible-p *frame*)
                  (eikonal.editor.base:frame-editor-visible-p *frame*)
                  (same-apps-p chat editor)))

      ;; Escape（焦点在输入框）只开/收 Editor，Chat 保持可见。
      (eikonal.editor.surface:focus-frame-on *frame* :input)
      (let ((command (eikonal.editor.base::focus-escape *frame*)))
        (sleep 0.05)
        (check "Escape（输入框）落到开/收 Editor，不隐藏 Chat"
               (and (eq command 'eikonal.editor.chat:com-chat-toggle-editor)
                    (eikonal.editor.base:frame-chat-visible-p *frame*)
                    (not (eikonal.editor.base:frame-editor-visible-p *frame*)))
               (format nil "command=~s" command)))
      (let ((command (eikonal.editor.base::focus-escape *frame*)))
        (sleep 0.05)
        (check "Escape 再按一次把 Editor 放回"
               (and (eq command 'eikonal.editor.chat:com-chat-toggle-editor)
                    (eikonal.editor.base:frame-chat-visible-p *frame*)
                    (eikonal.editor.base:frame-editor-visible-p *frame*))))

      ;; 标签与分窗仍是 Editor 内部对象。
      (let ((tabs-before (length (eikonal.editor.base::frame-tabs *frame*))))
        (eikonal.editor.base::split-window-in-frame *frame* :horizontal)
        (sleep 0.05)
        (check "分窗只增加内部窗格，不增加 app 或标签"
               (and (= (length (eikonal.editor.base::frame-tabs *frame*)) tabs-before)
                    (>= (length (eikonal.editor.base::frame-main-surface-extra-panes
                                 *frame*))
                        1)
                    (same-apps-p chat editor))))

      ;; 帮助整窗是辅助视图，不是第三个 app；退出后恢复。
      ;; 帮助的 fast full-window 路径只在「只有聊天列可见」时走，所以先收编辑区。
      (eikonal.editor.base:set-editor-visible *frame* nil)
      (sleep 0.05)
      (eikonal.editor.base::help-show-topic '(:help))
      (sleep 0.2)
      (check "帮助整窗期间仍是同一对 app（不创建第三个 app）"
             (and (eikonal.editor.base::frame-help-full-window-p *frame*)
                  (same-apps-p chat editor)))
      ;; 帮助关闭的 layout watch 要靠 frame 命令循环跑；这里只发起 q，
      ;; 退出 frame 线程后在主线程等待，再由下面的 verify 阶段检查。
      (eikonal.editor.base::com-help-quit))
    t))

(defun verify-app-behavior-after-help ()
  (let ((eikonal.clim:*application-frame* *frame*))
    (multiple-value-bind (chat editor) (app-pair)
      (check "退出帮助后仍回到同一对 app"
             (and (not (eikonal.editor.base::frame-help-full-window-p *frame*))
                  (same-apps-p chat editor))
             (format nil "help-full=~s same-apps=~s"
                     (eikonal.editor.base::frame-help-full-window-p *frame*)
                     (same-apps-p chat editor)))
      ;; *Chats* 临时页同样不是 app。
      (let ((tabs-before (length (eikonal.editor.base::frame-tabs *frame*))))
        (eikonal.editor.chat:list-chats)
        (sleep 0.1)
        (check "*Chats* 清单打开时仍是同一对 app"
               (and (or (eikonal.editor.base::%temporary-window-of-frame *frame*)
                        (eikonal.editor.base::temporary-document-open-p *frame*))
                    (= (length (eikonal.editor.base::frame-tabs *frame*)) tabs-before)
                    (same-apps-p chat editor)))
        (eikonal.editor.base::close-temporary-page *frame*)
        (sleep 0.05))
      (eikonal.editor.base:set-editor-visible *frame* t)
      (eikonal.editor.base:set-chat-visible *frame* t)
      (sleep 0.05)
      (check "全部操作后两个 app 仍可同时显示"
             (and (eikonal.editor.base:frame-chat-visible-p *frame*)
                  (eikonal.editor.base:frame-editor-visible-p *frame*)
                  (same-apps-p chat editor))))
    t))

(unwind-protect
     (progn
       (let ((path (write-text-file "one.txt" "one\n")))
         (write-text-file "two.txt" "two\n")
         ;; 本探针只验证带文件启动；运行期已有文件路径才会在 :panes 之前读到它。
         (setf (uiop:getenv "EIKONAL_OPEN_FILE") (namestring path)))
       ;; 用与 EIKONAL 函数相同的顺序起 frame：先造 frame，再按 `eikonal FILE`
       ;; 的设置把 Chat/Editor 两个可见性标志都置真，然后才进顶层循环（此时
       ;; 才生成 pane/首屏）。make-editor-frame 默认不设这两个标志。
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (let ((frame (eikonal.clim:make-application-frame
                              'eikonal.editor.base::eikonal)))
                  (eikonal.base:note-editor-thread)
                  (ignore-errors (eikonal.editor.base::note-eikonal-frame frame))
                  (eikonal.editor.surface:set-editor-visible-flag frame t)
                  (eikonal.editor.surface:set-chat-visible-flag frame t)
                  (setf *frame* frame)
                  (eikonal.clim:run-frame-top-level frame)))
              :name "eikonal app behavior probe"))
       (unless (and (wait-until (lambda ()
                                  (and *frame*
                                       (eikonal.editor.api:editor-window *frame*))))
                    (wait-until (lambda () (eikonal.clim:frame-process *frame*))))
         (error "editor frame did not start"))
       (eikonal.editor.platform:editor-call-on-frame
        *frame*
        (lambda ()
          (let ((*standard-output* *probe-output*))
            (run-app-behavior-scenario)))
        :seconds 120)
       ;; 让命令循环跑完帮助关闭的定时布局恢复，再开第二阶段检查。
       (sleep 1.0)
       (eikonal.editor.platform:editor-call-on-frame
        *frame*
        (lambda ()
          (let ((*standard-output* *probe-output*))
            (verify-app-behavior-after-help)))
        :seconds 60)
       (setf (uiop:getenv "EIKONAL_OPEN_FILE") ""))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree *files-root* :validate t)))

(format t "~&@@@ app 行为探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
