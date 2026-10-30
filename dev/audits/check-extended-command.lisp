;;; 审计：M-x（扩展命令）走的是本树 READ-MINIBUFFER-LINE 那条路，不是 ESA 的 ACCEPT。
;;;   sbcl --non-interactive --load check-extended-command.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *failures* 0)

(let ((failures 0))
  (flet ((check (name got expected)
           (if (equal got expected)
               (format t "~&@@@ 通过 ~a~%" name)
               (progn
                 (incf failures)
                 (incf *failures*)
                 (format t "~&@@@ 失败 ~a：得到 ~s，期望 ~s~%" name got expected)))))
    ;; 1. M-x 绑的是本树的命令。ESA 那条 COM-EXTENDED-COMMAND 走 ACCEPT，在本树的
    ;;    迷你缓冲上内部报「The function COMMON-LISP:STREAM is undefined」——用户看到
    ;;    的那个 undefined 就是它。**按命令循环真正的走法查**：ESCLADOS 的
    ;;    FIND-GESTURES-WITH-INHERITANCE 逐级翻 command-table-inherit-from（这些表的
    ;;    inherit-keystrokes 都是 NIL，FIND-KEYSTROKE-ITEM 不会自己往上找），所以
    ;;    编辑区那张表（fundamental-table）与输入框那张表（chat-input-table）都要查，
    ;;    光查 global-table 会漏掉「继承顺序里被 ESA 抢了先」这种错。
    (let ((event (make-instance 'eikonal.clim:key-press-event
                                :sheet nil :x 0 :y 0 :key-name nil
                                :key-character #\x
                                :modifier-state
                                (eikonal.clim:make-modifier-state :meta))))
      (flet ((resolve (table)
               (let ((item
                       (eikonal.esclados.command-processor::find-gestures-with-inheritance
                        (list event) table)))
                 (and item
                      (first (eikonal.clim:command-menu-item-value item))))))
        (check "M-x 在 global-table 里解析到本树的命令"
               (resolve 'eikonal.editor.base::global-table)
               'eikonal.editor.base::execute-extended-command)
        (check "M-x 在编辑区的 fundamental-table 里解析到本树的命令"
               (resolve 'eikonal.editor.base:fundamental-table)
               'eikonal.editor.base::execute-extended-command)
        (check "M-x 在输入框的 chat-input-table 里解析到本树的命令"
               (resolve 'eikonal.editor.base::chat-input-table)
               'eikonal.editor.base::execute-extended-command)))

    ;; 2. 命令名从命令表来：显示名、有序、去重，M-x 自己也在里面。
    (let ((names (eikonal.editor.base::command-line-names-of-table
                  'eikonal.editor.base::global-table)))
      (check "命令名里有 Set mode"
             (and (member "Set mode" names :test #'string=) t) t)
      (check "命令名里有 Save buffer"
             (and (member "Save buffer" names :test #'string=) t) t)
      (check "命令名里有 M-x 自己"
             (and (member "Execute extended command (M-x)" names :test #'string=) t) t)
      (check "命令名里有 Start a new chat（M-x 里那条开新对话）"
             (and (member "Start a new chat" names :test #'string=) t) t)
      (check "命令名去重"
             (length names) (length (remove-duplicates names :test #'string=)))
      (check "命令名按字典序"
             (equal names (sort (copy-list names) #'string-lessp)) t))

    ;; 3. 按显示名找得到；照 Emacs 习惯敲符号名（save-buffer）也找得到。
    (check "按显示名找到 set-mode"
           (eikonal.editor.base::find-command-by-name
            "Set mode" 'eikonal.editor.base::global-table)
           'eikonal.editor.base::set-mode)
    (check "按符号名找到 save-buffer"
           (eikonal.editor.base::find-command-by-name
            "save-buffer" 'eikonal.editor.base::global-table)
           'eikonal.editor.base::save-buffer)
    (check "按符号名找到 new-chat（照 Emacs 习惯敲 new-chat）"
           (eikonal.editor.base::find-command-by-name
            "new-chat" 'eikonal.editor.base::global-table)
           'eikonal.editor.base::new-chat)
    (check "不认识的名字给 NIL"
           (eikonal.editor.base::find-command-by-name
            "no-such-command-xyz" 'eikonal.editor.base::global-table)
           nil)

    ;; 4. 必填参数从 CLIM 的解析表来：Set mode 一个、Save buffer 没有。
    (check "set-mode 有一个必填参数"
           (length (eikonal.editor.base::command-required-args
                    'eikonal.editor.base::set-mode))
           1)
    (check "save-buffer 没有必填参数"
           (eikonal.editor.base::command-required-args
            'eikonal.editor.base::save-buffer)
           nil)
    (check "new-chat 没有必填参数（M-x 选了名字就直接执行）"
           (eikonal.editor.base::command-required-args
            'eikonal.editor.base::new-chat)
           nil)

    ;; 5. 参数解析：mode 走 FIND-MODE、member/or/integer/string 各按各的读法。
    (check "mode 参数按名字解析"
           (eikonal.editor.base::parse-command-argument
            'eikonal.editor.base::mode "chat-input-mode" nil)
           eikonal.editor.base::chat-input-mode)
    (check "(member ...) 按名字解析（larger）"
           (eikonal.editor.base::parse-command-argument
            '(or integer (member :smaller :larger :normal)) "larger" nil)
           :larger)
    (check "or 里的 integer（3）"
           (eikonal.editor.base::parse-command-argument
            '(or integer (member :smaller :larger :normal)) "3" nil)
           3)
    (check "string 原样"
           (eikonal.editor.base::parse-command-argument 'string "hi there" nil)
           "hi there")
    (check "空输入用默认值"
           (eikonal.editor.base::parse-command-argument 'string "" "fallback")
           "fallback")

    ;; 6. 补全候选：mode 的名字、member 的小写拼写。
    (check "mode 的补全里有 chat-input-mode"
           (and (member "chat-input-mode"
                        (eikonal.editor.base::command-argument-completions
                         'eikonal.editor.base::mode)
                        :test #'string=)
                t)
           t)
    (check "member 的补全是小写"
           (eikonal.editor.base::command-argument-completions
            '(member :smaller :larger :normal))
           '("smaller" "larger" "normal")))

  (format t "~&@@@ 失败数 = ~d~%" failures))

(format t "~&@@@ DONE~%")
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
