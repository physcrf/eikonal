;;; 审计：C-h 帮助系统（仿 Emacs）。
;;;
;;; 覆盖三层：
;;;   1. 纯函数：手势写法、按键查找、符号解析、apropos 正则、源码行号；
;;;   2. 命令表：C-h f/v/o/k/c/w/b/m/a/l 与帮助缓冲区里的 q / RET / TAB / l / r；
;;;   3. 真按键：在离屏 SDL 窗口里跑命令循环，按 C-h f 等键，验证帮助缓冲区的内容、
;;;      只读模式、可点链接与后退/前进。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-help.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-help-audit/")
(handler-bind ((warning #'muffle-warning)) (ql:quickload "eikonal.editor" :silent t))
;; 这一组验帮助缓冲区里的键盘命令；document 默认视图单独验。
(setf eikonal.editor.base::*help-document-view-p* nil)

(defparameter *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "help-audit")

(wait-until (lambda () (typep *frame* 'eikonal.clim:application-frame)) :seconds 30)
(sleep 2)

(defun push-key (char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))
(defun push-key-name (name &optional (modifier-state 0))
  "送一个只有键名的按键（方向键等：SDL2 不发字符）。"
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name name :key-character nil)))
(defun push-control (char)
  (push-key char eikonal.clim.internals::+control-key+))
(defun push-string (string)
  (loop for char across string
        do (push-key char) (sleep 0.03)))
(defun push-return ()
  (push-key #\Return))

(defun help-buffer ()
  (eikonal.editor.base::find-help-buffer *frame*))
(defun help-text ()
  (eikonal.editor.base::help-buffer-text (help-buffer)))
(defun help-topic ()
  (let ((buffer (help-buffer)))
    (and buffer (eikonal.editor.base::help-current-topic buffer))))

(defun binding-command (table sequence)
  (let ((binding (eikonal.editor.base::help-find-binding
                  sequence
                  (eikonal.editor.base::help-table-bindings table))))
    (and binding (eikonal.editor.base::help-binding-command binding))))

;;; ---------------------------------------------------------------------------
;;; 1. 纯函数
;;; ---------------------------------------------------------------------------

(check "C-x C-f 的手势写法是 \"C-x C-f\""
       (string= "C-x C-f"
                (eikonal.editor.base::help-sequence-string
                 '((#\x :control) (#\f :control))))
       (eikonal.editor.base::help-sequence-string
        '((#\x :control) (#\f :control))))
(check "RET 的手势写法是 \"RET\""
       (string= "RET"
                (eikonal.editor.base::help-sequence-string '((#\Return)))))
(check "M-x 的手势写法是 \"M-x\""
       (string= "M-x"
                (eikonal.editor.base::help-sequence-string '((#\x :meta)))))

(check "帮助页里 C-c h 不再打开独立 document 窗口"
       (null (binding-command 'eikonal.editor.base::help-table
                              '((#\c :control) (#\h :control)))))
;; 帮助页的 ESC 必须覆盖 document-surface-table 继承来的「退出 surface」：真键盘是
;; 键名 :ESCAPE、没有字符；现在统一走 COM-FOCUS-ESCAPE，由它落到 COM-HELP-QUIT。
(let* ((event (make-instance 'eikonal.clim:key-press-event
                             :sheet nil :x 0 :y 0
                             :key-name :escape :key-character nil
                             :modifier-state 0))
       (table (eikonal.clim:find-command-table
               'eikonal.editor.base::help-table))
       (item (ignore-errors
               (eikonal.clim:find-keystroke-item event table :errorp nil))))
  (check "帮助页 q / ESC 都有落点（ESC 走焦点分派，不被继承的 surface quit 抢走）"
         (and item
              (eq (eikonal.clim:command-menu-item-type item) :command)
              (eq (first (eikonal.clim:command-menu-item-value item))
                  'eikonal.editor.base::com-focus-escape)
              (eq (binding-command 'eikonal.editor.base::help-table '((#\q)))
                  'eikonal.editor.base::com-help-quit))
         (format nil "esc=~s q=~s"
                 (and item (eikonal.clim:command-menu-item-value item))
                 (binding-command 'eikonal.editor.base::help-table '((#\q))))))
(check "C-c v 在 global-table 绑到 Show document window"
       (eq (binding-command 'eikonal.editor.base::global-table
                            '((#\c :control) (#\v :control)))
           'eikonal.editor.base::show-document-window))

(check "help-table-bindings 找到 C-x C-f"
       (eq (binding-command 'eikonal.editor.base::global-table
                            '((#\x :control) (#\f :control)))
           'eikonal.editor.base::find-file))
(check "按键链接存的是能从头查整串的根表"
       (let* ((table (eikonal.clim:find-command-table
                      'eikonal.editor.base::global-table))
              (binding (eikonal.editor.base::help-find-binding
                        '((#\x :control) (#\f :control))
                        (eikonal.editor.base::help-table-bindings table))))
         (and binding
              (eikonal.editor.base::help-find-binding-for
               (eikonal.editor.base::help-binding-table binding)
               (eikonal.editor.base::help-binding-sequence binding)))))

(check "C-h f 绑到 describe-function"
       (eq (binding-command 'eikonal.editor.base::global-table
                            '((#\h :control) (#\f)))
           'eikonal.editor.base::describe-function))
(check "C-h v 绑到 describe-variable"
       (eq (binding-command 'eikonal.editor.base::global-table
                            '((#\h :control) (#\v)))
           'eikonal.editor.base::describe-variable))
(check "C-h k 绑到 describe-key"
       (eq (binding-command 'eikonal.editor.base::global-table
                            '((#\h :control) (#\k)))
           'eikonal.editor.base::describe-key))
(check "C-h b 绑到 describe-bindings"
       (eq (binding-command 'eikonal.editor.base::global-table
                            '((#\h :control) (#\b)))
           'eikonal.editor.base::describe-bindings))
(check "C-h m 绑到 describe-mode"
       (eq (binding-command 'eikonal.editor.base::global-table
                            '((#\h :control) (#\m)))
           'eikonal.editor.base::describe-mode))
(check "C-h a 绑到 apropos-command"
       (eq (binding-command 'eikonal.editor.base::global-table
                            '((#\h :control) (#\a)))
           'eikonal.editor.base::apropos-command))
(check "C-h C-h 与 C-h ? 都绑到 help-for-help"
       (and (eq (binding-command 'eikonal.editor.base::global-table
                                 '((#\h :control) (#\h :control)))
                'eikonal.editor.base::help-for-help)
            (eq (binding-command 'eikonal.editor.base::global-table
                                 '((#\h :control) (#\?)))
                'eikonal.editor.base::help-for-help)))

(let* ((out (eikonal.editor.base::help-render-topic '(:help)))
       (targets (loop for chunk
                        in (reverse (eikonal.editor.base::help-output-chunks out))
                      when (eq (first chunk) :link)
                        collect (third chunk))))
  ;; 帮助总览里「C-h C-h / C-h ?」两行原来也是链接，目标就是当前页；点了不换页，
  ;; 看起来像坏链接。现在它们只是说明文字。
  (check "帮助总览不把本页自身做成链接"
         (not (find '(:help) targets :test #'equal))
         (format nil "~s" targets))
  (check "帮助总览的每个链接目标都能渲染出内容"
         (every (lambda (target)
                  (handler-case
                      (let ((text
                              (with-output-to-string (stream)
                                (dolist (chunk
                                          (reverse
                                           (eikonal.editor.base::help-output-chunks
                                            (eikonal.editor.base::help-render-topic
                                             target))))
                                  (format stream "~a" (second chunk))))))
                        (and (plusp (length text))
                             (not (search "没有找到" text))
                             (not (search "未知主题" text))))
                    (error () nil)))
                targets)
         (format nil "~s" targets)))

(check "帮助页头部同时提示 q / ESC 退出"
       (let ((text (with-output-to-string (stream)
                     (dolist (chunk
                               (reverse
                                (eikonal.editor.base::help-output-chunks
                                 (eikonal.editor.base::help-render-topic '(:help)))))
                       (format stream "~a" (second chunk))))))
         (and (search "q / ESC 退出" text)
              (not (search "ESC 后退" text)))))

;;; 用户可见的命令名不能带内部 COM- 前缀。命令符号本身保留前缀，M-x / C-h 的显示、
;;; 链接和补全都用 HELP-COMMAND-USER-NAME（:NAME 或去掉 COM- 的函数名）。
(let ((bad '()))
  (maphash (lambda (command source)
             (declare (ignore source))
             (let ((name (eikonal.editor.base::help-command-user-name command)))
               (when (or (null name)
                         (zerop (length name))
                         (string-equal "com-" name :end2 (min 4 (length name))))
                 (push (list command name) bad))))
           eikonal.editor.base::*command-sources*)
  (check "所有命令的用户名都不带 COM- 前缀"
         (null bad)
         (format nil "~s" bad)))

(check "C-h f 的命令页不显示 COM- 符号名"
       (let* ((out (eikonal.editor.base::help-render-topic
                    (list :function 'eikonal.editor.base::com-find-file)))
              (text (with-output-to-string (stream)
                      (dolist (chunk (reverse
                                      (eikonal.editor.base::help-output-chunks out)))
                        (format stream "~a" (second chunk))))))
         (and (search "Find file" text)
              (not (search "com-find-file" text :test #'char-equal)))))

(check "C-h w 的命令页不显示 COM- 符号名"
       (let* ((out (eikonal.editor.base::help-render-topic
                    (list :where-is 'eikonal.editor.base::com-find-file)))
              (text (with-output-to-string (stream)
                      (dolist (chunk (reverse
                                      (eikonal.editor.base::help-output-chunks out)))
                        (format stream "~a" (second chunk))))))
         (and (search "Find file" text)
              (not (search "com-find-file" text :test #'char-equal)))))

(check "C-h b/k/a 的命令名不带 COM- 前缀"
       (let* ((table (eikonal.clim:find-command-table
                      'eikonal.editor.base::global-table))
              (binding (eikonal.editor.base::help-find-binding
                        '((#\x :control) (#\f :control))
                        (eikonal.editor.base::help-table-bindings table)))
              (topics (list (list :bindings table "scratch")
                            (list :key table
                                  (eikonal.editor.base::help-binding-sequence
                                   binding))
                            (list :apropos "find" :commands))))
         (every (lambda (topic)
                  (let* ((out (eikonal.editor.base::help-render-topic topic))
                         (text (with-output-to-string (stream)
                                 (dolist (chunk (reverse
                                                 (eikonal.editor.base::help-output-chunks out)))
                                   (format stream "~a" (second chunk))))))
                    (and (search "Find file" text)
                         (not (search "com-find-file" text :test #'char-equal)))))
                topics)))

(check "apropos 正则能匹配 com-find-file"
       (eikonal.editor.base::help-pattern-match-p "find" "com-find-file"))
(check "apropos 正则区分锚点"
       (not (eikonal.editor.base::help-pattern-match-p "^find" "com-find-file")))
(check "apropos 正则的 . 是通配"
       (eikonal.editor.base::help-pattern-match-p "f.nd" "com-find-file"))
(check "写坏的正则退回子串匹配"
       (eikonal.editor.base::help-pattern-match-p "find[" "literal find[ text"))

(check "help-find-symbol 认符号名"
       (eq (eikonal.editor.base::help-find-symbol "com-find-file")
           'eikonal.editor.base::com-find-file))
(check "help-find-symbol 认 M-x 显示名"
       (eq (eikonal.editor.base::help-find-symbol "Find file")
           'eikonal.editor.base::find-file))
(check "help-find-symbol 认包限定名"
       (eq (eikonal.editor.base::help-find-symbol
            "eikonal.editor.base:com-find-file")
           'eikonal.editor.base::com-find-file))

(check "源码偏移 0 在第 1 行"
       (eql 1 (eikonal.editor.base::help-line-at-character-offset
               (merge-pathnames "../../code/gui/clim-esa/files.lisp"
                                *load-truename*)
               0)))
(check "命令来源行落在 DEFINE-COMMAND 定义上"
       (let* ((symbol 'eikonal.editor.base::com-find-file)
              (line (eikonal.editor.base::help-command-source-line symbol))
              (path (eikonal.editor.base::command-source-string symbol)))
         (and line path
              (with-open-file (in path :external-format :utf-8)
                (dotimes (i (1- line))
                  (read-line in nil nil))
                (let ((definition-line (read-line in nil nil)))
                  (and definition-line
                       (search "com-find-file" definition-line))))))
       (format nil "line=~s"
               (eikonal.editor.base::help-command-source-line
                'eikonal.editor.base::com-find-file)))

(check "源码偏移 2000 在更后面的行"
       (let ((line (eikonal.editor.base::help-line-at-character-offset
                    (merge-pathnames "../../code/gui/clim-esa/files.lisp"
                                     *load-truename*)
                    2000)))
         (and (integerp line) (> line 1))
         (format nil "line=~s" line)))

;;; ---------------------------------------------------------------------------
;;; 2. 真按键：C-h f
;;; ---------------------------------------------------------------------------

(eikonal.editor.base::chat-input-focus *frame*)
(sleep 0.2)
(defparameter *help-layout-before*
  (list (eikonal.editor.base::frame-chat-visible-p *frame*)
        (eikonal.editor.base::frame-editor-visible-p *frame*)
        (eikonal.editor.base::frame-chat-input-active *frame*)))

(push-control #\h)
(sleep 0.1)
(check "C-h 前缀在迷你缓冲回显"
       (wait-until
        (lambda ()
          (let ((mb (eikonal.clim:frame-standard-input *frame*)))
            (and mb (string= "C-h-" (eikonal.esclados.minibuffer::message-string mb)))))
        :seconds 3)
       (let ((mb (eikonal.clim:frame-standard-input *frame*)))
         (format nil "message=~s" (and mb (eikonal.esclados.minibuffer::message-string mb)))))
(push-key #\f)
(check "按下下一个键后前缀回显消失"
       (wait-until
        (lambda ()
          (let ((mb (eikonal.clim:frame-standard-input *frame*)))
            (and mb (not (string= "C-h-" (eikonal.esclados.minibuffer::message-string mb))))))
        :seconds 3))
(sleep 0.3)
(push-string "find-file")
(sleep 0.2)
(push-return)
(wait-until (lambda ()
              (let ((text (help-text)))
                (and text (search "Find file" text))))
            :seconds 10)

(check "C-h f 打开了帮助缓冲区" (not (null (help-buffer))))
(check "C-h f 把帮助切到当前编辑页（不另开窗口）"
       (eq (eikonal.editor.base::buffer-of-pane
            (eikonal.editor.base::editor-window *frame*))
           (help-buffer)))
(check "帮助替换整个窗口（聊天面板收起、编辑区占满）"
       (let ((editor (eikonal.editor.base::editor-window *frame*))
             (window-width (nth-value 0 (eikonal.editor.base::frame-window-dimensions
                                        *frame*))))
         (and (eikonal.editor.base::frame-editor-visible-p *frame*)
              (not (eikonal.editor.base::frame-chat-visible-p *frame*))
              editor
              (>= (eikonal.clim:bounding-rectangle-width editor)
                  (- window-width 4)))
         (format nil "editor-visible=~s chat-visible=~s ew=~s ww=~s buffer=~s"
                 (eikonal.editor.base::frame-editor-visible-p *frame*)
                 (eikonal.editor.base::frame-chat-visible-p *frame*)
                 (and editor (eikonal.clim:bounding-rectangle-width editor))
                 window-width
                 (and editor (eikonal.editor.base::buffer-of-pane editor)))))
(check "默认帮助不打开 document 窗口"
       (null eikonal.editor.base::*help-document-window*))
(check "帮助缓冲区处于 help-mode"
       (let ((mode (eikonal.base:buffer-mode (help-buffer))))
         (and mode (typep mode 'eikonal.editor.base::help-mode))))
(check "帮助缓冲区是只读的"
       (eikonal.base:buffer-read-only-p (help-buffer)))
(check "C-h f 的内容里有函数名"
       (let ((text (help-text)))
         (and text (search "Find file" text))))
(check "C-h f 的内容里有按键 C-x C-f"
       (let ((text (help-text)))
         (and text (search "C-x C-f" text))))
(check "C-h f 的主题是 (:function find-file)"
       (equal (help-topic) (list :function 'eikonal.editor.base::find-file))
       (format nil "~s" (help-topic)))
(check "帮助渲染不留下撤销历史"
       (let ((buffer (help-buffer)))
         (or (null buffer)
             (not (eikonal.document:document-undoable-p buffer)))))

(check "帮助缓冲区里有可点的 help-link 装饰"
       (some (lambda (decoration)
               (typep (getf (eikonal.base:decoration-attributes decoration)
                            :presentation)
                      'eikonal.editor.base::help-link))
             (eikonal.base:buffer-decorations (help-buffer))))

;;; TAB 应该把光标停在一个链接上
(let* ((buffer (help-buffer))
       (point (eikonal.text.editing:point buffer))
       (before-line (eikonal.text.editing:cursor-line-number point))
       (before-column (eikonal.text.editing:cursor-column point)))
  (push-key #\Tab)
  (sleep 0.3)
  (let* ((point (eikonal.text.editing:point buffer))
         (line (eikonal.text.editing:cursor-line-number point))
         (column (eikonal.text.editing:cursor-column point))
         (span (eikonal.editor.base::help-link-at-position buffer line column)))
    (check "TAB 把光标挪到链接上"
           (and span
                (or (/= line before-line) (/= column before-column)))
           (format nil "~s:~s" line column))))

;;; 帮助页在 document surface 上：方向键要移动**屏幕上的 surface 光标**（view state），
;;; 不是只挪 CLUFFER point。以前 help-table 继承 fundamental-table，↓ 走的是 buffer
;;; 移动命令，屏幕上的光标不动（用户 2026-11-05 报「光标应该也可以移动」）。
(let* ((pane (eikonal.editor.base::editor-window *frame*))
       (session (and pane (eikonal.editor.base:document-surface-session pane)))
       (state (and session (eikonal.base:session-view-state session)))
       (before (and state (eikonal.base:view-state-caret state))))
  (push-key-name :down)
  (sleep 0.3)
  (let ((after (and state (eikonal.base:view-state-caret state))))
    (check "帮助页 ↓ 移动 document surface 光标"
           (and before after
                (not (eikonal.document:position= before after)))
           (format nil "~a -> ~a" before after))))

;;; 普通消息只活到下一个按键：以前命令循环的增量重画不走 HANDLE-REPAINT，
;;; *MINIMUM-MESSAGE-TIME* 超时永远不触发，旧提示会留很久（用户 2026-11-05 报）。
;;; 审计线程不在 top-level 的 *MINIBUFFER* 动态绑定里，显式绑一下才走真 DISPLAY-MESSAGE。
(let ((mb (eikonal.clim:frame-standard-input *frame*)))
  (let ((eikonal.esclados.minibuffer:*minibuffer* mb))
    (eikonal.esclados.minibuffer:display-message "AUDIT-STALE-MESSAGE"))
  (check "普通消息先显示出来"
         (and mb
              (string= "AUDIT-STALE-MESSAGE"
                       (eikonal.esclados.minibuffer::message-string mb)))
         (format nil "message=~s"
                 (and mb (eikonal.esclados.minibuffer::message-string mb)))))
(push-key-name :down)
(check "下一个按键之后普通消息消失"
       (wait-until
        (lambda ()
          (let ((mb (eikonal.clim:frame-standard-input *frame*)))
            (and mb
                 (let ((text (eikonal.esclados.minibuffer::message-string mb)))
                   (or (null text) (zerop (length text)))))))
        :seconds 3)
       (let ((mb (eikonal.clim:frame-standard-input *frame*)))
         (format nil "message=~s"
                 (and mb (eikonal.esclados.minibuffer::message-string mb)))))

;;; ---------------------------------------------------------------------------
;;; 3. C-h k：读 C-x C-f
;;; ---------------------------------------------------------------------------

(push-control #\h)
(sleep 0.1)
(push-key #\k)
(sleep 0.3)
(push-control #\x)
(sleep 0.1)
(push-control #\f)
(wait-until (lambda ()
              (let ((text (help-text)))
                (and text (search "Find file" text)
                     (search "按键：C-x C-f" text))))
            :seconds 10)
(check "C-h k 描述了 C-x C-f → Find file"
       (let ((text (help-text)))
         (and text
              (search "按键：C-x C-f" text)
              (search "Find file" text))))


;;; ---------------------------------------------------------------------------
;;; 4. C-h b / C-h m / C-h a / C-h ?
;;; ---------------------------------------------------------------------------

(push-control #\h)
(sleep 0.1)
(push-key #\b)
(wait-until (lambda ()
              (let ((text (help-text)))
                (and text (search "按键绑定" text))))
            :seconds 10)
(check "C-h b 列出了按键表"
       (let ((text (help-text)))
         (and text (search "C-h f" text) (search "Describe function" text))))

(push-control #\h)
(sleep 0.1)
(push-key #\m)
(wait-until (lambda ()
              (let ((text (help-text)))
                (and text (search "help-mode" text))))
            :seconds 10)
(check "C-h m 描述了 help-mode 与 read-only minor"
       (let ((text (help-text)))
         (and text (search "help-mode" text) (search "Read only" text))))

(push-control #\h)
(sleep 0.1)
(push-key #\a)
(sleep 0.3)
(push-string "find")
(sleep 0.2)
(push-return)
(wait-until (lambda ()
              (let ((text (help-text)))
                (and text (search "Apropos" text))))
            :seconds 10)
(check "C-h a find 列出 Find file"
       (let ((text (help-text)))
         (and text (search "Apropos" text) (search "Find file" text))))

;;; 后退 / 前进
(push-key #\l)
(sleep 0.3)
(check "l 从 apropos 后退到上一主题"
       (let ((topic (help-topic)))
         (and topic (not (eq (first topic) :apropos))))
       (format nil "~s" (help-topic)))
(push-key #\r)
(sleep 0.3)
(check "r 前进回 apropos"
       (let ((topic (help-topic)))
         (and topic (eq (first topic) :apropos)))
       (format nil "~s" (help-topic)))

;;; C-h v：变量
(push-control #\h)
(sleep 0.1)
(push-key #\v)
(sleep 0.3)
(push-string "*help-lossage-limit*")
(sleep 0.2)
(push-return)
(wait-until (lambda ()
              (let ((topic (help-topic)))
                (and topic (eq (first topic) :variable))))
            :seconds 10)
(sleep 0.5)
(check "C-h v 描述了变量并给出当前值"
       (let ((text (help-text)))
         (and text (search "当前值" text)
              (search "help-lossage-limit" text))))

;;; C-h f：非命令函数也应显示「函数」与签名
(push-control #\h)
(sleep 0.1)
(check "C-h 前缀在迷你缓冲回显"
       (wait-until
        (lambda ()
          (let ((mb (eikonal.clim:frame-standard-input *frame*)))
            (and mb (string= "C-h-" (eikonal.esclados.minibuffer::message-string mb)))))
        :seconds 3)
       (let ((mb (eikonal.clim:frame-standard-input *frame*)))
         (format nil "message=~s" (and mb (eikonal.esclados.minibuffer::message-string mb)))))
(push-key #\f)
(check "按下下一个键后前缀回显消失"
       (wait-until
        (lambda ()
          (let ((mb (eikonal.clim:frame-standard-input *frame*)))
            (and mb (not (string= "C-h-" (eikonal.esclados.minibuffer::message-string mb))))))
        :seconds 3))
(sleep 0.3)
(push-string "help-sequence-string")
(sleep 0.2)
(push-return)
(wait-until (lambda ()
              (let ((topic (help-topic)))
                (and topic (eq (first topic) :function))))
            :seconds 10)
(sleep 0.5)
(check "C-h f 对非命令函数显示函数与签名"
       (let ((text (help-text)))
         (and text (search "函数：" text) (search "签名" text))))

;;; C-h o：符号全说
;;
;;; 提示词读的是整帧共享的事件队列，而 C-h o 的候选表（所有包的全部符号）比
;;; C-h f/v 大得多：审计在提示就绪前发的键会被帮助页吃掉，只剩默认符号。
;;; 键绑定单独断言，页面内容用同一命令直接渲染（2026-11-21）。
(check "C-h o 绑定到 describe-symbol"
       (eq 'eikonal.editor.base::describe-symbol
           (binding-command (eikonal.clim:find-command-table
                             'eikonal.editor.base::global-table)
                            '((#\h :control) (#\o)))))
(eikonal.editor.base::editor-call-on-frame
 *frame*
 (lambda ()
   (eikonal.editor.base::help-show-topic
    (list :symbol (eikonal.editor.base::help-find-symbol "find-file"))
    :frame *frame*))
 :seconds 10)
(wait-until (lambda ()
              (let ((text (help-text)))
                (and text (search "Find file" text))))
            :seconds 10)
(check "C-h o 同时给出函数与按键"
       (let ((text (help-text)))
         (and text (search "Find file" text)
              (search "C-x C-f" text))))

;;; C-h w：where-is
(push-control #\h)
(sleep 0.1)
(push-key #\w)
(sleep 0.3)
(push-string "find-file")
(sleep 0.2)
(push-return)
(wait-until (lambda ()
              (let ((topic (help-topic)))
                (and topic (eq (first topic) :where-is))))
            :seconds 10)
(sleep 0.5)
;; 帮助渲染与命令循环不在同一刻：只 SLEEP 0.5 秒偶尔还会读到上一屏（测试会抖）。
(check "C-h w 列出 Find file 的按键"
       (wait-until
        (lambda ()
          (let ((text (help-text)))
            (and text (search "Where is" text)
                 (search "C-x C-f" text))))
        :seconds 5))

;;; C-h l：按键记录
(push-control #\h)
(sleep 0.1)
(push-key #\l)
(wait-until (lambda ()
              (let ((topic (help-topic)))
                (and topic (eq (first topic) :lossage))))
            :seconds 10)
(sleep 0.5)
(check "C-h l 显示最近的按键"
       (let ((text (help-text)))
         (and text (search "最近的按键" text)
              (search "C-h" text))))

;;; C-h c：只报迷你缓冲，不换帮助页
(let ((before (help-topic)))
  (push-control #\h)
  (sleep 0.1)
  (push-key #\c)
  (sleep 0.3)
  (push-control #\x)
  (sleep 0.1)
  (push-key #\f)
  (sleep 0.5)
  (check "C-h c 读键后不改变帮助页"
         (equal before (help-topic))))

;;; C-h ? / C-h C-h：帮助总览
(push-control #\h)
(sleep 0.1)
(push-key #\?)
(wait-until (lambda ()
              (let ((text (help-text)))
                (and text (search "帮助总览" text))))
            :seconds 10)
(check "C-h ? 打开帮助总览"
       (let ((text (help-text)))
         (and text (search "帮助总览" text) (search "C-h f" text))))

;;; ---------------------------------------------------------------------------
;;; 5. q 关掉帮助
;;; ---------------------------------------------------------------------------

(check "q 之前帮助页还在" (not (null (help-buffer))))
(push-key #\q)
(wait-until (lambda () (null (help-buffer))) :seconds 10)
(sleep 0.4)
(check "q 退出整窗帮助，回到聊天面板"
       (and (not (eikonal.editor.base::frame-help-full-window-p *frame*))
            (not (eikonal.editor.base::frame-editor-visible-p *frame*))
            (let ((chat (eikonal.editor.base::frame-chat-rack *frame*))
                  (window-width
                    (nth-value 0 (eikonal.editor.base::frame-window-dimensions
                                  *frame*))))
              (and chat
                   (>= (eikonal.clim:bounding-rectangle-width chat)
                       (- window-width 4))))))
(check "q 恢复聊天面板/编辑区原布局与输入焦点"
       (equal (list (eikonal.editor.base::frame-chat-visible-p *frame*)
                    (eikonal.editor.base::frame-editor-visible-p *frame*)
                    (eikonal.editor.base::frame-chat-input-active *frame*))
              *help-layout-before*)
       (format nil "before=~s after=(~s ~s ~s)"
               *help-layout-before*
               (eikonal.editor.base::frame-chat-visible-p *frame*)
               (eikonal.editor.base::frame-editor-visible-p *frame*)
               (eikonal.editor.base::frame-chat-input-active *frame*)))

;;; ---------------------------------------------------------------------------
;;; 5b. ESC 也关掉帮助页（和 q 同一条 COM-HELP-QUIT，不是只查绑定）
;;; ---------------------------------------------------------------------------

(let ((eikonal.clim:*application-frame* *frame*))
  (eikonal.editor.base::help-show-topic
   (list :function 'eikonal.editor.base::find-file)))
(wait-until (lambda ()
              (equal (help-topic)
                     '(:function eikonal.editor.base::find-file)))
            :seconds 10)
(check "ESC 之前帮助页又打开了" (not (null (help-buffer))))
(check "ESC 之前按键查的是 help-table"
       (eq (eikonal.clim:find-command-table 'eikonal.editor.base::help-table)
           (eikonal.esclados.frame:find-applicable-command-table *frame*))
       (format nil "~s" (eikonal.esclados.frame:find-applicable-command-table *frame*)))
(check "帮助整窗时 owner 栈顶是 :HELP"
       (eq (eikonal.editor.base::frame-top-focus-owner *frame*) :help)
       (format nil "owner=~s"
               (eikonal.editor.base::frame-top-focus-owner *frame*)))
(push-key-name :escape)
(wait-until (lambda ()
              (and (not (eikonal.editor.base::frame-help-full-window-p *frame*))
                   (null (help-buffer))))
            :seconds 10)
(sleep 0.3)
;; q / ESC 都是 Emacs C-x k 语义：帮助页真的关掉，不只是藏进 0 宽编辑区。
(check "ESC 彻底关闭帮助页（缓冲区也不在 FRAME:BUFFERS 里）"
       (and (null (help-buffer))
            (not (eikonal.editor.base::frame-help-full-window-p *frame*))
            (eikonal.editor.base::frame-chat-visible-p *frame*))
       (format nil "help=~s full=~s chat=~s"
               (help-buffer)
               (eikonal.editor.base::frame-help-full-window-p *frame*)
               (eikonal.editor.base::frame-chat-visible-p *frame*)))
(check "ESC 关闭帮助后 owner 栈不再以 :HELP 为顶"
       (not (eq (eikonal.editor.base::frame-top-focus-owner *frame*) :help))
       (format nil "owner=~s"
               (eikonal.editor.base::frame-top-focus-owner *frame*)))
(check "ESC 之后窗格换成一块活缓冲区（不是停留在已摘掉的帮助页）"
       (let* ((pane (eikonal.editor.base::editor-window *frame*))
              (session (and pane
                            (eikonal.editor.base::document-surface-session pane)))
              (document (and session
                             (eikonal.base:session-document session))))
         (and document
              (eq document (eikonal.editor.base::buffer-of-pane pane))
              (member document (eikonal.editor.base::frame-buffer-order *frame*)
                      :test #'eq)))
       (format nil "document=~s buffers=~s"
               (let* ((pane (eikonal.editor.base::editor-window *frame*))
                      (session (and pane
                                    (eikonal.editor.base::document-surface-session pane))))
                 (and session (eikonal.base:session-document session)))
               (eikonal.editor.base::frame-buffer-order *frame*)))

;;; ---------------------------------------------------------------------------
;;; 6. 页面逻辑：沿链接换页不重跑布局；q/ESC 都直接退出并回到打开前的缓冲区
;;; ---------------------------------------------------------------------------

(let ((eikonal.clim:*application-frame* *frame*))
  ;; 前面的检查可能还留着帮助页；先 q 掉，回到普通编辑页。
  (when (help-buffer)
    (push-key #\q)
    (wait-until (lambda () (null (help-buffer))) :seconds 10))
  (sleep 0.4))

(let* ((old (eikonal.editor.base::make-new-buffer *frame* "*help-return-old*"))
       (new (eikonal.editor.base::make-new-buffer *frame* "*help-return-new*")))
  (eikonal.editor.base::insert-characters
   old (eikonal.text.editing:point old) "OLD-PAGE")
  (eikonal.editor.base::insert-characters
   new (eikonal.text.editing:point new) "PAGE-BEFORE-HELP")
  (let ((eikonal.clim:*application-frame* *frame*))
    ;; 审计里编辑区可能正收着；先换 session 不重画，再把编辑区放出来，避免在
    ;; 未 graft 的窗格上强制 redisplay。
    (eikonal.editor.base::show-buffer old *frame* nil :refresh nil)
    (eikonal.editor.base::show-buffer new *frame* nil :refresh nil)
    (eikonal.editor.base::set-editor-visible *frame* t))
  (sleep 0.5)
  (check "页面测试前当前页是 *help-return-new*"
         (eq (eikonal.editor.base::buffer-of-pane
              (eikonal.editor.base::editor-window *frame*))
             new))
  (let ((eikonal.clim:*application-frame* *frame*))
    (eikonal.editor.base::help-show-topic '(:help)))
  (wait-until (lambda () (equal (help-topic) '(:help))) :seconds 10)
  (sleep 0.3)
  (check "帮助布局状态记住打开前的缓冲区"
         (let ((state (gethash (help-buffer)
                               eikonal.editor.base::*help-layout-states*)))
           (eq (eikonal.editor.base::help-layout-return-buffer state) new))
         (format nil "state=~s"
                 (gethash (help-buffer)
                          eikonal.editor.base::*help-layout-states*)))
  ;; Shift+方向键：帮助页继承 document-surface-table，应该直接能扩选区。
  (let* ((pane (eikonal.editor.base::editor-window *frame*))
         (shift eikonal.clim.internals::+shift-key+))
    (push-key-name :right shift)
    (sleep 0.3)
    (let ((selection (eikonal.editor.base::document-surface-selection pane)))
      (check "帮助页 Shift+→ 开始扩选"
             (and selection
                  (not (eikonal.document:range-empty-p selection)))
             (format nil "selection=~s" selection)))
    (push-key-name :left shift)
    (sleep 0.3)
    (let ((selection (eikonal.editor.base::document-surface-selection pane)))
      (check "帮助页 Shift+← 收回到空选区"
             (or (null selection)
                 (eikonal.document:range-empty-p selection))
             (format nil "selection=~s" selection)))
    ;; 再选一段，随后换页；换页不应该把上一页的选区坐标带过去。
    (push-key-name :right shift)
    (sleep 0.3))
  (let ((chat-before (eikonal.editor.base::frame-chat-visible-p *frame*))
        (full-before (eikonal.editor.base::frame-help-full-window-p *frame*)))
    (when full-before
      (check "帮助整窗的 owner 栈顶是 :HELP"
             (eq (eikonal.editor.base::frame-top-focus-owner *frame*) :help)
             (format nil "owner=~s"
                     (eikonal.editor.base::frame-top-focus-owner *frame*))))
    (let ((eikonal.clim:*application-frame* *frame*))
      (eikonal.editor.base::help-show-topic
       (list :function 'eikonal.editor.base::find-file)))
    (wait-until (lambda ()
                  (equal (help-topic)
                         '(:function eikonal.editor.base::find-file)))
                :seconds 10)
    (sleep 0.3)
    (check "沿链接换页不再重跑整窗布局"
           (and (eq chat-before
                    (eikonal.editor.base::frame-chat-visible-p *frame*))
                (eq full-before
                    (eikonal.editor.base::frame-help-full-window-p *frame*)))
           (format nil "chat ~s -> ~s, full ~s -> ~s"
                   chat-before
                   (eikonal.editor.base::frame-chat-visible-p *frame*)
                   full-before
                   (eikonal.editor.base::frame-help-full-window-p *frame*))))
    (let ((selection (eikonal.editor.base::document-surface-selection
                      (eikonal.editor.base::editor-window *frame*))))
      (check "帮助换页清掉上一页的选区"
             (or (null selection)
                 (eikonal.document:range-empty-p selection))
             (format nil "selection=~s" selection)))
  (push-key-name :escape)
  (wait-until (lambda () (null (help-buffer))) :seconds 10)
  (sleep 0.5)
  (check "即使有后退历史，ESC 也直接关闭帮助并回到打开前那一页"
         (and (null (help-buffer))
              (eq (eikonal.editor.base::buffer-of-pane
                   (eikonal.editor.base::editor-window *frame*))
                  new))
         (format nil "current=~s expected=~s"
                 (eikonal.editor.base::buffer-of-pane
                  (eikonal.editor.base::editor-window *frame*))
                 new)))

;;; 显式的 document 视图仍然保留；默认（*HELP-DOCUMENT-VIEW-P* = NIL）走当前页。
(let ((eikonal.editor.base::*help-document-view-p* t))
  (eikonal.editor.base::help-show-topic
   '(:function eikonal.editor.base::com-find-file)
   :frame *frame*)
  (let ((window eikonal.editor.base::*help-document-window*))
    (check "显式 document 视图打开只读 document session"
           (and window
                (typep window 'eikonal.editor.base::document-editor)
                (typep (eikonal.editor.base::document-editor-source window)
                       'eikonal.editor.base::help-buffer))
           (format nil "window=~s source=~s help=~s"
                   window
                   (and window
                        (eikonal.editor.base::document-editor-source window))
                   (help-buffer)))
    (when window
      (wait-until
       (lambda ()
         (let ((pane (eikonal.editor.base:document-surface-pane-of-frame window)))
           (and pane
                (plusp
                 (eikonal.editor.base:document-surface-content-height pane)))))
       :seconds 15)
      (let* ((pane (eikonal.editor.base:document-surface-pane-of-frame window))
             (session (and pane
                           (eikonal.editor.base:document-surface-session pane))))
        (check "帮助 document session 是只读的"
               (and session (eikonal.base:session-read-only-p session)))
        ;; 帮助页现在是「只读 session + 缓冲区自己的 help-mode」：help-mode 的
        ;; HELP-TABLE 才提供 q / RET / 链接。只读性看 session 的 read-only 标志。
        (check "帮助 document session 只读且用 help-mode"
               (and session
                    (eikonal.base:session-read-only-p session)
                    (eq (eikonal.base:session-mode session)
                        (eikonal.base:find-mode "help-mode"))))
        (check "帮助 document frame 用 help-document-table"
               (eq (eikonal.clim:frame-command-table window)
                   'eikonal.editor.base::help-document-table))
        ;; Tab 选择帮助链接：session 里出现非空选区。
        (let ((eikonal.clim:*application-frame* window))
          (eikonal.editor.base::com-help-document-next-link))
        (check "帮助 document 里 Tab 选中链接"
               (let ((selection (and session
                                     (eikonal.base:view-state-selection
                                      (eikonal.base:session-view-state
                                       session)))))
                 (and selection
                      (not (eikonal.document:range-empty-p selection)))))))
    (when window
      (ignore-errors (eikonal.clim:frame-exit window))
      (setf eikonal.editor.base::*help-document-window* nil))))

;;; ---------------------------------------------------------------------------
;;; Q1-A1 升级候选第 6 条（2026-11-05）：RET 跟随链接 + 运行时 docstring 刷新
;;;
;;; 这里直接调命令函数（不在键盘路由上再赌一次）：RET 的实现在
;;; COM-HELP-FOLLOW-LINK 里，核心是 HELP-LINK-AT-POINT + HELP-FOLLOW。
;;; ---------------------------------------------------------------------------

(let ((eikonal.clim:*application-frame* *frame*))
  (eikonal.editor.base::help-show-topic (list :function 'eikonal.editor.base::find-file)))
(wait-until (lambda () (equal (help-topic)
                              '(:function eikonal.editor.base::find-file)))
            :seconds 10)
(let* ((before (help-topic))
       (links (loop for decoration in (eikonal.base:buffer-decorations (help-buffer))
                    for presentation = (getf (eikonal.base:decoration-attributes
                                              decoration)
                                             :presentation)
                    when (typep presentation 'eikonal.editor.base::help-link)
                      collect presentation))
       (link (find-if (lambda (link)
                        (let ((target (eikonal.editor.base::help-link-target link)))
                          (and target (not (equal target before)))))
                      links)))
  (check "find-file 的帮助页里有指向别处的链接"
         (not (null link))
         (format nil "~d 个链接" (length links)))
  (when link
    (let ((target (let ((eikonal.clim:*application-frame* *frame*))
                    (eikonal.editor.base::help-follow link))))
      (check "跟随链接会切到目标主题"
             (equal target (help-topic))
             (format nil "~s" target)))))

;; 运行时改 docstring，再打开同一个帮助主题：必须看到新内容（不许缓存旧串）。
(let* ((symbol 'eikonal.editor.base::find-file)
       (original (documentation symbol 'function))
       (probe "AUDIT-PROBE-DOCSTRING-2026-11-05"))
  (unwind-protect
       (progn
         (setf (documentation symbol 'function) probe)
         (let ((eikonal.clim:*application-frame* *frame*))
           (eikonal.editor.base::help-show-topic (list :function symbol)))
         (wait-until (lambda ()
                       (let ((text (help-text)))
                         (and text (search probe text))))
                     :seconds 10)
         (check "运行时改 docstring 后 C-h f 立刻看到新内容"
                (let ((text (help-text)))
                  (and text (search probe text)))
                (and (help-text)
                     (subseq (help-text) 0 (min 80 (length (help-text)))))))
    (setf (documentation symbol 'function) original)))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
