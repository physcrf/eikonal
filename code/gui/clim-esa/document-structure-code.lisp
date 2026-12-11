;;; 代码语言/link（GB1：从 DOCUMENT-STRUCTURE-ACTIONS.LISP 拆出）。
(cl:in-package #:eikonal.editor.surface)

(defun code-block-with-language (block language)
  "克隆代码块 BLOCK，把语言设成 LANGUAGE（空串表示清除）。"
  (let* ((attributes (doc:node-attributes block))
         (language (string-trim '(#\Space #\Tab #\Return #\Newline) (or language "")))
         (attributes (eikonal.editor.surface:mark-block-attributes-edited
                      (if (zerop (length language))
                          (eikonal.editor.surface:plist-without-key
                           (eikonal.editor.surface:plist-without-key attributes :language) :code-language)
                          (eikonal.editor.surface:plist-set-key
                           (eikonal.editor.surface:plist-set-key attributes :language language)
                           :code-language language)))))
    (eikonal.editor.surface:block-with-attributes block attributes)))

(defun change-code-block-language (block language)
  (multiple-value-bind (frame pane session) (eikonal.editor.surface:structure-edit-target)
    (declare (ignore frame))
    (let* ((document (base:session-document session))
           (index (eikonal.editor.surface:top-level-block-index document block)))
      (unless index
        (error "这个代码块不在文档顶层；先选父块。"))
      (let* ((old (getf (doc:node-attributes block) :language))
             (new-block (code-block-with-language block language))
             (new (getf (doc:node-attributes new-block) :language)))
        (eikonal.editor.surface:replace-top-level-block document index new-block session)
        (eikonal.editor.surface:refresh-after-structure-edit pane)
        (display-message "代码语言 ~a → ~a。"
                              (or old "（无）") (or new "（无）"))
        new-block))))

(define-user-command (code-set-language :name "Set code block language"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((block 'code-block :prompt "单击一个代码块")
     (language 'string :prompt "语言（空串清除）"))
  "设置代码块语言；空串表示清除。"
  (change-code-block-language block language))

(define-user-command (code-clear-language :name "Clear code block language"
                       :command-table global-table
                       :safety :write :approval :never :undo-group t
                       :agent-callable :yes)
    ((block 'code-block :prompt "单击一个代码块"))
  "清除代码块语言。"
  (change-code-block-language block ""))

;;; ---------------------------------------------------------------------------
;;; link-open
;;; ---------------------------------------------------------------------------

(defun link-target-of-node (node)
  "文本 run 的 :LINK 或行内对象的链接目标；不是链接给 NIL。"
  (case (doc:node-kind node)
    (:text (getf (doc:node-attributes node) :link))
    (:inline-object
     (let ((object (doc:node-object node)))
       (or (doc:document-object-link-target object)
           (and (eq :link (doc:document-object-kind object))
                object))))
    (t nil)))

(define-user-command (link-open :name "Open link"
                       :command-table global-table
                       :safety :read :approval :never :agent-callable :yes)
    ((link 'link :prompt "单击一个链接"))
  "打开（或复制）链接目标。"
  (let ((target (link-target-of-node link)))
    (unless target
      (error "这个节点没有链接目标。"))
    (open-link target)
    (display-message "链接：~a" target)))

;;; 右键一个链接 → link-open；与 M-x 同一条命令。
(eikonal.clim:define-presentation-to-command-translator
    document-link->link-open
    (eikonal.presentation.types:link link-open global-table
     :gesture :menu :priority 1)
    (handle)
  "右键一个链接：打开它。"
  (list (presentation-argument-value handle 'link)))

;;; ---------------------------------------------------------------------------
;;; 键位：光标所在块上工作
;;; ---------------------------------------------------------------------------

(define-internal-command (com-structure-left
                          :name "Structure left (promote/outdent)"
                          :command-table document-surface-table)
    ()
  "M-{：标题升一级；列表项缩出一级；其他块报消息。"
  (let ((block (eikonal.editor.surface:block-at-caret)))
    (cond ((null block) (display-message "光标不在结构块里。"))
          ((eq (doc:node-block-kind block) :heading)
           (heading-promote block))
          ((eq (doc:node-block-kind block) :list-item)
           (list-outdent block))
          (t (display-message "这个块没有「左」动作。")))))

(define-internal-command (com-structure-right
                          :name "Structure right (demote/indent)"
                          :command-table document-surface-table)
    ()
  "M-}：标题降一级；列表项缩进一级；其他块报消息。"
  (let ((block (eikonal.editor.surface:block-at-caret)))
    (cond ((null block) (display-message "光标不在结构块里。"))
          ((eq (doc:node-block-kind block) :heading)
           (heading-demote block))
          ((eq (doc:node-block-kind block) :list-item)
           (list-indent block))
          (t (display-message "这个块没有「右」动作。")))))

(define-internal-command (com-structure-move-up
                          :name "Move block up at point"
                          :command-table document-surface-table)
    ()
  (let ((block (eikonal.editor.surface:block-at-caret)))
    (if block (block-move-up block) (display-message "光标不在块里。"))))

(define-internal-command (com-structure-move-down
                          :name "Move block down at point"
                          :command-table document-surface-table)
    ()
  (let ((block (eikonal.editor.surface:block-at-caret)))
    (if block (block-move-down block) (display-message "光标不在块里。"))))

;;; 键位（2026-12-10 定）：**四个 M-方向键全部归窗口焦点导航**（见
;;; CHAT-COMMANDS-FOCUS.LISP；用户 2026-12-10：「M-方向键都绑定成窗口之间移动，
;;; 升级降级用 M-{ }」）。结构命令以前占着 M-<left>/M-<right>/M-<up>/M-<down>，和
;;; 焦点导航同一个键两套意思，于是按左换窗口、按右降标题。
;;; 层级/缩进只用 M-{ / M-}（括号本身就表示嵌套深浅）；块上移/下移退到 C-M-上下
;;; （纯 M-上下 已经归焦点导航，功能不能丢，也不能再抢回来）。
(bind-key 'document-surface-table '((#\{ :meta)) 'com-structure-left)
(bind-key 'document-surface-table '((#\} :meta)) 'com-structure-right)
(bind-key 'document-surface-table '((:up :control :meta)) 'com-structure-move-up)
(bind-key 'document-surface-table '((:down :control :meta)) 'com-structure-move-down)
