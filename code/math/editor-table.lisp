;;;; 数学编辑上下文的命令表：公式获得焦点时，按键先查这张表。
;;;;
;;;; 以前 math 的键全绑在 GLOBAL-TABLE 上：公式外按 Tab 也会解析到“空槽跳转”，
;;;; 命令体再自己判断有没有公式；eikon 包又靠加载顺序覆盖同一批键。现在焦点在
;;;; 公式里时由 SESSION-COMMAND-TABLE-OVERRIDE 返回这张表，它继承 DOCUMENT-EDITOR
;;;; （字符插入、退格、移动等文档键照旧），只叠上公式自己的键；没有公式焦点时
;;;; 不返回，GLOBAL-TABLE 除 `C-c C-e`（公式外也要能进入结构编辑）外不再被 math 污染。
;;;;
;;;; 表是惰性创建的：math 可以在 eikonal.editor 之前加载（独立包测试），那时
;;;; DOCUMENT-EDITOR 表还不存在，先回落 GLOBAL-TABLE；真正进公式时 editor 一定
;;;; 已经在。

(in-package #:eikonal.math)

(defparameter +formula-key-bindings+
  '((formula-structure-enter      ((#\c :control) (#\e :control)))
    (formula-structure-exit       ((#\c :control) (#\q :control)))
    (formula-structure-next       ((#\c :control) (#\n :control)))
    (formula-structure-previous   ((#\c :control) (#\p :control)))
    (formula-structure-parent     ((#\c :control) (#\u :control)))
    (formula-structure-first      ((#\c :control) (#\f :control)))
    (formula-structure-last       ((#\c :control) (#\l :control)))
    (formula-structure-replace    ((#\c :control) (#\r :control)))
    (formula-structure-insert     ((#\c :control) (#\i :control)))
    (formula-structure-delete     ((#\c :control) (#\k :control)))
    (formula-structure-fraction   ((#\c :control) (#\/ :control)))
    (formula-structure-superscript ((#\c :control) (#\^ :control)))
    (formula-structure-subscript  ((#\c :control) (#\_ :control)))
    (formula-structure-sqrt       ((#\c :control) (#\s :control)))
    (formula-structure-type       ((#\c :control) (#\t :control)))
    (formula-next-empty-slot      ((#\Tab)))
    (formula-previous-empty-slot  ((#\Tab :shift)))
    (formula-exit                 ((#\c :control) (#\] :control)))
    (formula-complete-symbol      ((#\c :control) (#\\ :control)))
    (formula-insert-template      ((#\c :control) (#\; :control)))
    (formula-insert-symbol        ((#\c :control) (#\' :control)))
    (formula-choose-symbol        ((#\c :control) (#\| :control)))
    (formula-choose-template      ((#\c :control) (#\} :control)))
    (formula-mark-subexpression   ((#\c :control) (#\@ :control)))
    (formula-select-parent        ((#\c :control) (#\A :control)))
    (formula-add-selection        ((#\c :control) (#\+ :control)))
    (formula-copy-subexpression   ((#\c :control) (#\a :control)))
    (formula-cut-subexpression    ((#\c :control) (#\x :control)))
    (formula-paste-subexpression  ((#\c :control) (#\v :control)))
    ;; 标准 copy/cut 键在公式里也走结构剪贴板：有选区按选区，没有就当前格。
    (formula-copy-subexpression   ((#\w :meta)))
    (formula-cut-subexpression    ((#\w :control)))
    (formula-paste-subexpression  ((#\y :control)))
    (formula-fraction             ((#\f :meta)))
    (formula-negate               ((#\n :meta)))
    (formula-forward-delete       ((:delete)))
    (formula-above                ((#\a :meta)))
    (formula-below                ((#\b :meta)))
    (formula-table                ((#\t :meta)))
    (formula-square-root          ((#\s :meta))))
  "Command -> gesture list for the formula-editing command table.

Kept as data so the table can be (re)built lazily and so an audit can assert that
only C-c C-e leaks into GLOBAL-TABLE (it must work outside a formula); Tab and the
rest do not.")

(defvar *formula-editor-table* nil
  "The command table used while a formula has the editing focus.")

(defun formula-editor-command-table ()
  "The command table for formula editing: DOCUMENT-EDITOR plus math keys.

Created on first use so the parent table can be looked up after the editor core
is loaded.  The table is a singleton: command-table identity is what the focus
target compares and what key lookup caches."
  (or *formula-editor-table*
      ; swallow-ok: 公式命令表的父表/session view 查询回落；表格仍会建立
      (let* ((parent (or (ignore-errors (api:document-editor-command-table))
                         'api:global-table))
             (table (or (eikonal.clim:find-command-table 'formula-editor-table
                                                          :errorp nil)
                        (eikonal.clim:make-command-table
                         'formula-editor-table
                         :inherit-from (list parent)
                         :errorp nil))))
        ;; A table created before the editor core loaded may inherit only
        ;; GLOBAL-TABLE; refresh the parent now that the real one is known.
        (unless (member parent (eikonal.clim:command-table-inherit-from table)
                        :test #'eq)
          (setf (eikonal.clim:command-table-inherit-from table) (list parent)))
        (dolist (entry +formula-key-bindings+)
          (api:bind-key table (second entry) (first entry)))
        ;; 数学模式继承的 DOCUMENT-EDITOR 表里 M-left 是一个前缀项，落到块结构
        ;; 命令上会报「光标不在结构块里」。公式表直接覆盖成窗口焦点命令：从公式里
        ;; M-left 回聊天面板（用户 2026-11-24）。
        ;; GP1.1 之后这条命令住在 EIKONAL.EDITOR.CHAT（再早是 BASE）。只查 BASE
        ;; 会拿到 NIL，M-left 就落回继承表里的块结构命令，在公式里报「光标不在
        ;; 结构块里」。按新家到旧家依次找，数学表不写死某一个包。
        (let ((focus-left (or (find-symbol "COM-WINDOW-FOCUS-LEFT"
                                           "EIKONAL.EDITOR.CHAT")
                              (find-symbol "COM-WINDOW-FOCUS-LEFT"
                                           "EIKONAL.EDITOR.SURFACE")
                              (find-symbol "COM-WINDOW-FOCUS-LEFT"
                                           "EIKONAL.EDITOR.BASE"))))
          (when (and focus-left (fboundp focus-left))
            (api:bind-key table '(:left :meta) focus-left)))
        ;; C-c C-e stays a document-level EDIT-OBJECT key (bound by eikonal.eikon
        ;; core); the formula table already binds it to FORMULA-STRUCTURE-ENTER
        ;; while the formula has focus, so no global override belongs here.
        (setf *formula-editor-table* table))))

(defmethod api:session-command-table-override ((session api:document-session))
  "While this session's view has an active formula edit, use the math table.

Read-only: asking which table applies must not create an edit state.  A state
whose formula was deleted resolves to NIL and stops overriding, so the next key
falls back to ordinary document editing."
  (let* ((document (api:session-document session))
         ; swallow-ok: 公式命令表的父表/session view 查询回落；表格仍会建立
         (view-state (ignore-errors (api:session-view-state session)))
         (state (and view-state (formula-edit-state-of view-state))))
    (when (and state
               ;; Resolve against THIS session's document explicitly.  The old
               ;; version bound *FORMULA-EDIT-DOCUMENT* to stop
               ;; CURRENT-DOCUMENT-SESSION -> focus target -> this override
               ;; from recursing; passing DOCUMENT keeps the same guarantee
               ;; without a dynamic binding.
               (formula-edit-state-formula state document)
               ;; A state can survive after the document caret left the formula;
               ;; in that case the ordinary document table must apply again.
               (formula-edit-state-caret-on-formula-p state))
      (formula-editor-command-table))))

;;; RD8.2：以下命令自己已经把改动落到文档面（行带/对象局部重画），不要再让
;;; EXECUTE-FRAME-COMMAND 在命令边界整帧 REDISPLAY-FRAME-PANES 一遍。只列真正
;;; 调用 FORMULA-REFRESH-CURRENT-SURFACE / FORMULA-REFRESH-AFTER-VARIANT /
;;; STRUCTURE-REFRESH*(或 FORMULA-EDITOR-EXIT 的对象局部收尾) 的入口；页面级
;;; 命令（编号/重排/断行开关、选区、复制）仍走原来的整面刷新。
(defparameter +formula-self-refreshing-commands+
  '(formula-structure-enter
    formula-structure-exit
    formula-structure-parent
    formula-structure-next
    formula-structure-previous
    formula-structure-first
    formula-structure-last
    formula-structure-replace
    formula-structure-insert
    formula-structure-delete
    formula-structure-type
    formula-structure-fraction
    formula-structure-superscript
    formula-structure-subscript
    formula-structure-sqrt
    formula-structure-insert-array-row-after
    formula-structure-delete-array-row
    formula-structure-insert-array-column-after
    formula-structure-delete-array-column
    com-formula-focus-at-pointer
    formula-next-empty-slot
    formula-previous-empty-slot
    formula-choose-symbol
    formula-choose-template
    formula-insert-symbol
    formula-cut-subexpression
    formula-paste-subexpression
    formula-insert-template
    formula-insert-matrix-wizard
    formula-template-palette
    formula-symbol-palette
    formula-complete-symbol
    formula-exit
    formula-wrap
    formula-replace
    formula-paste-latex
    eikon-insert-inline-formula
    eikon-insert-display-formula)
  "Math 命令中已自己收尾重画的那些；命令边界不再整帧重放。")

(defmethod eikonal.clim.esa.frame:command-inhibits-frame-redisplay-p :around
    ((frame eikonal.editor.base:eikonal) command)
  (or (and (consp command)
           (member (first command) +formula-self-refreshing-commands+))
      (call-next-method)))
