;;; check-chat-yank.lisp --- 新会话焦点、C-y/M-y 键表与 surface yank-pop。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-yank.lisp
;;;
;;; 2026-12-23：新开对话后 C-y/M-y 报未绑定。两处根因：
;;;   * 从对话区 C-x n 开新会话时焦点留在只读 transcript；
;;;   * M-y 只绑在 delete-table，text-editing-table 没有继承它。
;;; 这个探针验：新会话把 transcript 焦点交给输入框；输入框/主 surface 的 M-y 都解析到
;;; yank-pop；surface 上 C-y 后 M-y 真能把刚粘的片段换成 kill ring 的下一条。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-chat-yank-~a/" (random 1000000)))
(setf (uiop:getenv "DEEPSEEK_API_KEY") "chat-yank-probe-key")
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

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun on-frame (thunk)
  (eikonal.editor.platform::editor-call-on-frame *frame* thunk))

(defun focus-kind ()
  (on-frame (lambda ()
              (eikonal.editor.surface:focus-target-kind
               (eikonal.editor.surface:focus-target *frame*)))))

(defun gesture-command (gesture)
  (on-frame
   (lambda ()
     (let* ((table (eikonal.clim.esa.frame:find-applicable-command-table *frame*))
            (sequence (list gesture))
            (binding (find-if
                      (lambda (binding)
                        (eikonal.editor.base::help-sequence-equal
                         sequence (eikonal.editor.base::help-binding-sequence binding)))
                      (eikonal.editor.base::help-table-bindings table))))
       (and binding (eikonal.editor.base::help-binding-command binding))))))

(defun input-text ()
  (on-frame
   (lambda ()
     (let ((buffer (eikonal.editor.chat::frame-chat-input-buffer *frame*)))
       (and buffer (eikonal.base:buffer-text buffer))))))

(defun run-command (command)
  (eikonal.clim:execute-frame-command *frame* command)
  (sleep 0.2))

;; 离屏环境没有剪贴板；明确给一个空来源，避开 C-y 的「剪贴板更新就用它」分支。
(setf eikonal.editor.base::*clipboard-text-provider* (lambda () nil))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat yank probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until
                    (lambda ()
                      (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       ;; 1) 从转录区开新会话：焦点必须交给输入框，而不是留在只读 transcript。
       (on-frame (lambda ()
                   (eikonal.editor.chat:chat-layout-intent *frame* :to-transcript)))
       (check "起点焦点在对话区" (eq (focus-kind) :transcript)
              (format nil "~s" (focus-kind)))
       (let ((before (on-frame
                      (lambda ()
                        (eikonal.chat:chat-session-id
                         (eikonal.editor.chat::frame-chat-session *frame*))))))
         (run-command '(eikonal.editor.chat::com-new-chat))
         (let* ((after (on-frame
                        (lambda ()
                          (eikonal.chat:chat-session-id
                           (eikonal.editor.chat::frame-chat-session *frame*)))))
                (messages (on-frame
                           (lambda ()
                             (length (eikonal.chat:chat-session-messages
                                      (eikonal.editor.chat::frame-chat-session *frame*)))))))
           (check "C-x n 开了新会话" (not (equal before after))
                  (format nil "~a -> ~a" before after))
           (check "新会话从空开始" (zerop messages) (format nil "~d 条" messages))
           (check "新会话把焦点从对话区移到输入框"
                  (eq (focus-kind) :input)
                  (format nil "~s" (focus-kind)))))
       ;; 1b) 聊天清单路径：清单 n 新会话，关清单后也回到输入框。
       (on-frame (lambda ()
                   (eikonal.editor.chat:chat-layout-intent *frame* :to-transcript)))
       (run-command '(eikonal.editor.chat::com-list-chats))
       (check "对话清单打开"
              (on-frame (lambda ()
                          (and (eikonal.editor.chat:find-chats-buffer *frame*) t))))
       (run-command '(eikonal.editor.chat::com-chats-new))
       (run-command '(eikonal.editor.chat::com-chats-quit))
       (check "清单 n 新会话后关闭清单，焦点回输入框"
              (eq (focus-kind) :input)
              (format nil "~s" (focus-kind)))
       ;; 2) 键表：输入框里 C-y/M-y 都要有命令；M-y 是 surface yank-pop。
       (check "输入框 C-y -> com-document-editor-yank"
              (eq (gesture-command (list #\y :control))
                  'eikonal.editor.surface::com-document-editor-yank)
              (format nil "~s" (gesture-command (list #\y :control))))
       (check "输入框 M-y -> com-document-editor-yank-pop"
              (eq (gesture-command (list #\y :meta))
                  'eikonal.editor.surface::com-document-editor-yank-pop)
              (format nil "~s" (gesture-command (list #\y :meta))))
       ;; 3) 真按键路径：C-y 粘环顶，M-y 换成下一条。
       (eikonal.base:kill-ring-reset)
       (eikonal.base:kill-ring-push "OLDER")
       (eikonal.base:kill-ring-push "NEWER")
       (on-frame (lambda ()
                   (eikonal.editor.chat:chat-input-clear
                    (eikonal.editor.chat::frame-chat-input-buffer *frame*))
                   (eikonal.editor.chat:chat-layout-intent *frame* :type)))
       (run-command '(eikonal.editor.surface::com-document-editor-yank))
       (check "C-y 粘入 kill-ring 顶" (equal (input-text) "NEWER")
              (format nil "~s" (input-text)))
       (run-command '(eikonal.editor.surface::com-document-editor-yank-pop))
       (check "M-y 把 NEWER 换成 OLDER" (equal (input-text) "OLDER")
              (format nil "~s" (input-text)))
       (run-command '(eikonal.editor.surface::com-document-editor-yank-pop))
       (check "再按 M-y 到最旧条目后不再翻" (equal (input-text) "OLDER")
              (format nil "~s" (input-text)))
       ;; 4) 主编辑 surface 也继承 M-y。
       (on-frame (lambda ()
                   (eikonal.editor.chat:chat-layout-intent *frame* :to-editor)))
       (check "主编辑 surface 的 M-y -> yank-pop"
              (eq (gesture-command (list #\y :meta))
                  'eikonal.editor.surface::com-document-editor-yank-pop)
              (format nil "~s" (gesture-command (list #\y :meta)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ chat yank 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
