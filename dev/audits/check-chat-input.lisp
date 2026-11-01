;;; 审计：聊天输入框（T8b-2c：可编辑 document surface）的编辑命令。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-chat-input.lisp
;;;
;;; 输入框不再是 text-pane + fundamental 视图：插字/退格/左右/行首行尾/C-k/C-y/撤销都走
;;; 输入框自己的 document session。这里直接调命令背后的函数（不经命令循环），验数据层。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-chat-input-audit/state/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat" :silent t))

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun push-key (frame char)
  "把 CHAR 作为真按键送进 FRAME 的命令循环（非 ASCII 走 unbound-gesture 那条路）。"
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet frame)
                  :x 0 :y 0
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(let* ((frame (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
       (session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message session :user "hello" :kind :text)
  (eikonal.clim.sys:make-process
   (lambda () (eikonal.clim:run-frame-top-level frame))
   :name "chat input audit")
  (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes frame))))
  (wait-until (lambda ()
                (member (ignore-errors (eikonal.clim:frame-state frame))
                        '(:enabled :shrunk))))
  (unwind-protect
       (let ((eikonal.clim:*application-frame* frame))
         (eikonal.editor.base::set-chat-visible frame t)
         (setf (eikonal.editor.base::frame-chat-session frame) session)
         (eikonal.editor.base::chat-input-focus frame)
         (sleep 0.2)
         (let* ((pane (eikonal.editor.base::frame-chat-input frame))
                (buffer (eikonal.editor.base::frame-chat-input-buffer frame)))
           ;; 回归：画光标时就要把 text-input-sheet 交给 port，不能等到组合开始
           ;; 才 NOTE-TEXT-INPUT-POSITION —— 那样第一次组合没有归属，候选窗只能
           ;; 落在窗口左上角（用户 2026-11-01 报的）。先强制画一次，再模拟 SDL2
           ;; 的 :TEXTEDITING 事件（sheet 传 NIL，和真后端一样）。
           (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
           (sleep 0.2)
           (let ((port (eikonal.clim:port frame)))
             (eikonal.clim:note-text-editing port nil "zhong" 5)
             (sleep 0.1)
             (multiple-value-bind (composition composition-caret)
                 (eikonal.clim:text-editing-state port pane)
               (check "输入法组合认领输入框（候选窗才跟光标）"
                      (and (string= composition "zhong")
                           (= composition-caret 5))
                      (format nil "~s/~s" composition composition-caret))
               (eikonal.clim:note-text-editing port nil "" 0)))
           (check "输入框窗格是 document surface"
                  (typep pane 'eikonal.editor.base:document-surface-pane))
           ;; 回归：surface 取代 text-pane 后漏了 :text-style 默认值，输入框落到
           ;; CLIM 的 :SANS-SERIF :NORMAL（18px），比老界面（:FIX 26）小一大截。
           (let ((style (eikonal.clim:medium-text-style pane)))
             (check "输入框正文是 :FIX / 26px（老界面的样子）"
                    (and style
                         (eq :fix (eikonal.clim:text-style-family style))
                         (eql eikonal.editor.base::*font-size*
                              (eikonal.clim:text-style-size style)))
                    (format nil "~s" style)))
           (check "输入框有自己可编辑的 session"
                  (let ((s (eikonal.editor.base:document-surface-session pane)))
                    (and s (not (eikonal.base:session-read-only-p s)))))
           (eikonal.editor.base::chat-input-insert frame #\h)
           (eikonal.editor.base::chat-input-insert frame #\i)
           (check "插字进了输入缓冲区"
                  (string= (eikonal.base:buffer-text buffer) "hi")
                  (eikonal.base:buffer-text buffer))
           (check "插字后光标在末尾"
                  (let ((caret (eikonal.editor.base:document-surface-caret pane)))
                    (and (zerop (eikonal.document:document-position-index caret))
                         (= 2 (eikonal.document:document-position-offset caret)))))
           (eikonal.editor.base::chat-input-move frame :left)
           (check "左移一格"
                  (= 1 (eikonal.document:document-position-offset
                        (eikonal.editor.base:document-surface-caret pane))))
           (eikonal.editor.base::chat-input-insert frame #\X)
           (check "在中间插字"
                  (string= (eikonal.base:buffer-text buffer) "hXi"))
           (eikonal.editor.base::chat-input-backspace frame)
           (check "退格删掉刚插的字"
                  (string= (eikonal.base:buffer-text buffer) "hi"))
           (eikonal.editor.base::chat-input-line-edge frame :start)
           (check "C-a 回到行首"
                  (zerop (eikonal.document:document-position-offset
                          (eikonal.editor.base:document-surface-caret pane))))
           (eikonal.editor.base::chat-input-delete-line-part frame)
           (check "C-k 从光标删到行尾"
                  (string= (eikonal.base:buffer-text buffer) "")
                  (eikonal.base:buffer-text buffer))
           (eikonal.editor.base::chat-input-yank frame)
           (check "C-y 把删掉的文字粘回来"
                  (string= (eikonal.base:buffer-text buffer) "hi")
                  (eikonal.base:buffer-text buffer))
           (eikonal.editor.base::chat-input-undo frame)
           (check "C-_ 撤销粘帖"
                  (string= (eikonal.base:buffer-text buffer) "")
                  (eikonal.base:buffer-text buffer))
           ;; 回归：CHAT-INPUT-PANE 的点击方法原来只 CHAT-INPUT-FOCUS、不调
           ;; CALL-NEXT-METHOD，于是命中测试那一步整个被盖掉，点哪儿光标都不动
           ;; （用户 2026-11-01 报的）。这里真的送一个 pointer-button-press 过去。
           (eikonal.editor.base::chat-input-set-text buffer "hello" frame)
           (eikonal.editor.base::chat-input-focus frame)
           (sleep 0.3)
           (eikonal.editor.base::chat-input-leave frame)
           (let ((event (make-instance 'eikonal.clim:pointer-button-press-event
                                       :sheet nil :x 16 :y 20 :button 1)))
             (eikonal.clim:handle-event pane event))
           (check "点输入框会把焦点交回来"
                  (eikonal.editor.base::frame-chat-input-active frame))
           (check "点输入框会把光标放到点中的位置"
                  (zerop (eikonal.document:document-position-offset
                          (eikonal.editor.base:document-surface-caret pane)))
                  (format nil "~s"
                          (eikonal.editor.base:document-surface-caret pane)))
           (check "点输入框不会改动正文"
                  (string= (eikonal.base:buffer-text buffer) "hello")
                  (eikonal.base:buffer-text buffer))
           ;; 回归：编辑区收着时 PRESENT-WINDOW 已经指向输入框，但
           ;; FRAME-CHAT-INPUT-ACTIVE 还是 NIL。汉字走 unbound-gesture 那条路，
           ;; 旧判据只看这个开关，把字路由去 COM-DOCUMENT-EDITOR-INSERT，命令
           ;; 事务却开在输入框上，于是报跨 document 嵌套、中文一个字进不去
           ;; （用户 2026-11-01 报的）。这里按真实按键路径送「中文」两个字。
           (eikonal.editor.base::chat-input-set-text buffer "" frame)
           (eikonal.editor.base::chat-input-leave frame)
           (sleep 0.2)
           (push-key frame #\中)
           (sleep 0.1)
           (push-key frame #\文)
           (check "汉字能打进输入框（编辑区收着、焦点开关为 NIL）"
                  (wait-until (lambda ()
                                (string= (eikonal.base:buffer-text buffer) "中文"))
                              :seconds 2)
                  (eikonal.base:buffer-text buffer))
           (check "汉字也进了输入框的 surface document"
                  (let* ((input-session (eikonal.editor.base:document-surface-session pane))
                         (document (and input-session
                                        (eikonal.base:session-document input-session))))
                    (and document
                         (search "中文" (eikonal.document:document-plain-text document))))
                  (eikonal.base:buffer-text buffer))
           ;; 不能停在第一个字：IME 一次提交几个字也要一路跟到末尾。
           (check "汉字提交后光标在最后一个字后面"
                  (= 2 (eikonal.document:document-position-offset
                        (eikonal.editor.base:document-surface-caret pane)))
                  (format nil "~s"
                          (eikonal.editor.base:document-surface-caret pane)))
           ;; 回归：多行输入（历史回翻、C-y 粘多行）时 document 是 text/line-break/text
           ;; 多个节点。旧实现把 session 光标写成 (0, 整篇字符数)，会被夹到第一行末尾
           ;; （用户 2026-11-01 报的多行输入问题一类）。这里回填两行再验光标在整篇末尾。
           (eikonal.editor.base::chat-input-set-text
            buffer (format nil "第一行~%第二行") frame)
           (let* ((input-session (eikonal.editor.base:document-surface-session pane))
                  (document (eikonal.base:session-document input-session))
                  (caret (eikonal.editor.base:document-surface-caret pane))
                  (flat (eikonal.editor.base:document-surface-flat-position
                         document caret))
                  (plain (eikonal.document:document-plain-text document)))
             (check "多行输入回填后光标在整篇末尾"
                    (= flat (length plain))
                    (format nil "flat=~a len=~a caret=~s" flat (length plain) caret))
             (check "多行输入回填后光标不在第一行"
                    (> (eikonal.document:document-position-index caret) 0)
                    (format nil "~s" caret)))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)))

(report-audit :label "聊天输入框检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-INPUT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-INPUT-FAILED~%") (uiop:quit 1)))
