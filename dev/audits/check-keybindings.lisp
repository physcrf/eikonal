;;; 审计 2：把 global-table / motion-table 的实际按键绑定打出来。
;;;   sbcl --non-interactive --load check-keybindings.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;; 必须在 eikonal.clim 加载之后：audit-tools 读取期就要 eikonal.clim 这个包存在。
(load (merge-pathnames "audit-tools.lisp" *load-truename*))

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
(defun keystroke-command-name (table keystroke)
  "在命令表 TABLE（含继承）里找 KEYSTROKE 绑的命令名；没有给 NIL。"
  (let ((found nil))
    (eikonal.clim:map-over-command-table-keystrokes
     (lambda (menu-name keystroke* item)
       (declare (ignore menu-name))
       (when (equal keystroke keystroke*)
         (setf found (and (eq (eikonal.clim:command-menu-item-type item) :command)
                          (first (eikonal.clim:command-menu-item-value item))))))
     (eikonal.clim:find-command-table table))
    found))

(let ((failures 0))
  (flet ((check-arrow (name keystroke expected)
           (let ((got (keystroke-command-name 'eikonal.editor.base::motion-table keystroke)))
             (if (eq got expected)
                 (format t "~&@@@ 通过 ~a~%" name)
                 (progn
                   (incf failures)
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
    (check-arrow "C-左 逐词" '(:left :control)
                 'eikonal.editor.base::com-backward-word)
    (check-arrow "C-右 逐词" '(:right :control)
                 'eikonal.editor.base::com-forward-word)
    (check-arrow "C-上 逐段" '(:up :control)
                 'eikonal.editor.base::com-backward-paragraph)
    (check-arrow "C-下 逐段" '(:down :control)
                 'eikonal.editor.base::com-forward-paragraph)
    (check-arrow "C-a 行首" '(#\a :control)
                 'eikonal.editor.base::com-beginning-of-line)
    (check-arrow "C-e 行尾" '(#\e :control)
                 'eikonal.editor.base::com-end-of-line))
  (format t "~&@@@ 失败数 = ~d~%" failures))

;;; C-g 在查命令表之前就被 *ABORT-GESTURES* 吃掉，所以「C-g 取消选区」挂的是 abort 钩子，
;;; 不是键绑定。盯住这个钩子还在。
(format t "~&@@@ ~a C-g 取消选区挂在 abort 钩子上~%"
        (if (member 'eikonal.editor.base::cancel-selection
                    eikonal.esclados.command-processor:*abort-hooks*)
            "通过"
            "失败"))

;;; 面板（chat-transcript-table）也补了同一套常用移动键。
(let ((failures 0))
  (flet ((check-chat (name keystroke expected)
           (let ((got (keystroke-command-name
                       'eikonal.editor.base::chat-transcript-table keystroke)))
             (if (eq got expected)
                 (format t "~&@@@ 通过 ~a~%" name)
                 (progn
                   (incf failures)
                   (format t "~&@@@ 失败 ~a：得到 ~s，期望 ~s~%" name got expected))))))
    (check-chat "面板 C-a 行首" '(#\a :control)
                'eikonal.editor.base::com-chat-transcript-line-start)
    (check-chat "面板 C-e 行尾" '(#\e :control)
                'eikonal.editor.base::com-chat-transcript-line-end)
    (check-chat "面板 C-左 逐词" '(:left :control)
                'eikonal.editor.base::com-chat-transcript-backward-word)
    (check-chat "面板 C-右 逐词" '(:right :control)
                'eikonal.editor.base::com-chat-transcript-forward-word)
    (check-chat "面板 C-上 逐段" '(:up :control)
                'eikonal.editor.base::com-chat-transcript-backward-paragraph)
    (check-chat "面板 C-下 逐段" '(:down :control)
                'eikonal.editor.base::com-chat-transcript-forward-paragraph))
  (format t "~&@@@ 失败数 = ~d~%" failures))

;;; C-g 在查命令表之前就被 *ABORT-GESTURES* 吃掉，所以「C-g 取消选区」挂的是 abort 钩子，
;;; 不是键绑定。盯住这个钩子还在。
(format t "~&@@@ ~a C-g 取消选区挂在 abort 钩子上~%"
        (if (member 'eikonal.editor.base::cancel-selection
                    eikonal.esclados.command-processor:*abort-hooks*)
            "通过"
            "失败"))

;;; 没人绑过的字符走 COMMAND-FOR-UNBOUND-GESTURES（见 chat.lisp）。真键盘上**按住 Shift
;;; 打出来的字符是一条带字符的事件对象**（Shift 位还在；后端按当时修饰键态构造 textinput
;;; 事件），中文全角括号 `（` / `）` 就是这么来的。回调只认裸 `CHARACTERP` 的话会落空、
;;; 报成「NIL is not bound」（事件没有键名，GESTURE-NAME 打出来就是 NIL）。这里把两种
;;; 形状都钉住。
(let ((failures 0)
      (insert-command 'eikonal.editor.base::com-insert-item))
  (flet ((unbound-command (gestures)
           ;; ALLOCATE-INSTANCE 不跑 initform；`command-for-unbound-gestures`
           ;; 会读 `chat-transcript-active`，这里先把它置成 NIL（审计只测
           ;; 手势分派，不测 frame 初始化）。
           (let ((frame (allocate-instance
                         (find-class 'eikonal.editor.base::eikonal))))
             (setf (slot-value frame
                               'eikonal.editor.base::chat-transcript-active)
                   nil)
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
  (format t "~&@@@ 失败数 = ~d~%" failures))

;;; C-g 在查命令表之前就被 *ABORT-GESTURES* 吃掉，所以「C-g 取消选区」挂的是 abort 钩子，
;;; 不是键绑定。盯住这个钩子还在。
(format t "~&@@@ ~a C-g 取消选区挂在 abort 钩子上~%"
        (if (member 'eikonal.editor.base::cancel-selection
                    eikonal.esclados.command-processor:*abort-hooks*)
            "通过"
            "失败"))

;;; 面板（chat-transcript-table）也补了同一套常用移动键。
(let ((failures 0))
  (flet ((check-chat (name keystroke expected)
           (let ((got (keystroke-command-name
                       'eikonal.editor.base::chat-transcript-table keystroke)))
             (if (eq got expected)
                 (format t "~&@@@ 通过 ~a~%" name)
                 (progn
                   (incf failures)
                   (format t "~&@@@ 失败 ~a：得到 ~s，期望 ~s~%" name got expected))))))
    (check-chat "面板 C-a 行首" '(#\a :control)
                'eikonal.editor.base::com-chat-transcript-line-start)
    (check-chat "面板 C-e 行尾" '(#\e :control)
                'eikonal.editor.base::com-chat-transcript-line-end)
    (check-chat "面板 C-左 逐词" '(:left :control)
                'eikonal.editor.base::com-chat-transcript-backward-word)
    (check-chat "面板 C-右 逐词" '(:right :control)
                'eikonal.editor.base::com-chat-transcript-forward-word)
    (check-chat "面板 C-上 逐段" '(:up :control)
                'eikonal.editor.base::com-chat-transcript-backward-paragraph)
    (check-chat "面板 C-下 逐段" '(:down :control)
                'eikonal.editor.base::com-chat-transcript-forward-paragraph))
  (format t "~&@@@ 失败数 = ~d~%" failures))

;;; C-g 在查命令表之前就被 *ABORT-GESTURES* 吃掉，所以「C-g 取消选区」挂的是 abort 钩子，
;;; 不是键绑定。盯住这个钩子还在。
(format t "~&@@@ ~a C-g 取消选区挂在 abort 钩子上~%"
        (if (member 'eikonal.editor.base::cancel-selection
                    eikonal.esclados.command-processor:*abort-hooks*)
            "通过"
            "失败"))

(format t "~&@@@ DONE~%")
(finish-output)
