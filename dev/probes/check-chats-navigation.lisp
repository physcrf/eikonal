;;; check-chats-navigation.lisp --- 对话清单里 ↑/↓ 能在对话之间移动，RET 能选中。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chats-navigation.lisp
;;;
;;; 2026-12-15：list-chats 里方向键完全不动（光标一直停在第一条上，RET 也只能选第一条）。
;;; 根因是 `CHATS-MOVE-HEADING` 把键位方向 `:DOWN` 原样交给 `:HEADING` 单位，而单位
;;; 与 dired 的 `:ENTRY` 一样只认 `:NEXT` / `:PREVIOUS`；`CHATS-HEADING-TARGET` 里
;;; `(eq direction :next)` 永远为假，上下都走「上一条」分支，光标在第一条时找不到目标。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (format nil "/tmp/eikonal-chats-nav-~a/" (random 1000000)))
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
(defvar *out* nil)
(defvar *error* nil)
(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun key-command (table gesture)
  "TABLE 里 GESTURE 绑的命令（不看 frame 当前命令表，只查这张表本身）。"
  (let ((found nil))
    (eikonal.clim:map-over-command-table-keystrokes
     (lambda (name keystroke item)
       (declare (ignore name))
       (when (equal keystroke gesture)
         (setf found (eikonal.clim:command-menu-item-value item))))
     table)
    found))

