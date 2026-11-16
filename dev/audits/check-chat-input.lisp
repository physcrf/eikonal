;;; 审计：聊天输入框（T8b-2c：可编辑 document surface）的编辑命令。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-chat-input.lisp
;;;
;;; 输入框是 document surface：插字/退格/左右/行首行尾/C-k/C-y/撤销都走共享的
;;; document-editor / document-surface 命令（`text-editing-table`），作用于焦点
;;; session。这里直接调**真实的共享命令函数**（不经命令循环），验数据层；行边界、
;;; IME、撤销光标与 flat↔position 闭合都在覆盖内。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-chat-input-audit/state/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat" :silent t))

(defun push-key (frame char)
  "把 CHAR 作为真按键送进 FRAME 的命令循环（非 ASCII 走 unbound-gesture 那条路）。"
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet frame)
                  :x 0 :y 0
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))


(defun keystroke-command (table keystroke &optional (depth 0))
  "在 TABLE（含继承链）里找 KEYSTROKE 绑的命令符号；没有给 NIL。"
  (let ((tbl (eikonal.clim:find-command-table table))
        (found nil))
    (when (and tbl (< depth 8))
      (eikonal.clim:map-over-command-table-keystrokes
       (lambda (menu-name keystroke* item)
         (declare (ignore menu-name))
         (when (equal keystroke keystroke*)
           (setf found (and (eq (eikonal.clim:command-menu-item-type item) :command)
                            (first (eikonal.clim:command-menu-item-value item))))))
       tbl)
      (or found
          (loop for parent in (ignore-errors
                                (eikonal.clim:command-table-inherit-from tbl))
                thereis (keystroke-command parent keystroke (1+ depth)))))))

(defun input-flat-caret (pane)
  "输入框光标在整篇纯文本里的偏移。"
  (let* ((session (eikonal.editor.base:document-surface-session pane))
         (document (and session (eikonal.base:session-document session)))
         (caret (eikonal.editor.base:document-surface-caret pane)))
    (and document caret
         (eikonal.editor.base:document-surface-flat-position document caret))))


(defun caret-matches-buffer-point-p (pane buffer)
  "输入框的 view-state 光标与缓冲区 point 是否指向同一行列（CH1-D）。"
  (let* ((session (eikonal.editor.base:document-surface-session pane))
         (document (and session (eikonal.base:session-document session)))
         (caret (and session (eikonal.editor.base:document-surface-caret pane)))
         (point (ignore-errors (eikonal.text.editing:point buffer))))
    (when (and document caret point)
      (multiple-value-bind (line column)
          (eikonal.editor.base::document-position-line-column document caret)
        (and (= line (eikonal.text.editing:cursor-line-number point))
             (= column (eikonal.text.editing:cursor-column point)))))))


