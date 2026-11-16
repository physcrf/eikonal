;;; 审计 2：把 global-table / motion-table 的实际按键绑定打出来。
;;;   sbcl --non-interactive --load check-keybindings.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;; 必须在 eikonal.clim 加载之后：audit-tools 读取期就要 eikonal.clim 这个包存在。
(load (merge-pathnames "audit-tools.lisp" *load-truename*))

;; 本脚本自己数失败（不引 AUDIT-SUPPORT）；末尾的退出码也读这个。
(defvar *failures* 0)

(dump-table 'eikonal.esclados.standard-key-bindings::global-table)
(dump-table 'eikonal.editor.base::motion-table)

(format t "~&@@@ ===== com-insert-item 是否置脏标志 =====")
(format t "~&@@@ needs-saving 相关：~s~%"
        (let ((r '()))
          (do-symbols (s "EIKONAL.BASE")
            (when (search "NEEDS-SAVING" (symbol-name s)) (push (symbol-name s) r)))
          r))

;;; 四个方向键必须绑在**键名**手势上。SDL2 后端把箭头键报成 :LEFT / :RIGHT / :UP /
;;; :DOWN，而且不带字符（它不发 text input），所以 (#\Left) 那种字符写法永远匹配不上；
;;; 早先只有 (:left :control) 一类带修饰的绑（transform-table 的 eject/absorb），光按箭头
;;; 会掉到 COMMAND-FOR-UNBOUND-GESTURES 再报 "... is not bound"。左右按 item 走（镜像
;;; C-b / C-f），上下按**显示行**走（软换行折出来的行，不是逻辑行，见 MOTION-TABLE）。
;;; 这段盯住它们别再丢。
(defun keystroke-command-name (table keystroke &key (depth 0))
  "在命令表 TABLE（含继承）里找 KEYSTROKE 绑的命令名；没有给 NIL。

MAP-OVER-COMMAND-TABLE-KEYSTROKES 只走**这张表自己的**按键，所以这里顺 :INHERIT-FROM
递归 —— CHAT-SURFACE-TABLE 的移动键是从 DOCUMENT-SURFACE-TABLE 继承来的。"
  (let ((found nil)
        (tbl (eikonal.clim:find-command-table table)))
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
                thereis (keystroke-command-name parent keystroke
                                                :depth (1+ depth)))))))

(let ((failures 0))
  (flet ((check-arrow (name keystroke expected)
           (let ((got (keystroke-command-name 'eikonal.editor.base::motion-table keystroke)))
             (if (eq got expected)
                 (format t "~&@@@ 通过 ~a~%" name)
                 (progn
                   (incf failures)
                   (incf *failures*)
                   (format t "~&@@@ 失败 ~a：得到 ~s，期望 ~s~%" name got expected))))))
    (check-arrow "方向键 :left 绑到 com-backward-item"
                 '(:left) 'eikonal.editor.base::com-backward-item)
    (check-arrow "方向键 :right 绑到 com-forward-item"
                 '(:right) 'eikonal.editor.base::com-forward-item)
    (check-arrow "方向键 :up 绑到 com-previous-display-line"
                 '(:up) 'eikonal.editor.base::com-previous-display-line)
    (check-arrow "方向键 :down 绑到 com-next-display-line"
                 '(:down) 'eikonal.editor.base::com-next-display-line)
    ;; 全局常用键（用户 2026-10-22）：C-左右逐词、C-上下逐段；C-a / C-e 行首行尾。
    ;; WB1：C-左/右 走统一的 com-motion-word-*（surface 与缓冲区同一套词边界），
    ;; 不再直接指向 EDIT:WORD 的词单元。
    (check-arrow "C-左 逐词" '(:left :control)
                 'eikonal.editor.base::com-motion-word-backward)
    (check-arrow "C-右 逐词" '(:right :control)
                 'eikonal.editor.base::com-motion-word-forward)
    (check-arrow "C-上 逐段" '(:up :control)
                 'eikonal.editor.base::com-backward-paragraph)
    (check-arrow "C-下 逐段" '(:down :control)
                 'eikonal.editor.base::com-forward-paragraph)
    (check-arrow "C-a 行首" '(#\a :control)
                 'eikonal.editor.base::com-beginning-of-line)
    (check-arrow "C-e 行尾" '(#\e :control)
                 'eikonal.editor.base::com-end-of-line)
    ;; M+Shift+. 必须带出字符 #\>（不是 M-.）。(#\> :meta) 是 com-end-of-buffer。
    (let* ((mod (logior eikonal.clim.internals::+meta-key+
                        eikonal.clim.internals::+shift-key+))
           (char (eikonal.clim.sdl2::keyboard-event-character-from-key
                  (char-code #\.) :. mod))
           (event (make-instance 'eikonal.clim:key-press-event
                                 :sheet nil :modifier-state mod
                                 :key-name :. :key-character char)))
      (multiple-value-bind (name mods)
          (eikonal.clim.internals::normalize-keyboard-physical-gesture
           (list #\> :meta))
        (if (and (eql char #\>)
                 (eikonal.clim.internals::event-matches-gesture-p
                  event (list (list :keyboard name mods))))
            (format t "~&@@@ 通过 M+Shift+. 带出 #\\> 并匹配 M->~%")
            (progn
              (incf failures)
              (format t "~&@@@ 失败 M+Shift+.：char=~s~%" char))))))
  (incf *failures* failures)
  (format t "~&@@@ 失败数 = ~d~%" failures))

;;; 用户 2026-10-26 去掉重复的 Emacs 移动键；箭头 / C-箭头 / M-<> 等保留。
(let ((failures 0))
  (flet ((check-removed (name keystroke)
           (let ((got (keystroke-command-name
                       'eikonal.editor.base::motion-table keystroke)))
             (if (null got)
                 (format t "~&@@@ 通过 ~a 已移除~%" name)
                 (progn
                   (incf failures)
                   (format t "~&@@@ 失败 ~a 仍有绑定：~s~%" name got))))))
    (check-removed "C-f" '(#\f :control))
    (check-removed "C-b" '(#\b :control))
    (check-removed "C-n" '(#\n :control))
    (check-removed "C-p" '(#\p :control))
    (check-removed "M-b" '(#\b :meta))
    (check-removed "M-f" '(#\f :meta))
    (check-removed "M-{" '(#\{ :meta))
    (check-removed "M-}" '(#\} :meta))
    (check-removed "C-SPC" '(:space :control)))
  (incf *failures* failures)
  (format t "~&@@@ 失败数 = ~d~%" failures))

;;; M-方向键（用户 2026-10-23 要的「M-上 进聊天框、M-下 切回来」）：绑在 eikonal 自己的
;;; global-table 上，编辑区（经 fundamental-table）与聊天输入框/对话区都继承得到。
(let ((failures 0))
  (flet ((check-global (name keystroke expected)
           (let ((got (keystroke-command-name
                       'eikonal.editor.base::global-table keystroke)))
             (if (eq got expected)
                 (format t "~&@@@ 通过 ~a~%" name)
                 (progn
                   (incf failures)
                   (format t "~&@@@ 失败 ~a：得到 ~s，期望 ~s~%" name got expected))))))
    (check-global "M-上 去聊天" '(:up :meta)
                  'eikonal.editor.base::com-window-focus-up)
    (check-global "M-下 回编辑区" '(:down :meta)
                  'eikonal.editor.base::com-window-focus-down)
    (check-global "M-左 去聊天" '(:left :meta)
                  'eikonal.editor.base::com-window-focus-left)
    (check-global "M-右 回编辑区" '(:right :meta)
                  'eikonal.editor.base::com-window-focus-right))
  (incf *failures* failures)
  (format t "~&@@@ 失败数 = ~d~%" failures))

;;; Escape 两头都要有落点：聊天输入框里是「打开编辑区并交回字」，编辑区里是「回聊天输入框」。
;;; 编辑区原来没有这个直接绑定，只被 M-方向键补的 ESC 前缀占着，按一下会等下一个键或报
;;; `ESCAPE is not bound`（用户 2026-10-23 报的）。
(let ((failures 0))
  (flet ((check-escape (table name expected)
           (let ((got (keystroke-command-name table '(:escape))))
             (if (eq got expected)
                 (format t "~&@@@ 通过 ~a~%" name)
                 (progn
                   (incf failures)
                   (format t "~&@@@ 失败 ~a：得到 ~s，期望 ~s~%" name got expected))))))
    (check-escape 'eikonal.editor.base::chat-input-table
                  "输入框 Escape 走焦点分派"
                  'eikonal.editor.base::com-focus-escape)
    (check-escape 'eikonal.editor.base:fundamental-table
                  "纯文本区 Escape 走焦点分派"
                  'eikonal.editor.base::com-focus-escape)
    ;; 编辑面板（可编辑 surface）里的 Esc 是开/收聊天面板（用户 2026-11-16 要的）；
    ;; 主编辑区的只读 surface（line view）**不能**继承只读窗口的 Esc = 关窗：那一下会
    ;; 把整个 eikonal 关掉（同一天报的「Esc 连按三次退出」）。
    (check-escape 'eikonal.editor.base::main-document-surface-table
                  "编辑面板 Escape 走焦点分派"
                  'eikonal.editor.base::com-focus-escape)
    (check-escape 'eikonal.editor.base::main-line-view-table
                  "line view Escape 走焦点分派"
                  'eikonal.editor.base::com-focus-escape)
    (check-escape 'eikonal.editor.base::document-surface-table
                  "独立 document surface Escape 走焦点分派"
                  'eikonal.editor.base::com-focus-escape)
    (check-escape 'eikonal.editor.base::chats-table
                  "对话清单 Escape 走焦点分派"
                  'eikonal.editor.base::com-focus-escape))
  (incf *failures* failures)
  (format t "~&@@@ 失败数 = ~d~%" failures))

;;; **真键盘事件是键名 `:ESCAPE`、没有字符**（SDL2 的编辑键不发 text-input）。以前这几处绑的是
;;; 字符手势 `(#\Escape)`，永远匹配不上，所以按 Escape 报 `ESCAPE is not bound`。这里用真键盘
;;; 事件的形状再查一遍。
(let ((event (make-instance 'eikonal.clim:key-press-event
                            :sheet nil :x 0 :y 0
                            :key-name :escape :key-character nil
                            :modifier-state 0))
      (failures 0))
  (flet ((check-event (table name expected)
           (let* ((tbl (eikonal.clim:find-command-table table))
                  (item (ignore-errors (eikonal.clim:find-keystroke-item
                                        event tbl :errorp nil)))
                  (got (and item
                            (eq (eikonal.clim:command-menu-item-type item) :command)
                            (first (eikonal.clim:command-menu-item-value item)))))
             (if (eq got expected)
                 (format t "~&@@@ 通过 ~a~%" name)
                 (progn
                   (incf failures)
                   (format t "~&@@@ 失败 ~a：得到 ~s，期望 ~s~%" name got expected))))))
    (check-event 'eikonal.editor.base::chat-input-table
                 "真键盘 :ESCAPE 匹配输入框"
                 'eikonal.editor.base::com-focus-escape)
    (check-event 'eikonal.editor.base:fundamental-table
                 "真键盘 :ESCAPE 匹配纯文本区"
                 'eikonal.editor.base::com-focus-escape)
    (check-event 'eikonal.editor.base::main-document-surface-table
                 "真键盘 :ESCAPE 匹配编辑面板（焦点分派）"
                 'eikonal.editor.base::com-focus-escape)
    (check-event 'eikonal.editor.base::main-line-view-table
                 "真键盘 :ESCAPE 匹配 line view（焦点分派）"
                 'eikonal.editor.base::com-focus-escape)
    (check-event 'eikonal.editor.base::document-surface-table
                 "真键盘 :ESCAPE 匹配独立 document surface（焦点分派）"
                 'eikonal.editor.base::com-focus-escape)
    (check-event 'eikonal.editor.base::chats-table
                 "真键盘 :ESCAPE 匹配对话清单（焦点分派）"
                 'eikonal.editor.base::com-focus-escape))
  (incf *failures* failures)
  (format t "~&@@@ 失败数 = ~d~%" failures))

;;; PageUp/PageDown：真键盘事件是键名 :PAGE-UP / :PAGE-DOWN、没有字符（SDL2 的编辑键
;;; 不发 text-input）。命令表以前只绑了 CLIM II 的 :PRIOR / :NEXT，所以真按翻页键会掉到
;;; UNBOUND-GESTURE-SEQUENCE。这里用真事件的形状查纯文本 motion-table、document
;;; surface、主编辑区的三层继承，以及独立 document 窗口。
(let ((failures 0))
  (labels ((find-item-inherited (event table depth)
             ;; FIND-KEYSTROKE-ITEM 只看这张表自己；命令分派会走 :INHERIT-FROM，所以
             ;; 这里照做，否则「主编辑区」这种三层继承的表永远查不到。
             (let ((tbl (eikonal.clim:find-command-table table :errorp nil)))
               (when (and tbl (< depth 8))
                 (or (ignore-errors
                       (eikonal.clim:find-keystroke-item event tbl :errorp nil))
                     (loop for parent in (ignore-errors
                                           (eikonal.clim:command-table-inherit-from
                                            tbl))
                           thereis (find-item-inherited event parent
                                                        (1+ depth))))))))
    (flet ((check-page (table name key-name expected)
             (let* ((event (make-instance 'eikonal.clim:key-press-event
                                          :sheet nil :x 0 :y 0
                                          :key-name key-name :key-character nil
                                          :modifier-state 0))
                    (item (find-item-inherited event table 0))
                    (got (and item
                              (eq (eikonal.clim:command-menu-item-type item)
                                  :command)
                              (first (eikonal.clim:command-menu-item-value
                                      item)))))
               (if (eq got expected)
                   (format t "~&@@@ 通过 ~a~%" name)
                   (progn
                     (incf failures)
                     (format t "~&@@@ 失败 ~a：得到 ~s，期望 ~s~%"
                             name got expected))))))
      (check-page 'eikonal.editor.base::motion-table
                  "纯文本 PageDown" :page-down
                  'eikonal.editor.base::com-scroll-page-down)
      (check-page 'eikonal.editor.base::motion-table
                  "纯文本 PageUp" :page-up
                  'eikonal.editor.base::com-scroll-page-up)
      (check-page 'eikonal.editor.base::document-surface-table
                  "document surface PageDown" :page-down
                  'eikonal.editor.base::com-document-surface-page-down)
      (check-page 'eikonal.editor.base::document-surface-table
                  "document surface PageUp" :page-up
                  'eikonal.editor.base::com-document-surface-page-up)
      (check-page 'eikonal.editor.base::document-surface-table
                  "document surface 的 CLIM 名 :NEXT 仍在" :next
                  'eikonal.editor.base::com-document-surface-page-down)
      (check-page 'eikonal.editor.base::document-surface-table
                  "document surface 的 CLIM 名 :PRIOR 仍在" :prior
                  'eikonal.editor.base::com-document-surface-page-up)
      (check-page 'eikonal.editor.base::text-editing-table
                  "text-editing-table 继承 PageDown" :page-down
                  'eikonal.editor.base::com-document-surface-page-down)
      (check-page 'eikonal.editor.base::document-editor
                  "主编辑区 PageDown" :page-down
                  'eikonal.editor.base::com-document-surface-page-down)
      (check-page 'eikonal.editor.base::document-editor
                  "主编辑区 PageUp" :page-up
                  'eikonal.editor.base::com-document-surface-page-up)
      (check-page 'eikonal.editor.base::main-document-surface-table
                  "主编辑面 PageDown（三层继承）" :page-down
                  'eikonal.editor.base::com-document-surface-page-down)
      (check-page 'eikonal.editor.base::main-document-surface-table
                  "主编辑面 PageUp（三层继承）" :page-up
                  'eikonal.editor.base::com-document-surface-page-up)
      (check-page 'eikonal.editor.base::document-window
                  "document 窗口 PageDown" :page-down
                  'eikonal.editor.base::com-document-window-scroll-page-down)
      (check-page 'eikonal.editor.base::document-window
                  "document 窗口 PageUp" :page-up
                  'eikonal.editor.base::com-document-window-scroll-page-up)))
  (incf *failures* failures)
  (format t "~&@@@ 失败数 = ~d~%" failures))

;;; C-g 在查命令表之前就被 *ABORT-GESTURES* 吃掉，所以「C-g 取消选区」挂的是 abort 钩子，
;;; 不是键绑定。盯住这个钩子还在。
;; 以前这条只打印「失败」、不 `incf *failures*`：钩子被摘掉时审计输出里明明写着
;; 失败，退出码却是 0（Q1-A1 盘点抓到的 4 处之一）。现在它真的计数。
(let ((hooked-p (member 'eikonal.editor.base::cancel-selection
                        eikonal.esclados.command-processor:*abort-hooks*)))
  (unless hooked-p (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] C-g 取消选区挂在 abort 钩子上~%" hooked-p))

;;; 面板（chat-surface-table）继承 document-surface-table 的常用移动键。
(let ((failures 0))
  (flet ((check-chat (name keystroke expected)
           (let ((got (keystroke-command-name
                       'eikonal.editor.base::chat-surface-table keystroke)))
             (if (eq got expected)
                 (format t "~&@@@ 通过 ~a~%" name)
                 (progn
                   (incf failures)
                   (format t "~&@@@ 失败 ~a：得到 ~s，期望 ~s~%" name got expected))))))
    (check-chat "面板 C-a 行首" '(#\a :control)
                'eikonal.editor.base::com-document-surface-line-start)
    (check-chat "面板 C-e 行尾" '(#\e :control)
                'eikonal.editor.base::com-document-surface-line-end)
    (check-chat "面板 C-左 逐词" '(:left :control)
                'eikonal.editor.base::com-motion-word-backward)
    (check-chat "面板 C-右 逐词" '(:right :control)
                'eikonal.editor.base::com-motion-word-forward)
    (check-chat "面板 C-上 逐段" '(:up :control)
                'eikonal.editor.base::com-document-surface-backward-paragraph)
    (check-chat "面板 C-下 逐段" '(:down :control)
                'eikonal.editor.base::com-document-surface-forward-paragraph)
    (check-chat "面板 C-SPC 已移除" '(:space :control) nil))
  (incf *failures* failures)
  (format t "~&@@@ 失败数 = ~d~%" failures))

;;; C-g 在查命令表之前就被 *ABORT-GESTURES* 吃掉，所以「C-g 取消选区」挂的是 abort 钩子，
;;; 不是键绑定。盯住这个钩子还在。
;; 以前这条只打印「失败」、不 `incf *failures*`：钩子被摘掉时审计输出里明明写着
;; 失败，退出码却是 0（Q1-A1 盘点抓到的 4 处之一）。现在它真的计数。
(let ((hooked-p (member 'eikonal.editor.base::cancel-selection
                        eikonal.esclados.command-processor:*abort-hooks*)))
  (unless hooked-p (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] C-g 取消选区挂在 abort 钩子上~%" hooked-p))

;;; 没人绑过的字符走 COMMAND-FOR-UNBOUND-GESTURES（见 chat.lisp）。真键盘上**按住 Shift
;;; 打出来的字符是一条带字符的事件对象**（Shift 位还在；后端按当时修饰键态构造 textinput
;;; 事件），中文全角括号 `（` / `）` 就是这么来的。回调只认裸 `CHARACTERP` 的话会落空、
;;; 报成「NIL is not bound」（事件没有键名，GESTURE-NAME 打出来就是 NIL）。这里把两种
;;; 形状都钉住。
(let ((failures 0)
      ;; 这个假 frame 没有 main surface；未绑定字符按新路由落到聊天输入框。
      (insert-command 'eikonal.editor.base::com-document-editor-insert))
  (flet ((unbound-command (gestures)
           ;; ALLOCATE-INSTANCE 不跑 initform；`command-for-unbound-gestures`
           ;; 会读焦点对象，这里先把唯一的焦点槽置成 NIL（审计只测手势分派，
           ;; 不测 frame 初始化）。CH1-A 之后不再有 CHAT-INPUT-ACTIVE /
           ;; CHAT-TRANSCRIPT-ACTIVE 两个槽。
           (let ((frame (allocate-instance
                         (find-class 'eikonal.editor.base::eikonal))))
             (setf (eikonal.editor.base::frame-chat-focus frame) nil)
             (eikonal.esclados.command-processor:command-for-unbound-gestures
              frame gestures)))
         (check (name got expected)
           (if (equal got expected)
               (format t "~&@@@ 通过 ~a~%" name)
               (progn
                 (incf failures)
                 (format t "~&@@@ 失败 ~a：得到 ~s，期望 ~s~%" name got expected)))))
    (let ((shifted-paren
            (make-instance 'eikonal.clim:key-press-event
                           :sheet nil :x 0 :y 0
                           :modifier-state eikonal.clim:+shift-key+
                           :key-character #\（)))
      (check "按住 Shift 交出来的全角括号（事件对象）插得进去"
             (unbound-command (list shifted-paren))
             (list insert-command #\（))
      (check "读行那条路从事件里也取得到全角括号"
             (eikonal.editor.base::gesture-char-or-key-name shifted-paren)
             #\（))
    (flet ((key-event (char modifiers)
             (make-instance 'eikonal.clim:key-press-event
                            :sheet nil :x 0 :y 0
                            :modifier-state modifiers
                            :key-name (intern (string-upcase (string char)) :keyword)
                            :key-character char)))
      (dolist (spec (list (list "C-f" #\f eikonal.clim.internals::+control-key+)
                          (list "C-b" #\b eikonal.clim.internals::+control-key+)
                          (list "C-n" #\n eikonal.clim.internals::+control-key+)
                          (list "C-p" #\p eikonal.clim.internals::+control-key+)
                          (list "M-f" #\f eikonal.clim.internals::+meta-key+)
                          (list "M-b" #\b eikonal.clim.internals::+meta-key+)
                          (list "M-{" #\{ eikonal.clim.internals::+meta-key+)
                          (list "M-}" #\} eikonal.clim.internals::+meta-key+)
                          (list "C-SPC" #\space eikonal.clim.internals::+control-key+)))
        (destructuring-bind (name char modifier) spec
          (let ((event (key-event char modifier)))
            (check (format nil "~a 没有被当成裸字符插入" name)
                   (null (unbound-command (list event)))
                   t)
            (when (string= name "C-f")
              (check "C-f 的显示名是小写 C-f"
                     (string= "C-f"
                              (eikonal.esclados.utils:gesture-name event))
                     t)))))
      (check "C-x f 未绑定时不插入 f"
             (null (unbound-command
                    (list (key-event #\x eikonal.clim.internals::+control-key+)
                          (key-event #\f 0))))
             t))
    (check "裸字符手势照旧插得进去"
           (unbound-command (list #\中))
           (list insert-command #\中))
    (let ((key-only
            (make-instance 'eikonal.clim:key-press-event
                           :sheet nil :x 0 :y 0
                           :key-name :kp-enter)))
      (check "只有键名、没有字符的手势不插东西"
             (unbound-command (list key-only))
             nil)))
  (incf *failures* failures)
  (format t "~&@@@ 失败数 = ~d~%" failures))

;;; C-g 在查命令表之前就被 *ABORT-GESTURES* 吃掉，所以「C-g 取消选区」挂的是 abort 钩子，
;;; 不是键绑定。盯住这个钩子还在。
;; 以前这条只打印「失败」、不 `incf *failures*`：钩子被摘掉时审计输出里明明写着
;; 失败，退出码却是 0（Q1-A1 盘点抓到的 4 处之一）。现在它真的计数。
(let ((hooked-p (member 'eikonal.editor.base::cancel-selection
                        eikonal.esclados.command-processor:*abort-hooks*)))
  (unless hooked-p (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] C-g 取消选区挂在 abort 钩子上~%" hooked-p))

;;; 面板（chat-surface-table）继承 document-surface-table 的常用移动键。
(let ((failures 0))
  (flet ((check-chat (name keystroke expected)
           (let ((got (keystroke-command-name
                       'eikonal.editor.base::chat-surface-table keystroke)))
             (if (eq got expected)
                 (format t "~&@@@ 通过 ~a~%" name)
                 (progn
                   (incf failures)
                   (format t "~&@@@ 失败 ~a：得到 ~s，期望 ~s~%" name got expected))))))
    (check-chat "面板 C-a 行首" '(#\a :control)
                'eikonal.editor.base::com-document-surface-line-start)
    (check-chat "面板 C-e 行尾" '(#\e :control)
                'eikonal.editor.base::com-document-surface-line-end)
    (check-chat "面板 C-左 逐词" '(:left :control)
                'eikonal.editor.base::com-motion-word-backward)
    (check-chat "面板 C-右 逐词" '(:right :control)
                'eikonal.editor.base::com-motion-word-forward)
    (check-chat "面板 C-上 逐段" '(:up :control)
                'eikonal.editor.base::com-document-surface-backward-paragraph)
    (check-chat "面板 C-下 逐段" '(:down :control)
                'eikonal.editor.base::com-document-surface-forward-paragraph)
    (check-chat "面板 C-SPC 已移除" '(:space :control) nil))
  (incf *failures* failures)
  (format t "~&@@@ 失败数 = ~d~%" failures))

;;; C-g 在查命令表之前就被 *ABORT-GESTURES* 吃掉，所以「C-g 取消选区」挂的是 abort 钩子，
;;; 不是键绑定。盯住这个钩子还在。
;; 以前这条只打印「失败」、不 `incf *failures*`：钩子被摘掉时审计输出里明明写着
;; 失败，退出码却是 0（Q1-A1 盘点抓到的 4 处之一）。现在它真的计数。
(let ((hooked-p (member 'eikonal.editor.base::cancel-selection
                        eikonal.esclados.command-processor:*abort-hooks*)))
  (unless hooked-p (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] C-g 取消选区挂在 abort 钩子上~%" hooked-p))


;;; 键盘宏：C-x ( / C-x ) / C-x C-k。C-x e 已被「开关编辑区」占用，所以重放用
;;; C-x C-k；命令本身在 ESCLADOS 的 KEYBOARD-MACRO-TABLE 里，这里只验全局入口。
(defun lookup-key-item (table gesture)
  (let ((found nil))
    (eikonal.clim:map-over-command-table-keystrokes
     (lambda (menu-name keystroke item)
       (declare (ignore menu-name))
       (when (equal keystroke gesture)
         (setf found item)))
     (eikonal.clim:find-command-table table))
    found))

(defun sequence-command (table gestures)
  (let ((current table))
    (loop for gesture in gestures
          for item = (lookup-key-item current gesture)
          do (cond ((null item) (return nil))
                   ((eq (eikonal.clim:command-menu-item-type item) :menu)
                    (setf current (eikonal.clim:command-menu-item-value item)))
                   (t (return (and (eq (eikonal.clim:command-menu-item-type item)
                                       :command)
                                   (first (eikonal.clim:command-menu-item-value
                                           item)))))))))

(let ((failures 0))
  (flet ((check-sequence (name gestures expected)
           (let ((got (sequence-command 'eikonal.editor.base::global-table
                                        gestures)))
             (if (eq got expected)
                 (format t "~&@@@ 通过 ~a~%" name)
                 (progn
                   (incf failures)
                   (format t "~&@@@ 失败 ~a：得到 ~s，期望 ~s~%" name got expected))))))
    (check-sequence "C-x ( 开始键盘宏"
                    (list (list #\x :control) #\()
                    'eikonal.esclados.keyboard-macros:com-start-kbd-macro)
    (check-sequence "C-x ) 结束键盘宏"
                    (list (list #\x :control) #\))
                    'eikonal.esclados.keyboard-macros:com-end-kbd-macro)
    (check-sequence "C-x C-k 重放键盘宏"
                    (list (list #\x :control) (list #\k :control))
                    'eikonal.esclados.keyboard-macros:com-call-last-kbd-macro)
    (check-sequence "C-M-y 从系统剪贴板粘贴"
                    (list (list #\y :control :meta))
                    'eikonal.editor.base::com-paste-clipboard)
    (incf *failures* failures)
    (format t "~&@@@ 失败数 = ~d~%" failures)))

(format t "~&@@@ DONE~%")
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