(cl:in-package #:eikonal.editor.base)

(define-internal-command (com-probe-chats-navigation :command-table global-table) ()
  (setf cl-user::*out* nil cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (anchor (eikonal.editor.chat::frame-chat-anchor frame))
             (result '()))
        ;; 同一工作区再放两条会话，清单里至少有三行。
        (eikonal.chat:register-chat-session
         (eikonal.chat:make-chat-session
          :id "probe-a" :anchor anchor :last-active-at 10))
        (eikonal.chat:register-chat-session
         (eikonal.chat:make-chat-session
          :id "probe-b" :anchor anchor :last-active-at 20))
        (eikonal.clim:execute-frame-command frame '(eikonal.editor.chat::com-list-chats))
        (let* ((buffer (eikonal.editor.chat:find-chats-buffer frame))
               (pane (eikonal.editor.surface:document-surface-pane-of-frame frame))
               (session (and pane (eikonal.editor.surface:document-surface-session pane)))
               (table (eikonal.clim.esa.frame:find-applicable-command-table frame)))
          (flet ((current-session ()
                   (eikonal.editor.chat:chats-current-session buffer))
                 (selection-line ()
                   (eikonal.base:buffer-local-value buffer :chats-selection-line))
                 (caret-line ()
                   (let* ((state (eikonal.base:session-view-state session))
                          (caret (eikonal.base:view-state-caret state)))
                     (when caret
                       (nth-value 0 (eikonal.base:document-position-line-column
                                     buffer caret))))))
            (let* ((sessions (eikonal.editor.chat:chats-sessions buffer))
                   (first-session (first sessions))
                   (second-session (second sessions)))
              (push (list :opened (and buffer t)
                          :table table
                          :sessions (length sessions)
                          :start-line (caret-line)
                          :selection (selection-line)
                          :start-session (and (current-session)
                                              (eikonal.chat:chat-session-id
                                               (current-session)))
                          :first (and first-session
                                      (eikonal.chat:chat-session-id first-session))
                          :second (and second-session
                                       (eikonal.chat:chat-session-id second-session))
                          :down-binding
                          (cl-user::key-command table '(:down))
                          :up-binding
                          (cl-user::key-command table '(:up)))
                    result)
              ;; ↓：从第一条移到第二条。
              (eikonal.clim:execute-frame-command
               frame '(eikonal.editor.chat::com-chats-next))
              (sleep 0.1)
              (push (list :after-down t
                          :line (caret-line)
                          :selection (selection-line)
                          :session (and (current-session)
                                        (eikonal.chat:chat-session-id
                                         (current-session))))
                    result)
              ;; ↑：回到第一条。
              (eikonal.clim:execute-frame-command
               frame '(eikonal.editor.chat::com-chats-previous))
              (sleep 0.1)
              (push (list :after-up t
                          :line (caret-line)
                          :selection (selection-line)
                          :session (and (current-session)
                                        (eikonal.chat:chat-session-id
                                         (current-session))))
                    result)
              ;; 再 ↓ 到第二条，RET 选中它：面板换过去、清单窗口关掉。
              (eikonal.clim:execute-frame-command
               frame '(eikonal.editor.chat::com-chats-next))
              (sleep 0.1)
              (let ((selected (current-session)))
                (eikonal.clim:execute-frame-command
                 frame '(eikonal.editor.chat::com-chats-open))
                (sleep 0.2)
                (push (list :after-open t
                            :selected (and selected
                                           (eikonal.chat:chat-session-id selected))
                            :frame-session
                            (let ((current (eikonal.editor.chat::frame-chat-session frame)))
                              (and current (eikonal.chat:chat-session-id current)))
                            :chats-open
                            (and (eikonal.editor.chat:find-chats-buffer frame) t))
                      result)))))
        (setf cl-user::*out* (nreverse result)))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chats navigation probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (sleep 0.5)
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-chats-navigation))
       (wait-until (lambda () (or *out* *error*)) :seconds 20)
       (check "对话清单探针无错误" (null *error*)
              (and *error* (princ-to-string *error*)))
       (let* ((opened (find :opened *out* :key #'first))
              (down (find :after-down *out* :key #'first))
              (up (find :after-up *out* :key #'first))
              (open (find :after-open *out* :key #'first)))
         (format t "~&@@@ 状态 = ~s~%" *out*)
         (check "清单以 chats-table 打开，至少两条会话"
                (and opened
                     (eq (getf opened :table)
                         (eikonal.clim:find-command-table
                          'eikonal.editor.base:chats-table))
                     (>= (or (getf opened :sessions) 0) 2))
                (format nil "~s" opened))
         (check "光标初始在第一条对话上"
                (and opened
                     (getf opened :start-session)
                     (equal (getf opened :start-session)
                            (getf opened :first)))
                (format nil "~s" opened))
         (check "初始选择的蓝底跟第一行"
                (and opened
                     (eql (getf opened :selection) (getf opened :start-line)))
                (format nil "~s" opened))
         (check "↓ 键绑定到 com-chats-next"
                (and opened
                     (equal (getf opened :down-binding)
                            '(eikonal.editor.chat:com-chats-next)))
                (format nil "~s" (getf opened :down-binding)))
         (check "↑ 键绑定到 com-chats-previous"
                (and opened
                     (equal (getf opened :up-binding)
                            '(eikonal.editor.chat:com-chats-previous)))
                (format nil "~s" (getf opened :up-binding)))
         (check "按 ↓ 光标移到第二条对话"
                (and opened down
                     (eql (getf down :line) 2)
                     (equal (getf down :session)
                            (getf opened :second)))
                (format nil "~s" down))
         (check "↓ 后蓝底跟到第二条"
                (and down (eql (getf down :selection) (getf down :line)))
                (format nil "~s" down))
         (check "按 ↑ 光标回到第一条对话"
                (and opened up
                     (eql (getf up :line) 1)
                     (equal (getf up :session)
                            (getf opened :first)))
                (format nil "~s" up))
         (check "↑ 后蓝底回到第一条"
                (and up (eql (getf up :selection) (getf up :line)))
                (format nil "~s" up))
         (check "RET 选中第二条：面板换过去、清单关闭"
                (and open
                     (equal (getf open :selected)
                            (getf open :frame-session))
                     (not (getf open :chats-open)))
                (format nil "~s" open))))
     (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ 对话清单导航探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