(defun layout-text (layout)
  "LAYOUT 里所有 TEXT-BOX 的字符串（每行一个换行）；断言「这次重画会画出什么」。"
  (with-output-to-string (out)
    (loop for line across (eikonal.typesetting:layout-lines layout)
          do (loop for box in (eikonal.typesetting:line-box-boxes line)
                   when (typep box 'eikonal.typesetting:text-box)
                     do (write-string (eikonal.typesetting:text-box-string box)
                                      out))
             (terpri out))))

(defun set-input-caret (pane flat)
  "把输入框光标放到整篇纯文本的 FLAT 偏移（同步 buffer point）。"
  (let* ((session (eikonal.editor.base:document-surface-session pane))
         (document (and session (eikonal.base:session-document session))))
    (when document
      (eikonal.editor.base:document-surface-set-caret
       pane (eikonal.editor.base::document-surface-position-from-flat document flat))
      (eikonal.editor.base::document-surface-sync-buffer-point pane))))

;; M-x goal 的输入用途需要一个不会连模型的 goal 后端：只回答一条成功结果。
(defclass goal-input-test-backend (eikonal.chat:chat-backend) ())
(defmethod eikonal.chat:chat-backend-name ((backend goal-input-test-backend))
  (declare (ignore backend))
  "goal-input-test")
(defmethod eikonal.chat:chat-backend-goal-command
    ((backend goal-input-test-backend) session command)
  (declare (ignore backend session))
  (values (format nil "目标命令 ~s" (getf command :action)) nil))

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
  ;; 启动的首帧重画还在跑：立刻 SET-CHAT-VISIBLE / 聚焦会和它抢，实测偶发
  ;; “Sheet ... is not grafted”（frame 线程在 ungraft 的 pane 上重画）。等它落定。
  (sleep 0.5)
  (unwind-protect
       (let ((eikonal.clim:*application-frame* frame))
         ;; ENABLE-FRAME 的状态先变 :ENABLED，:after 钩子随后才跑；等会话挂上。
         (wait-until (lambda ()
                       (ignore-errors
                        (eikonal.editor.base::frame-chat-session frame))))
         ;; 回归：ENABLE-FRAME 的 :after 钩子必须把聊天面板接上会话。CLOS 里
         ;; qualifier + specializer 相同的 DEFMETHOD 是替换不是追加，三个模块各写
         ;; 一个 `(:after ((frame eikonal)))` 时最后加载的会把前两个覆盖掉 ——
         ;; 现象就是启动后面板没有会话：没有历史、也发不出去。
         (check "frame 启用后聊天面板已自动接上会话"
                (not (null (eikonal.editor.base::frame-chat-session frame))))
         (eikonal.editor.base::set-chat-visible frame t)
         (setf (eikonal.editor.base::frame-chat-session frame) session)
         (eikonal.editor.base::chat-input-focus frame)
         (sleep 0.2)
         (let* ((pane (eikonal.editor.base::frame-chat-input frame))
                (buffer (eikonal.editor.base::frame-chat-input-buffer frame)))
           (check "输入框只画整行（底边不露半行残线）"
                  (eikonal.editor.base::document-surface-whole-lines-p pane))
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
           (eikonal.editor.base::com-document-editor-insert #\h)
           (eikonal.editor.base::com-document-editor-insert #\i)
           (check "插字进了输入缓冲区"
                  (string= (eikonal.base:buffer-text buffer) "hi")
                  (eikonal.base:buffer-text buffer))
           (check "插字后 buffer point 跟上光标" (caret-matches-buffer-point-p pane buffer))
           (check "插字后光标在末尾"
                  (let ((caret (eikonal.editor.base:document-surface-caret pane)))
                    (and (zerop (eikonal.document:document-position-index caret))
                         (= 2 (eikonal.document:document-position-offset caret)))))
           (eikonal.editor.base::com-document-editor-left)
           (check "左移一格"
                  (= 1 (eikonal.document:document-position-offset
                        (eikonal.editor.base:document-surface-caret pane))))
           (eikonal.editor.base::com-document-editor-insert #\X)
           (check "在中间插字"
                  (string= (eikonal.base:buffer-text buffer) "hXi"))
           (eikonal.editor.base::com-document-editor-backspace)
           (check "退格后 buffer point 跟上光标" (caret-matches-buffer-point-p pane buffer))
           (check "退格删掉刚插的字"
                  (string= (eikonal.base:buffer-text buffer) "hi"))
           (eikonal.editor.base::com-document-surface-line-start)
           (check "C-a 回到行首"
                  (zerop (eikonal.document:document-position-offset
                          (eikonal.editor.base:document-surface-caret pane))))
           (eikonal.editor.base::com-document-editor-kill-line)
           (check "C-k 后 buffer point 跟上光标" (caret-matches-buffer-point-p pane buffer))
           (check "C-k 从光标删到行尾"
                  (string= (eikonal.base:buffer-text buffer) "")
                  (eikonal.base:buffer-text buffer))
           (let ((eikonal.editor.base::*clipboard-text-provider* (lambda () nil)))
             (eikonal.editor.base::com-document-editor-yank))
           (check "C-y 后 buffer point 跟上光标" (caret-matches-buffer-point-p pane buffer))
           (check "C-y 把删掉的文字粘回来"
                  (string= (eikonal.base:buffer-text buffer) "hi")
                  (eikonal.base:buffer-text buffer))
           (eikonal.editor.base::com-document-editor-undo)
           (check "C-_ 后 buffer point 跟上光标" (caret-matches-buffer-point-p pane buffer))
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
                    (format nil "~s" caret)))
            ;; CH1-B：同一手势在输入框与编辑区解析到同一族命令（除明确覆盖项）。
            (let ((shared-gestures
                    (list (list '(#\d :control) "C-d")
                          (list '(#\w :control) "C-w")
                          (list '(#\d :meta) "M-d")
                          (list '(#\Backspace :meta) "M-BS")
                          (list '(:delete) "Delete")
                          (list '(:home) "Home")
                          (list '(:end) "End")
                          (list '(#\a :control) "C-a")
                          (list '(#\e :control) "C-e")
                          (list '(#\k :control) "C-k")
                          (list '(#\y :control) "C-y")
                          (list '(#\_ :control) "C-_")))
                  (shared-table 'eikonal.editor.base::text-editing-table)
                  (input-table 'eikonal.editor.base::chat-input-table))
              (dolist (entry shared-gestures)
                (destructuring-bind (gesture label) entry
                  (let ((input-command (keystroke-command input-table gesture))
                        (editor-command (keystroke-command shared-table gesture)))
                    (check (format nil "~a 在输入框与编辑区是同一族命令" label)
                           (and input-command
                                (eq input-command editor-command))
                           (format nil "input=~s editor=~s"
                                   input-command editor-command))))))
            ;; CH1-B：共享命令真的改输入框 document，不改编辑区。
            (let* ((main-pane (eikonal.editor.base::main-surface-current-pane frame))
                   (main-text (lambda ()
                                (let* ((session (and main-pane
                                                     (eikonal.editor.base:document-surface-session
                                                      main-pane)))
                                       (document (and session
                                                      (eikonal.base:session-document session))))
                                  (and document
                                       (eikonal.document:document-plain-text document)))))
                   (main-before (funcall main-text)))
              (eikonal.editor.base::chat-input-focus frame)
              (eikonal.editor.base::chat-input-set-text buffer "one two three" frame)
              (set-input-caret pane 0)
              (eikonal.editor.base::com-document-editor-kill-word)
              (check "M-d 改的是输入框 document（杀掉 one）"
                     (and (string= (eikonal.base:buffer-text buffer) " two three")
                          (equal (funcall main-text) main-before))
                     (format nil "input=~s main-changed=~s"
                             (eikonal.base:buffer-text buffer)
                             (not (equal (funcall main-text) main-before))))
              (eikonal.editor.base::chat-input-set-text buffer "one two three" frame)
              (set-input-caret pane (length "one two three"))
              (eikonal.editor.base::com-document-editor-erase-word)
              (check "M-BS 改的是输入框 document（杀掉 three）"
                     (string= (eikonal.base:buffer-text buffer) "one two ")
                     (eikonal.base:buffer-text buffer))
              (eikonal.editor.base::chat-input-set-text buffer "abcdef" frame)
              (set-input-caret pane 0)
              (eikonal.editor.base::com-document-editor-delete)
              (check "C-d / Delete 改的是输入框 document（删掉 a）"
                     (string= (eikonal.base:buffer-text buffer) "bcdef")
                     (eikonal.base:buffer-text buffer))
              (eikonal.editor.base::chat-input-set-text buffer "abcdef" frame)
              (set-input-caret pane 0)
              (setf (eikonal.editor.base::document-surface-mark pane)
                    (eikonal.document:make-document-position 0 0))
              (eikonal.editor.base::document-surface-set-caret
               pane (eikonal.document:make-document-position 0 3))
              (eikonal.editor.base::com-document-editor-kill-region)
              (check "C-w 改的是输入框 document（杀掉选区 abc）"
                     (string= (eikonal.base:buffer-text buffer) "def")
                     (eikonal.base:buffer-text buffer))
              (eikonal.editor.base::chat-input-set-text buffer (format nil "abc~%def") frame)
              (set-input-caret pane 5)
              (let ((input-session (eikonal.editor.base:document-surface-session pane))
                    (scroll-before (eikonal.base:view-state-scroll
                                    (eikonal.base:session-view-state
                                     (eikonal.editor.base:document-surface-session pane)))))
                (eikonal.editor.base::com-document-surface-line-start)
                (let ((scroll-after (eikonal.base:view-state-scroll
                                     (eikonal.base:session-view-state input-session))))
                  ;; 输入框只有三行高，整行（含 descent）可见可能要把滚动量挪几个像素；
                  ;; 允许一行以内的小调整，但不许翻页。
                  (check "Home 在输入框里动光标到行首（只做整行级微调）"
                         (and (= 4 (input-flat-caret pane))
                              (< (abs (- scroll-after scroll-before)) 10))
                         (format nil "flat=~s scroll ~s -> ~s"
                                 (input-flat-caret pane) scroll-before scroll-after)))
                (eikonal.editor.base::com-document-surface-line-end)
                (let ((scroll-after (eikonal.base:view-state-scroll
                                     (eikonal.base:session-view-state input-session))))
                  (check "End 在输入框里动光标到行尾（只做整行级微调）"
                         (and (= 7 (input-flat-caret pane))
                              (< (abs (- scroll-after scroll-before)) 10))
                         (format nil "flat=~s scroll ~s -> ~s"
                                 (input-flat-caret pane) scroll-before scroll-after))))
              ;; 粘贴多行后上下键必须还是光标移动；历史不能继续抢 :UP / :DOWN。
              (check "输入框 ↑/↓ 绑到光标移动"
                     (and (eq (keystroke-command 'eikonal.editor.base::chat-input-table '(:up))
                              'eikonal.editor.base::com-document-surface-up)
                          (eq (keystroke-command 'eikonal.editor.base::chat-input-table '(:down))
                              'eikonal.editor.base::com-document-surface-down))
                     (format nil "up=~s down=~s"
                             (keystroke-command 'eikonal.editor.base::chat-input-table '(:up))
                             (keystroke-command 'eikonal.editor.base::chat-input-table '(:down))))
              (check "输入框历史改绑到 C-上/C-下"
                     (and (eq (keystroke-command 'eikonal.editor.base::chat-input-table
                                                 '(:up :control))
                              'eikonal.editor.base::com-chat-history-previous)
                          (eq (keystroke-command 'eikonal.editor.base::chat-input-table
                                                 '(:down :control))
                              'eikonal.editor.base::com-chat-history-next))
                     (format nil "C-up=~s C-down=~s"
                             (keystroke-command 'eikonal.editor.base::chat-input-table
                                                '(:up :control))
                             (keystroke-command 'eikonal.editor.base::chat-input-table
                                                '(:down :control))))
              (check "编辑区 C-上/C-下 仍按段移动（输入框的覆盖不外溢）"
                     (and (eq (keystroke-command
                               'eikonal.editor.base::document-surface-table
                               '(:up :control))
                              'eikonal.editor.base::com-document-surface-backward-paragraph)
                          (eq (keystroke-command
                               'eikonal.editor.base::document-surface-table
                               '(:down :control))
                              'eikonal.editor.base::com-document-surface-forward-paragraph)))
              (check "C-Backspace 与 M-Backspace 都删前一个词"
                     (and (eq (keystroke-command
                               'eikonal.editor.base::text-editing-table
                               '(#\Backspace :control))
                              'eikonal.editor.base::com-document-editor-erase-word)
                          (eq (keystroke-command
                               'eikonal.editor.base::text-editing-table
                               '(#\Backspace :meta))
                              'eikonal.editor.base::com-document-editor-erase-word)))
              (check "Shift-C-Backspace / Shift-M-Backspace 都删整行"
                     (and (eq (keystroke-command
                               'eikonal.editor.base::text-editing-table
                               '(#\Backspace :control :shift))
                              'eikonal.editor.base::com-document-editor-kill-whole-line)
                          (eq (keystroke-command
                               'eikonal.editor.base::text-editing-table
                               '(#\Backspace :meta :shift))
                              'eikonal.editor.base::com-document-editor-kill-whole-line)))
              ;; 光查表不够：真键盘的 Backspace 事件带字符，CLIM 以前会把 Shift 位
              ;; 清掉，于是 Shift-C-Backspace 与 C-Backspace 撞车、解析成删词。
              ;; 这里用真事件形状再验一遍手势匹配。
              (let ((event (make-instance 'eikonal.clim:key-press-event
                                          :sheet nil
                                          :key-character #\Backspace
                                          :key-name :backspace
                                          :modifier-state
                                          (logior eikonal.clim:+control-key+
                                                  eikonal.clim:+shift-key+))))
                (check "Shift-C-Backspace 的按键事件匹配整行删除"
                       (eikonal.clim:event-matches-gesture-name-p
                        event '(#\Backspace :control :shift)))
                (check "Shift-C-Backspace 不再匹配 C-Backspace 删词"
                       (not (eikonal.clim:event-matches-gesture-name-p
                             event '(#\Backspace :control)))))
              (eikonal.editor.base::chat-input-set-text
               buffer (format nil "one two~%three four~%five") frame)
              (set-input-caret pane 12)
              (eikonal.editor.base::com-document-editor-kill-whole-line)
              (check "删整行：中间行连换行一起删掉"
                     (string= (eikonal.base:buffer-text buffer)
                              (format nil "one two~%five"))
                     (eikonal.base:buffer-text buffer))
              (check "删整行：被删的那行进了 kill ring"
                     (string= (eikonal.base:kill-ring-current-text)
                              (format nil "three four~%"))
                     (eikonal.base:kill-ring-current-text))
              (eikonal.editor.base::chat-input-set-text buffer (format nil "one~%two") frame)
              (set-input-caret pane 5)
              (eikonal.editor.base::com-document-editor-kill-whole-line)
              (check "删整行：最后一行只删正文，保留上一行换行"
                     (string= (eikonal.base:buffer-text buffer)
                              (format nil "one~%"))
                     (format nil "~s len=~d"
                             (eikonal.base:buffer-text buffer)
                             (length (eikonal.base:buffer-text buffer))))
              (check "删整行：最后一行 kill ring 不含上一行换行"
                     (string= (eikonal.base:kill-ring-current-text) "two")
                     (eikonal.base:kill-ring-current-text))
              (eikonal.editor.base::chat-input-set-text buffer (format nil "abc~%def") frame)
              (set-input-caret pane 7)
              (eikonal.editor.base::com-document-surface-up)
              (check "输入框多行 ↑ 从末行移到上一行"
                     (= 3 (input-flat-caret pane))
                     (format nil "flat=~s" (input-flat-caret pane)))
              (eikonal.editor.base::com-document-surface-down)
              (check "输入框多行 ↓ 从上一行移回末行"
                     (= 7 (input-flat-caret pane))
                     (format nil "flat=~s" (input-flat-caret pane)))
              (check "共享命令没有改编辑区正文"
                     (equal (funcall main-text) main-before)
                     (format nil "main=~s" (funcall main-text)))

              ;; 回归（2026-11-10）：真实命令路径的光标。此前这里调用的是
              ;; 未绑键的 CHAT-INPUT-* 函数，真正按键走的是共享命令；本段一律用
              ;; 共享命令，覆盖行边界、IME 与撤销。
              (eikonal.editor.base::chat-input-set-text buffer (format nil "ab~%cd") frame)
              (set-input-caret pane 3)
              (eikonal.editor.base::com-document-editor-backspace)
              (check "第二行行首退格：合并成一行，光标在接缝后"
                     (and (string= (eikonal.base:buffer-text buffer) "abcd")
                          (= 2 (input-flat-caret pane)))
                     (format nil "text=~s flat=~s"
                             (eikonal.base:buffer-text buffer) (input-flat-caret pane)))

              (eikonal.editor.base::chat-input-set-text buffer (format nil "ab~%") frame)
              (set-input-caret pane 3)
              (eikonal.editor.base::com-document-editor-insert #\X)
              (check "换行后打字：字落在新行，不是换行前"
                     (and (string= (eikonal.base:buffer-text buffer) (format nil "ab~%X"))
                          (= 4 (input-flat-caret pane)))
                     (format nil "text=~s flat=~s"
                             (eikonal.base:buffer-text buffer) (input-flat-caret pane)))

              (eikonal.editor.base::chat-input-set-text buffer (format nil "ab~%") frame)
              (set-input-caret pane 3)
              (eikonal.editor.base::com-document-editor-insert #\中)
              (check "换行后 IME/非 ASCII 字：同样落在新行"
                     (and (string= (eikonal.base:buffer-text buffer) (format nil "ab~%中"))
                          (= 4 (input-flat-caret pane)))
                     (format nil "text=~s flat=~s"
                             (eikonal.base:buffer-text buffer) (input-flat-caret pane)))

              (eikonal.editor.base::chat-input-set-text buffer "abc" frame)
              (set-input-caret pane 1)
              (eikonal.editor.base::com-document-editor-insert #\X)
              (eikonal.editor.base::com-document-editor-undo)
              (check "撤销插入后光标回到插入点"
                     (and (string= (eikonal.base:buffer-text buffer) "abc")
                          (= 1 (input-flat-caret pane)))
                     (format nil "text=~s flat=~s"
                             (eikonal.base:buffer-text buffer) (input-flat-caret pane)))

              (eikonal.editor.base::chat-input-set-text buffer (format nil "ab~%cd") frame)
              (set-input-caret pane 4)
              (eikonal.editor.base::com-document-surface-line-start)
              (check "第二行 C-a 回到本行行首"
                     (= 3 (input-flat-caret pane))
                     (format nil "flat=~s" (input-flat-caret pane)))

              ;; M-x goal：焦点仍在聊天输入框，只换占位提示；Esc 恢复进入前的草稿。
              (eikonal.editor.base::chat-input-set-text buffer "draft" frame)
              (eikonal.editor.base::chat-goal-begin-edit frame)
              (check "M-x goal 把焦点留在聊天输入框，并进入目标模式"
                     (and (eq (eikonal.editor.base::frame-chat-input-intent frame) :goal)
                          (eq :input (eikonal.editor.base::focus-target-kind
                                (eikonal.editor.base::focus-target frame)))
                          (string= "" (eikonal.base:buffer-text buffer))))
              (check "M-x goal 只换输入框占位提示"
                     (string= "输入目标，回车确认，Esc 取消"
                              (eikonal.editor.base::chat-input-placeholder frame)))
              (eikonal.editor.base::chat-input-set-text buffer "new goal" frame)
              (eikonal.editor.base::chat-goal-input-cancel frame)
              (check "Esc 退出目标模式并恢复原草稿"
                     (and (null (eikonal.editor.base::frame-chat-input-intent frame))
                          (string= "draft" (eikonal.base:buffer-text buffer))
                          (string= "发消息…" (eikonal.editor.base::chat-input-placeholder frame))))
              ;; 回归（2026-11-15 第二轮）：命令循环的事务开在编辑器上，输入框是
              ;; 另一块 document；目标编辑/取消都要能挂起它，不能报「事务不能跨
              ;; document 嵌套」，也不能先把 frame 槽写坏再失败。
              (let ((other (eikonal.base:make-text-buffer-from-string "other")))
                (eikonal.editor.base::chat-input-set-text buffer "draft" frame)
                (eikonal.document:with-document-transaction (other)
                  (eikonal.editor.base::chat-goal-begin-edit frame))
                (check "目标编辑能挂起编辑器上的外层事务"
                       (and (eq (eikonal.editor.base::frame-chat-input-intent frame) :goal)
                            (string= "" (eikonal.base:buffer-text buffer))))
                (eikonal.document:with-document-transaction (other)
                  (eikonal.editor.base::chat-goal-input-cancel frame))
                (check "目标取消能挂起外层事务并恢复草稿"
                       (and (null (eikonal.editor.base::frame-chat-input-intent frame))
                            (string= "draft" (eikonal.base:buffer-text buffer)))))
              ;; 2026-11-16：焦点去对话区 = 离开输入框，必须取消目标编辑并恢复草稿。
              (eikonal.editor.base::chat-input-set-text buffer "draft2" frame)
              (eikonal.editor.base::chat-goal-begin-edit frame)
              (eikonal.editor.base::chat-transcript-buffer-focus frame)
              (check "焦点进对话区会取消目标模式并恢复草稿"
                     (and (null (eikonal.editor.base::frame-chat-input-intent frame))
                          (string= "draft2" (eikonal.base:buffer-text buffer))
                          (eq :transcript (eikonal.editor.base::focus-target-kind
                                           (eikonal.editor.base::focus-target frame)))))
              ;; 后面那条回车用例预期草稿是 "draft"；把状态放回去。
              (eikonal.editor.base::chat-input-focus frame)
              (eikonal.editor.base::chat-input-set-text buffer "draft" frame)
              ;; 回车：仍然是输入框提交，但不走 SEND-CHAT-MESSAGE；成功后恢复草稿。
              (let ((old-backend (eikonal.chat:chat-session-backend session)))
                (unwind-protect
                     (progn
                       (setf (eikonal.chat:chat-session-backend session)
                             (make-instance 'goal-input-test-backend))
                       (eikonal.editor.base::chat-goal-begin-edit frame)
                       (eikonal.editor.base::chat-input-set-text buffer "新目标" frame)
                       (check "目标编辑回车提交，不发给模型"
                              (and (eikonal.editor.base::chat-input-send frame)
                                   (null (eikonal.editor.base::frame-chat-input-intent frame))
                                   (string= "draft" (eikonal.base:buffer-text buffer)))))
                  (setf (eikonal.chat:chat-session-backend session) old-backend)))

              ;; 2026-11-16：切会话时输入框草稿按会话存取，A 的半句话不能跟到 B。
              (let ((other (eikonal.chat:make-chat-session)))
                (setf (eikonal.editor.base::frame-chat-session frame) session)
                (eikonal.editor.base::chat-input-set-text buffer "draft-A" frame)
                (eikonal.editor.base::chat-input-swap-session-draft frame other)
                (check "切到新会话：A 的草稿没有跟过去"
                       (string= "" (eikonal.base:buffer-text buffer))
                       (format nil "~s" (eikonal.base:buffer-text buffer)))
                (setf (eikonal.editor.base::frame-chat-session frame) other)
                (eikonal.editor.base::chat-input-swap-session-draft frame session)
                (check "切回原会话：A 的草稿回来了"
                       (string= "draft-A" (eikonal.base:buffer-text buffer))
                       (format nil "~s" (eikonal.base:buffer-text buffer))))

              ;; flat -> position -> flat 对每个偏移都要闭合（换行/末尾在内）。
              (eikonal.editor.base::chat-input-set-text buffer (format nil "ab~%cd~%") frame)
              (let* ((session (eikonal.editor.base:document-surface-session pane))
                     (document (eikonal.base:session-document session))
                     (length (length (eikonal.document:document-plain-text document)))
                     (ok t)
                     (bad nil))
                (loop for offset from 0 to length
                      for position = (eikonal.editor.base::document-surface-position-from-flat
                                      document offset)
                      for back = (eikonal.editor.base::document-surface-flat-position
                                  document position)
                      unless (= offset back)
                        do (setf ok nil bad (list offset back)))
                (check "flat ↔ position 对每个偏移闭合（含换行/末尾）"
                       ok (format nil "bad=~s" bad)))
              ;; 回归（2026-11-10）：命令事务要到命令返回后才提交，插字/退格那一刻
              ;; REVISION 还没动。版面缓存如果只看 revision，这次重画拿到的是编辑前的
              ;; 版式——英文逐字输入新字不显示，退格后旧字还留在光标处。这里把编辑包进
              ;; 真实的命令事务，直接断言「这次重画用的版面文本」。
              (eikonal.editor.base::chat-input-set-text buffer "" frame)
              ;; 先把当前 revision 的版面暖进缓存：不暖的话，SET-TEXT 刚推高
              ;; revision，插入时本来就会重建，测不出「事务内 revision 不动」这条。
              (eikonal.editor.base::document-surface-layout pane)
              (let ((drawn nil))
                (eikonal.document:call-with-document-command-transaction
                 buffer
                 (lambda ()
                   (eikonal.editor.base::com-document-editor-insert #\a)
                   (setf drawn (layout-text
                                (eikonal.editor.base::document-surface-layout pane))))
                 :commit-on-error t)
                (check "命令事务内插字：重画用的版面已含新字"
                       (and (string= (eikonal.base:buffer-text buffer) "a")
                            (search "a" drawn))
                       (format nil "text=~s drawn=~s"
                               (eikonal.base:buffer-text buffer) drawn)))
              ;; 提交后再暖一次：让「a」的版面落在当前 revision 上，退格那条
              ;; 才是在测「事务内 revision 不动」，而不是测一次冷启动。
              (eikonal.editor.base::document-surface-layout pane)
              (let ((drawn nil))
                (eikonal.document:call-with-document-command-transaction
                 buffer
                 (lambda ()
                   (eikonal.editor.base::com-document-editor-backspace)
                   (setf drawn (layout-text
                                (eikonal.editor.base::document-surface-layout pane))))
                 :commit-on-error t)
                (check "命令事务内退格：重画用的版面不再含被删的字"
                       (and (string= (eikonal.base:buffer-text buffer) "")
                            (not (search "a" drawn)))
                       (format nil "text=~s drawn=~s"
                               (eikonal.base:buffer-text buffer) drawn))))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)))

(report-audit :label "聊天输入框检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-INPUT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-INPUT-FAILED~%") (uiop:quit 1)))
