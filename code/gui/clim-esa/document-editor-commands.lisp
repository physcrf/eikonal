;;; document-editor 的编辑命令与存盘入口（GB1：从 DOCUMENT-EDITOR.LISP 拆出）。
(cl:in-package #:eikonal.editor.surface)

;;; ---------------------------------------------------------------------------
;;; 命令：只读表提供查看/移动/选区/复制，编辑表在这些之上加文本编辑
;;; ---------------------------------------------------------------------------

(define-internal-command (com-document-editor-quit
                          :name "Quit document editor"
                          :command-table document-editor)
    ()
  (eikonal.clim:frame-exit (eikonal.editor.surface:document-editor-current)))
(defun %document-editor-session-and-pane (&key (focus t))
  "焦点窗格、它的 session，以及编辑前的 buffer point 同步。

命令作用于**焦点 session**（主编辑区/输入框/帮助页），不再固定主窗格；buffer point
在编辑前对齐到 surface 光标，否则 `%SESSION-INSERT` 会插到旧 point 上。"
  (let* ((frame (eikonal.editor.surface:document-editor-current))
         (pane (cond ((typep frame 'document-editor)
                      (eikonal.editor.surface:document-editor-pane frame))
                     ((and focus (typep frame 'eikonal))
                      (or (with-noted-errors () (document-surface-current-pane))
                          (eikonal.editor.surface:document-editor-pane frame)))
                     ((typep frame 'eikonal)
                      (eikonal.editor.surface:document-editor-pane frame))
                     (t nil)))
         (session (and pane (document-surface-session pane))))
    (values frame pane session)))

(defun document-surface-edit-finished (pane)
  "一次内容编辑（文本或行内对象/公式原地改写）后的共用收尾。

  RD8：公式键入、结构命令、模板/符号插入都改的是对象内容，落帧必须和普通文本
  一样走 `DOCUMENT-SURFACE-REPAINT-EDIT` 的局域行带；队列非空只欠帧，队列空先试行带，
  失败才回退整窗。命令边界抑制整帧重画后，底栏也要在这里自己刷一次。"
  ;; UC1.3：光标只有一个真相（session cursor），不再同步 buffer point。
  ;; 普通字符插入也要记「人在动」：以前只记方向键/聊天输入，编辑区连续打字时
  ;; 流式思考仍在 60ms 一次整段重排（长会话 300ms/次），字符输入排在重排后面
  ;; （用户 2026-11-24：思考时普通输入卡顿）。
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane)))
        ;; 上次装装饰时画过选区底色：编辑清掉选区后，选区其余行的底色只有整块刷新才擦得掉
        ;; （用户 2026-12-27：删掉字符后选区底色留在屏上，取消不了）。
        (painted-selection
          (and (gethash pane eikonal.editor.surface::*document-surface-painted-selection*) t)))
    (when (typep frame 'eikonal)
      (setf (frame-chat-caret-activity-at frame) (get-internal-real-time)))
    ;; 编辑已经移动/改写了光标所在的文档内容：旧的软换行侧、goal 列和前缀停靠位
    ;; 都不能再沿用（打字/删除后会重新排版，旧侧可能指向另一行）。
    (document-surface-clear-caret-presentation pane)
    (setf (document-surface-mark pane) nil)
    (eikonal.editor.surface:document-surface-ensure-caret-visible pane)
    ;; 2026-12-24：一次文本编辑只改了被编辑那一段——局域重画变了的行带（从版面画，不重录
    ;; 整页，见 DOCUMENT-SURFACE-REPAINT-EDIT）。连打（队列里还有后续键盘事件）时不画，
    ;; 交给 RD1.0 的 DOCUMENT-SURFACE-REQUEST-REFRESH 只改模型、落帧留给最后一帧。
    (prog1
        (if (or painted-selection
                (eikonal.editor.surface:document-surface-input-pending-p pane))
            (eikonal.editor.surface:document-surface-request-refresh pane)
            (unless (eikonal.editor.surface:document-surface-repaint-edit pane)
              (when eikonal.editor.surface:*document-surface-refresh-instrumentation*
                (incf eikonal.editor.surface:*document-surface-repaint-fallback-count*))
              (eikonal.editor.surface:document-surface-request-refresh pane)))
      ;; 编辑命令现在在命令边界抑制整帧重画（见 COMMAND-INHIBITS-FRAME-REDISPLAY-P）：
      ;; 底栏的行号/修改标记要自己刷一次，走的是和方向键 DOCUMENT-SURFACE-CARET-MOVED
      ;; 同一条直接绘制快路，别等下一次不被抑制的命令（否则连打时底栏停在旧行号）。
      (when (and (typep frame 'eikonal)
                 (eq pane (editor-window frame)))
        (with-noted-errors ()
          (refresh-editor-info-pane frame))))))

(defun %document-editor-after-edit (pane)
  "文本编辑命令的旧名字；现在只是共用收尾的别名。"
  (document-surface-edit-finished pane))


(define-internal-command (com-document-editor-insert
                          :name "Insert character in document"
                          :command-table document-editor)
    ((character 'character))
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-edit-at-caret-p pane))
      (unless (eikonal.editor.surface:document-surface-try-inline-object-insert pane character)
        (let ((position (eikonal.editor.surface:document-surface-caret pane)))
          (base:session-edit
           session :insert-text
           :range (doc:make-document-range position position)
           :nodes (string character))
          (%document-editor-after-edit pane))))))

(defun %document-editor-delete-selection (pane session)
  "有活动选区时删掉整段选区（用户 2026-12-27：以前有选区按退格只删一个字）。

  SESSION-EDIT 自己会把选区清掉并收拢光标；这里再清一次 mark，保证底色立刻消失。"
  (let ((range (eikonal.editor.surface:document-surface-selection pane)))
    (when (and range (not (doc:range-empty-p range)))
      (base:session-edit session :delete-text :range range)
      (setf (document-surface-mark pane) nil)
      (%document-editor-after-edit pane)
      t)))

(define-internal-command (com-document-editor-backspace
                          :name "Backspace in document"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-edit-at-caret-p pane))
      (unless (or (%document-editor-delete-selection pane session)
                  (eikonal.editor.surface:document-surface-try-inline-object-delete pane :backward))
        (let* ((position (eikonal.editor.surface:document-surface-caret pane))
               (document (base:session-document session))
               ;; CM1.2：扁平与块内只有一条规则（见
               ;; DOCUMENT-SURFACE-BACKSPACE-RANGE）：它返回要删的 range，
               ;; 命令层不再「先移动光标再判位置」，也不再回退光标。
               (range (document-surface-backspace-range document position)))
          (if range
              (progn
                (base:session-edit session :delete-text :range range)
                (%document-editor-after-edit pane))
              ;; 没有字符可删：列表项开头退格取消当前项（用户 2026-12-25），内容并入
              ;; 上一项；上一顶层节点不是列表项时内容提成正文。
              (let ((merge (document-surface-list-item-merge document position)))
                (if merge
                    (progn
                      (%document-editor-apply-structural-edit session document merge)
                      (%document-editor-after-edit pane))
                    ;; 同类可合并文字块的块边界：退格删掉这条边界（合上两段），和
                    ;; 跨块选区删除的混合策略一致。标题/代码块等不可合并的边界仍走
                    ;; 下面的空标题/左移回落。
                    (let ((block-merge
                            (base:document-block-merge-boundary-range
                             document position :backward)))
                      (if block-merge
                          (progn
                            (base:session-edit session :delete-text :range block-merge)
                            (%document-editor-after-edit pane))
                          ;; 其余块首的结构命令：空标题块首的退格删掉这个空标题块，后面的
                          ;; 小节由树 codec 自动上提一级（用户 2026-12-24）。
                          (let ((block-range
                                  (document-surface-backspace-block-range document position)))
                            (if block-range
                                (progn
                                  (base:session-edit session :delete-text :range block-range)
                                  (%document-editor-after-edit pane)
                                  (display-message "已删除空标题块；下面的小节上提一级。"))
                                ;; 没有可删字符也没有可删空标题块：退格等同左键（光标左移一格，
                                ;; 不删除）。用户 2026-12-25：非空标题块最前 / 不可写对象上按退格
                                ;; 应左移光标。
                                (document-surface-move-caret-with-object pane :left)))))))))))))

(define-internal-command (com-document-editor-delete
                          :name "Delete in document"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-edit-at-caret-p pane))
      (unless (or (%document-editor-delete-selection pane session)
                  (eikonal.editor.surface:document-surface-try-inline-object-delete pane :forward))
        (let* ((position (eikonal.editor.surface:document-surface-caret pane))
               (document (base:session-document session))
               ;; CM1.5：与退格对称，Delete 也只从移动层拿一个 range；不再有
               ;; 块内「先右移、失败再回退」的分支。
               (range (document-surface-delete-range-after document position)))
          (if range
              (progn
                (base:session-edit session :delete-text :range range)
                (%document-editor-after-edit pane))
              ;; 在同类可合并文字块的末尾（块边界）按 Delete：删掉边界，与下一个块合并。
              (let ((block-merge
                      (base:document-block-merge-boundary-range
                       document position :forward)))
                (if block-merge
                    (progn
                      (base:session-edit session :delete-text :range block-merge)
                      (%document-editor-after-edit pane))
                    (display-message "光标已在文档或块末尾，没有可删的字符")))))))))

;; 左/右：编辑区、聊天输入框、帮助页共用 TEXT-EDITING-TABLE 的那两条绑定
;; （TEXT-EDITING-COMMANDS.LISP 的 :LEFT/:RIGHT）。55f27e42（CM1.5 重写 Delete）
;; 把这两个命令一起删掉了，绑定还在 —— 2026-12-08 用户按左右键报
;; "com-document-editor-left is undefined"。CM1.3 起左右先让行内对象吃键，再走光标。
(define-internal-command (com-document-editor-left
                          :name "Document caret left"
                          :command-table text-editing-table)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame session))
    (when pane (document-surface-move-caret-with-object pane :left))))

(define-internal-command (com-document-editor-right
                          :name "Document caret right"
                          :command-table text-editing-table)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame session))
    (when pane (document-surface-move-caret-with-object pane :right))))

(define-internal-command (com-document-editor-undo
                          :name "Undo document edit"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (base:session-undo session))
      (document-surface-clear-caret-presentation pane)
      (eikonal.editor.surface:document-surface-ensure-caret-visible pane)
      (eikonal.editor.surface:document-surface-request-refresh pane))))

(define-internal-command (com-document-editor-redo
                          :name "Redo document edit"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (base:session-redo session))
      (document-surface-clear-caret-presentation pane)
      (eikonal.editor.surface:document-surface-ensure-caret-visible pane)
      (eikonal.editor.surface:document-surface-request-refresh pane))))

;;; 编辑表在只读表的基础上加文本编辑键；只读 session 的 frame 用只读表，所以这些
;;; 绑定根本不在它的命令表里。
(defun %ensure-page-saveable (session document)
  "树文档存盘前的只读门：PAGE-READ-ONLY-P 同时看 session 与 document 标志。

`TREE-DOCUMENT-SAVE` 自己只查 document 标志；line view / 文件权限这类「session
只读」的页面以前仍能另存（2026-11-21）。
"
  (when (base:page-read-only-p session document)
    (error "~a 是只读页面，不能保存。"
           (or (base:document-pathname document) "文档"))))

(define-internal-command (com-document-editor-save
                          :name "Save document"
                          :command-table document-editor)
    ()
  "把 tree document 存回它的文件；其他 document 没有可保存的文件。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane :focus nil)
    (declare (ignore pane))
    (when session
      (let ((document (base:session-document session)))
        (cond
          ((typep document 'base:buffer)
           (handler-case
               (let ((path (save-buffer-file document)))
                 (when (or (stringp path) (pathnamep path))
                   (document-surface-refresh frame)
                   (display-message "已保存：~a" (namestring path))))
             (error (condition)
               (display-message "存不了：~a" condition))))
          ((base:document-saveable-p document)
           (handler-case
               (let ((path (progn (%ensure-page-saveable session document)
                                  (base:document-save document))))
                 (when (or (stringp path) (pathnamep path))
                   (document-surface-refresh frame)
                   (display-message "已保存：~a" (namestring path))))
             (error (condition)
               (display-message "存不了：~a" condition))))
          (t
           (display-message "这个 document 没有可保存的文件")))))))

(set-key 'com-document-editor-save 'document-editor
             '((#\x :control) (#\s :control)))

(define-internal-command (com-document-editor-save-overwrite
                          :name "Save document, overwriting external changes"
                          :command-table document-editor)
    ()
  "C-x C-s 的显式覆盖路径：盘上那份在打开后被改过也写回。

默认 C-x C-s 会停在 `DOCUMENT-SAVE-CONFLICT` 上并提示 C-x C-r 重读；只有用户
明确要覆盖时才走这条（L8 的「覆盖」选项）。"
  (let ((eikonal.file-io:*tree-document-ignore-external-change* t))
    (com-document-editor-save)))

(eikonal.editor.base:define-user-command (document-save-overwrite
                                          :from com-document-editor-save-overwrite
                                          :name "Save document, overwriting external changes"
                                          :command-table global-table
                                          :safety :destructive :approval :ask
                                          :undo-group t) ()
  "用户入口：明知盘上那份被外部改过，仍把当前文档写回。")

(defun document-surface-write-file (session path)
  "把 SESSION 的 document 另存到 PATH；不支持的类型给 NIL。

C-x C-w 的公共部分：命令层只负责读路径，写盘与名字由这里管。tree document 走
`TREE-DOCUMENT-SAVE`（按后缀选格式），buffer 走 `WRITE-BUFFER-TO-PATH`。"
  (let ((document (and session (base:session-document session))))
    (cond
      ((typep document 'base:buffer)
       (base:document-save document path)
       path)
      ((base:document-saveable-p document)
       (%ensure-page-saveable session document)
       (base:document-save document path)
       path)
      (t nil))))

(define-internal-command (com-document-editor-write-file
                          :name "Write document to a file"
                          :command-table document-editor)
    ()
  "C-x C-w：问一个路径，把当前 surface 的 buffer document 存过去（另存为）。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane :focus nil)
    (declare (ignore pane))
    (if (null session)
        (display-message "没有 document")
        (let ((path (read-path-argument frame "Write file: ")))
          (if (null path)
              (display-message "没有输入路径，取消")
              (handler-case
                  (if (document-surface-write-file session path)
                      (progn
                        (document-surface-refresh frame)
                        (display-message "已保存：~a" (namestring path)))
                      (display-message "这个 document 不能另存"))
                (error (condition)
                  (display-message "存不了：~a" condition))))))))

(set-key 'com-document-editor-write-file 'document-editor
             '((#\x :control) (#\w :control)))

;;; ---------------------------------------------------------------------------
;;; 从盘上重读页面
;;; ---------------------------------------------------------------------------
;;;
;;; 页面（.eikon/.md）是**对象文档**：公式、块、引用都是对象，`APPLY-EDITOR-TEXT-EDIT`
;;; 明确不重写对象本身（它只肯改同一行里连续的字符段），所以盘上改了公式时，编辑器里
;;; 「让屏幕跟上盘」只有重读一条路 —— 文字能逐字改，对象不能。
;;;
;;; 重读 = 重新 `TREE-DOCUMENT-LOAD` 一份 document、配一个新 session。`SESSION-DOCUMENT`
;;; 只有 reader，而 session 就是「内容 + 能力 + view state」那一层，所以换的是整层：
;;; 旧 document 的撤销历史跟着旧 document 一起丢掉，光标回开头。这正是 C-x C-r 的语义。
;;;
;;; 两个入口共用这一段，只差 FORCE：
;;;   * `RELOAD-DOCUMENT`（M-x）**不动**未保存的改动，有改动就报错 —— 于是它不需要批准；
;;;   * `REVERT-BUFFER`（C-x C-r）是「我就是要丢掉盘上那份」，FORCE 为真。

(defun document-reload-from-disk (session &key force)
  "由 SESSION 的 tree document 从盘上重读一个 session 并返回；不动 SESSION 本身。

FORCE 为 NIL 时，文档有未保存改动就报错，绝不静默丢改动。读失败（文件没了、格式
坏了、超尺寸）时错误往外抛：旧 session 一个字节都没动，调用方接住报给用户即可。"
  (let* ((document (base:session-document session))
         (path (base:document-pathname document)))
    (unless (eq (base:session-backend session) :tree)
      (error "只有 tree document（.eikon/.md 页面）能这样重读；缓冲区请用 C-x C-r 的缓冲区分支"))
    (unless path
      (error "这份页面没有对应的文件"))
    (unless (probe-file path)
      (error "~a 已经不在盘上了" (namestring path)))
    (when (and (not force) (base:document-modified-p document))
      (error "~a 有未保存的修改，先保存再重读（要丢掉改动就用 C-x C-r）"
             (file-namestring path)))
    (let* ((format (base:document-format-for-path path))
           (fresh (base:tree-document-load path)))
      (unless fresh
        (error "~a 没有可用的格式 reader" (namestring path)))
      (base:make-document-session
       fresh
       :mode (and format
                  (base:find-mode
                   (eikonal.file-io:document-format-mode-for-document format fresh)))
       :backend :tree
       :read-only (tree-document-session-read-only-p path fresh)))))

(defun document-surface-reload-from-disk (frame pane session &key force)
  "把显示 SESSION 的窗格换成盘上新读的 session；返回新 session。

同一份 document 可能同时开在几块窗格里（分窗），所以换的是**所有**显示它的窗格：
`DOCUMENT-VIEW-PANES` 要在换之前取，换完它就找不到旧 document 了。frame 是
document-editor 时连 frame 的 session 槽一起换；命令表由
`DOCUMENT-SURFACE-SET-SESSION` 按新 session 的能力重选（已 graft 的 frame 换表会
重建菜单栏，它自己包在 WITH-NOTED-ERRORS 里）。"
  (let* ((old-document (base:session-document session))
         (targets (or (document-view-panes old-document frame)
                      (and pane (list pane))))
         ;; 自动重读（FORCE 为 NIL）不该把读者扔回文件开头：换 session 前记下每块
         ;; 窗格的 caret 与滚动，换完放回去。C-x C-r 的 FORCE 分支语义仍是「回到
         ;; 开头」，那时不记。
         (views (unless force
                  (mapcar (lambda (target)
                            (let* ((target-session
                                     (and (typep target 'document-surface-pane)
                                          (document-surface-session target)))
                                   (state (and target-session
                                               (base:session-view-state target-session))))
                              (list target
                                    (and state (base:view-state-caret state))
                                    (and state (base:view-state-scroll state)))))
                          targets)))
         (fresh (document-reload-from-disk session :force force)))
    (when (and (typep frame 'document-editor)
               (eq (document-editor-session frame) session))
      (setf (document-editor-session frame) fresh))
    (dolist (target targets)
      (when (typep target 'document-surface-pane)
        (let* ((view (assoc target views))
               ;; 旧位置折到新 document 上：折不成合法位置就退回 NIL（光标回开头），
               ;; 绝不让恢复动作本身把重读搞失败。
               (caret (and (second view)
                           ; swallow-ok: caret mapping fallback is NIL (document start); reload still succeeds
                           (ignore-errors
                             (canonical-document-position
                              (base:session-document fresh) (second view))))))
          (document-surface-set-session target fresh
                                        :caret caret
                                        :scroll (third view)))))
    (document-surface-refresh frame)
    fresh))

(defun document-current-target ()
  "焦点窗格、它的 session，以及**校准**：焦点落在没有文件的 surface（聊天转录、帮助页、
主题列表）上时退回主编辑窗格。

命令层要「作用在页面上」就得先过这一关：`%DOCUMENT-EDITOR-SESSION-AND-PANE` 老老实实
答焦点窗格，而焦点常常在聊天输入框里（用户 2026-11-27 报 M-x 重读/换节点作用到聊天上）。
返回 (values FRAME PANE SESSION)。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (let ((document (and session (base:session-document session))))
      (when (and session (null (base:document-pathname document)))
        (let ((main (eikonal.editor.surface:document-editor-pane frame)))
          (when (and main (document-surface-session main))
            (setf pane main
                  session (document-surface-session main)))))
      (values frame pane session))))

(define-internal-command (com-reload-document
                          :name "Reload document from disk"
                          :command-table document-editor)
    ()
  "把当前页面从盘上重读（用户命令 RELOAD-DOCUMENT 的 `:from` 目标）。

页面有未保存修改时不强读：那是 C-x C-r（REVERT-BUFFER）的语义，要逐次问。"
  (let ((session (document-current-reload)))
    (cond
      (session
       (display-message "已从盘上重读页面（~d 个节点）"
                             (doc:document-node-count
                              (base:session-document session))))
      (t (display-message "没有可重读的页面，或页面有未保存修改（用 C-x C-r 强制重读）")))))

(defun document-current-reload (&key force)
  "当前 surface 的 tree document 从盘上重读；返回新 session，没得重读时 NIL。

焦点不在页面上时按 `DOCUMENT-CURRENT-TARGET` 退回主编辑窗格，免得「M-x 重读」作用到
聊天记录上。"
  (multiple-value-bind (frame pane session)
      (document-current-target)
    (cond
      ((null session) nil)
      ((not (eq (base:session-backend session) :tree)) nil)
      (t (document-surface-reload-from-disk frame pane session :force force)))))

;;; ---------------------------------------------------------------------------
;;; 外部改写：盘上文件变了就自动重读（不再等重启）
;;; ---------------------------------------------------------------------------
;;;
;;; 用户 2026-12-17 的工单：用外部脚本改写 main_v2.eikon 后窗口里还是旧内容，页面
;;; revision 一直停在 1，只有重启编辑器才看得到新内容。盘上改动本来只有保存前的
;;; `DOCUMENT-SAVE-CONFLICT` 守卫看得见，打开中的页面从不回头看盘。
;;;
;;; 这里按节拍扫一遍窗格里的 tree 页面：盘上 write-date/字节数变了、而本页没有未保存
;;; 修改，就用 `DOCUMENT-SURFACE-RELOAD-FROM-DISK` 自动重读。有未保存修改时不动它
;;; （留给 C-x C-r 和保存冲突守卫）；重读失败只报消息，旧 session 原样保留。
;;;
;;; 节拍事件照 `DOCUMENT-REFRESH-TICK-EVENT` 那套排：schedule-event 排在 frame 的
;;; top-level sheet 上，事件到了再排下一拍；每个 frame 只排一条链。

(defparameter +document-watch-interval+ 0.75
  "多久看一次打开中页面在盘上的 write-date（秒）。")

(defclass document-watch-tick-event (eikonal.clim:timer-event) ())

(defvar *document-watch-scheduled* (make-hash-table :test #'eq :weakness :key)
  "已排过节拍链的 frame；同一个 frame 可能被不止一个 ENABLE-FRAME :after 叫到。")

(defun %arm-document-watch-tick (frame)
  (with-noted-errors ()
    (eikonal.clim.extensions:schedule-event
     (eikonal.clim:frame-top-level-sheet frame)
     (make-instance 'document-watch-tick-event
                    :sheet (eikonal.clim:frame-top-level-sheet frame))
     +document-watch-interval+)))

(defun schedule-document-watch-tick (frame)
  "给 FRAME 排上外部改写的检查节拍（同一 frame 只排一条链）。"
  (unless (gethash frame *document-watch-scheduled*)
    (setf (gethash frame *document-watch-scheduled*) t)
    (%arm-document-watch-tick frame)))

(defun %frame-document-panes (sheet)
  "SHEET 本身及子孙窗格里所有 document-surface-pane。"
  (let ((out nil))
    (labels ((walk (s)
               (when (typep s 'document-surface-pane) (push s out))
               (let ((children (ignore-errors ; swallow-ok: 非复合 sheet 没有子窗格
                                   (eikonal.clim:sheet-children s))))
                 (when children (mapc #'walk children)))))
      (when sheet (walk sheet)))
    out))

(defun document-external-reload-sweep-panes (panes frame)
  "把 PANES 里盘上被外部改写、且没有未保存修改的 tree 页面重读；返回重读的页面数。

同一份 session 可能显示在几块窗格（分窗）里，按 session 去重只读一次；盘上没变、
或者本页有未保存修改的页面一个字节都不动。FRAME 可以为 NIL（离屏检查用）。"
  (let ((seen (make-hash-table :test #'eq))
        (reloaded 0))
    (dolist (pane panes)
      (let* ((session (document-surface-session pane))
             (document (and session (base:session-document session))))
        (when (and session document
                   (eq (base:session-backend session) :tree)
                   (not (gethash session seen)))
          (setf (gethash session seen) t)
          (when (and (typep document 'eikonal.file-io:tree-document)
                     (eikonal.file-io:tree-document-external-change-p document)
                     (not (base:document-modified-p document)))
            (let ((name (file-namestring (base:document-pathname document))))
              (handler-case
                  (let ((fresh (document-surface-reload-from-disk frame pane session)))
                    (when fresh
                      (incf reloaded)
                      ;; 汇报只是锦上添花：没有可用的 frame（离屏检查）时不该让它
                      ;; 把重读算成失败。
                      (with-noted-errors ()
                        (display-message "~a 在盘上被改过，已自动重读" name))))
                (error (condition)
                  (with-noted-errors ()
                    (display-message "~a 在盘上被改过，但重读失败：~a" name condition)))))))))
    reloaded))

(defun document-external-reload-sweep (frame)
  "扫 FRAME 的窗格，盘上被外部改写且没有未保存修改的 tree 页面自动重读；返回重读数。"
  (document-external-reload-sweep-panes
   (%frame-document-panes (eikonal.clim:frame-top-level-sheet frame))
   frame))

(defun sweep-image-data-watches ()
  "Optional image-package sweep for drawing data files; NIL when image is absent.

The image package is optional, so discover SWEEP-DRAWING-DATA at runtime rather
than making the GUI package depend on it.  Returns the number of invalidated
image objects."
  (let* ((package (find-package "EIKONAL.IMAGE"))
         (symbol (and package
                      (find-symbol "SWEEP-DRAWING-DATA" package))))
    (when (and symbol (fboundp symbol))
      (funcall symbol))))

(defmethod eikonal.clim:handle-event ((sheet eikonal.clim:sheet)
                                      (event document-watch-tick-event))
  (declare (ignore event))
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame sheet))))
    (when (and frame (member (eikonal.clim:frame-state frame) '(:enabled :shrunk)))
      (with-noted-errors () (document-external-reload-sweep frame))
      (let ((changed (with-noted-errors () (sweep-image-data-watches))))
        (when (and changed (plusp changed))
          (with-noted-errors ()
            (eikonal.clim:redisplay-frame-panes frame :force-p t)))))
    (when frame
      (%arm-document-watch-tick frame))))

;;; ---------------------------------------------------------------------------
;;; 节点级编辑：用页面形式替换或插入对象/块
;;; ---------------------------------------------------------------------------
;;;
;;; 页面里字符住在 text-run 节点里，公式、引用、块各自是一个节点。**模型层对两者一
;;; 视同仁**：`SESSION-EDIT` 的 `:INSERT-OBJECT` / `:INSERT-BLOCK` 就是「按节点换区
;;; 间」，与文本 op 用同一套事务、同一套撤销（见 document-session-edit.lisp）。只有
;;; 文本 op 受限——它只认同一个 text 节点内的字符偏移，而公式没有内部偏移（公式内部
;;; 是它自己的 AST 与编辑器）。
;;;
;;; 所以缺的从来不是模型能力，而是命令行入口。

(defvar *page-edit-package* nil
  "编辑命令读页面形式用的包；与页面加载器同一套词表（eikonal.page + eikonal.math）。")

(defun page-edit-package ()
  (or *page-edit-package*
      (setf *page-edit-package*
            (eikonal.page:make-page-namespace '("eikonal.math")
                                              :name "PAGE-EDIT"))))

(defun page-value-of-package-class-p (value package-name class-name)
  "VALUE 是不是 PACKAGE-NAME 里 CLASS-NAME 那个类的实例（按**包名**查，不写包限定符号）。

这个文件属于 EIKONAL.EDITOR，系统依赖里没有 eikonal.math（它是页面格式那一侧才加载
的）。直接写 `eikonal.math:formula` 这种包限定符号，热加载时能读、**冷编译**却会报
「Package EIKONAL.MATH does not exist」。所以类型判断走运行期查符号。"
  (let* ((package (find-package package-name))
         (symbol (and package (find-symbol class-name package)))
         (class (and symbol (find-class symbol nil))))
    (and class (typep value class))))

(defun page-form-source-text (source)
  "SOURCE 以 @ 开头时从那个路径读页面形式（长公式不必挤进一行命令行），否则原样返回。

命令行参数有长度上限：一条 561 字符的公式会在关键字列表中间被截断，读出来是「odd
number of &KEY arguments」的占位。把形式写在文件里、只传路径，就不会有这个问题。"
  (if (and (plusp (length source)) (char= (char source 0) #\@))
      (let ((path (pathname (string-trim '(#\Space #\Tab) (subseq source 1)))))
        (unless (probe-file path)
          (error "找不到形式文件：~a" path))
        (with-open-file (in path :external-format :utf-8)
          (let ((text (make-string (file-length in))))
            (string-trim '(#\Space #\Tab #\Newline)
                         (subseq text 0 (read-sequence text in))))))
      source))

(defun page-node-from-source (source &key requires)
  "把 SOURCE 读成一个页面形式并按白名单求值，返回一个 document 节点。

REQUIRES 是页面头 eikonal-requires 里声明过的 provider 名表，绑进
EIKONAL.PAGE:*PAGE-REQUIRES*——页面加载器读页头时就是这么绑的，少了它连
MAKE-MATH-FORMULA 都会被判成「未声明的 provider」。

只经 EVAL-PAGE-FORM：未登记的操作符不会被求值（页面不执行任意代码），缺 provider 的
形式在那里变成占位——那种情况这里直接报错，绝不把占位塞进页面。"
  (let* ((*package* (page-edit-package))
         (*read-eval* nil)
         (form (read-from-string (page-form-source-text source) nil :eof)))
    (when (eq form :eof)
      (error "读不出页面形式：~s" source))
    (let ((value (let ((eikonal.page:*page-requires* requires))
                   (eikonal.page:eval-page-form form))))
      (when (typep value 'doc:placeholder-object)
        (error "这个形式求值成了占位对象（未登记的操作符、缺 provider 或构造器报错）：~s"
               source))
      (cond
        ((page-value-of-package-class-p value "EIKONAL.MATH" "FORMULA")
         (doc:make-inline-object value))
        ((page-value-of-package-class-p value "EIKONAL.EBIB.PAGE" "CITATION-OBJECT")
         (doc:make-inline-object value))
        ((typep value 'doc:block) value)
        ((eikonal.page:block-page-element-p value)
         ;; 页面短名 (block ...) 求值成块页面元素，不是 DOC:BLOCK。
         ;; 转换走页面 codec 的唯一入口，保留块种类、嵌套孩子和属性。
         (eikonal.page:document-node-from-page-element value))
        ((or (stringp value) (typep value 'doc:text-run))
         (error "这个形式是文本节点，page-set-node 只收对象或块；改文字请用 ~
editor-act {op:\"edit\"} 的文本 op，或直接编辑页面源码。形式：~s"
                source))
        (t (error "这个形式没有造出对象或块：~s。公式/引用或页面块请用页面形式 ~
（例如 (block :list-item (list \"x\"))）；页面元素到节点的入口是 ~
eikonal.page:document-node-from-page-element。形式：~s"
                  (type-of value) source))))))

(defun document-page-requires (document)
  "页面前言的 `:requires` 声明的 provider 名表；没有文件或没有导言时 NIL。

PF1 起页头是 `(preamble … :requires (…))`，旧的 `;;; eikonal-requires:` 行已删
（RF1.5）；这里读文件的前几个顶层形式，找到 preamble 就取它的 requires。缓冲区有
未保存改动时导言也不会变——文本 op 改不到导言。"
  (let ((path (base:document-pathname document)))
    (when (and path (probe-file path))
      (with-open-file (in path :external-format :utf-8)
        (let ((*read-eval* nil)
              (*package* (find-package :keyword)))
          (loop repeat 40
                for form = (handler-case (read in nil :eof)
                             (error () :eof))
                until (eq form :eof)
                when (and (consp form)
                          (string-equal (symbol-name (car form)) "PREAMBLE"))
                  do (return (mapcar #'string
                                     (getf (rest form) :requires)))))))))

(defun substitute-word (old new text)
  "把 TEXT 里所有 OLD 换成 NEW（字面量，不重叠）。"
  (with-output-to-string (out)
    (let ((start 0)
          (step (length old)))
      (loop
        (let ((hit (search old text :start2 start)))
          (if (null hit)
              (progn (write-string text out :start start) (return))
              (progn
                (write-string text out :start start :end hit)
                (write-string new out)
                (setf start (+ hit step)))))))))

(defun parse-page-node-spec (spec)
  "SPEC → (values INDEX SOURCE MODE COUNT)。

MODE 是 :replace（「INDEX 页面形式」）、:insert（「+INDEX 页面形式」，插在第 INDEX
个节点之前）或 :delete（「-INDEX [COUNT]」，删掉 INDEX 起的 COUNT 个节点，缺省 1）。

前导 + 表示**插入到第 INDEX 个节点之前**（不替换任何节点）；否则是整节点替换，或
INDEX 等于节点数时追加到末尾。"
  (let* ((spec (string-trim '(#\Space #\Tab) spec))
         (mode (cond ((and (plusp (length spec)) (char= (char spec 0) #\+)) :insert)
                     ((and (plusp (length spec)) (char= (char spec 0) #\-)) :delete)
                     (t :replace)))
         (rest (if (eq mode :replace) spec (subseq spec 1)))
         (space (position #\Space rest)))
    (cond
      ((eq mode :delete)
       (let* ((head (if space (subseq rest 0 space) rest))
              (index (parse-integer head :junk-allowed t))
              (count (if space
                         (or (parse-integer (string-left-trim '(#\Space #\Tab)
                                                              (subseq rest space))
                                            :junk-allowed t)
                             1)
                         1)))
         (unless (and index (not (minusp index)) (plusp count))
           (error "删除要写成「-节点序号 [个数]」：~s" spec))
         (values index nil :delete count)))
      (t
       (unless space
         (error "要写成「[+]节点序号 页面形式」：~s" spec))
       (let ((index (parse-integer (subseq rest 0 space) :junk-allowed t))
             (source (string-left-trim '(#\Space #\Tab) (subseq rest space))))
         (unless (and index (not (minusp index)) (plusp (length source)))
           (error "要写成「[+]节点序号 页面形式」：~s" spec))
         (values index source mode nil))))))

(define-internal-command (com-page-set-node
                          :name "Set page node from a page form"
                          :command-table document-editor)
    ((spec 'string))
  "用 SPEC 里那段页面形式造一个对象/块节点，替换第 INDEX 个节点（+INDEX 则插在它之前；
INDEX 等于节点数则追加）。

对象和块与字符在文档模型里是同级节点，所以这里走 SESSION-EDIT 的
:INSERT-OBJECT / :INSERT-BLOCK：一次文档事务、一条撤销记录，并过节点能力检查。
只整节点替换——文本节点不在这个命令的范围内，改文字请用文本编辑。"
  (multiple-value-bind (frame pane session)
      (document-current-target)
    (declare (ignore frame))
    (cond
      ((null session) (display-message "这块窗格没有 document，没有节点可换"))
      (t
       (handler-case
           (multiple-value-bind (index source mode how-many) (parse-page-node-spec spec)
             (let* ((document (base:session-document session))
                    (count (doc:document-node-count document)))
               (when (> index count)
                 (error "节点序号越界：~d（共 ~d 个节点）" index count))
               (when (eq mode :delete)
                 (let* ((last (min count (+ index (or how-many 1))))
                        (range (base::%canonical-document-range
                                document
                                (doc:make-document-range
                                 (doc:make-document-position index 0)
                                 (doc:make-document-position last 0)))))
                   (when (= last index)
                     (error "没有可删的节点：序号 ~d 已经是末尾（共 ~d 个）" index count))
                   (flet ((apply-node-delete ()
                            ;; 逐节点过能力门：块的删除走 :INSERT-BLOCK 那一档，
                            ;; 对象走 :INSERT-OBJECT，文本/换行走 :DELETE-TEXT。
                            (loop for i from index below last
                                  for node = (doc:document-node-at document i)
                                  do (base:ensure-document-operation
                                      session
                                      (ecase (doc:node-kind node)
                                        ((:text :line-break) :delete-text)
                                        (:inline-object :insert-object)
                                        (:block :insert-block))
                                      :node node))
                            ;; SESSION-EDIT 的 :DELETE-TEXT 按设计只收文本区间
                            ;; （%ENSURE-TEXT-RANGE），块和对象删不掉；整节点删除是
                            ;; 它没覆盖的那一格，这里走同一条 document 事务与撤销记录。
                            (doc:with-document-transaction (document)
                              (base::%stamp-session-transaction session document)
                              (let ((new (base::%session-delete session range)))
                                (base::%session-note-edit session new)))))
                     (let ((outer (doc:current-document-transaction)))
                       (if (and outer
                                (not (eq (doc:document-transaction-document outer)
                                         document)))
                           (doc:call-with-document-transaction-suspended
                            #'apply-node-delete document)
                           (apply-node-delete))))
                   (document-surface-refresh pane)
                   (return-from com-page-set-node
                     (display-message "已删除节点 ~d..~d（共 ~d 个，现在余 ~d 个）"
                                           index (1- last) (- last index)
                                           (doc:document-node-count document)))))
               (let ((insert-p (eq mode :insert)))
                 (unless insert-p
                   (let ((target (and (< index count)
                                      (doc:document-node-at document index))))
                     (unless (or (null target)
                                 (member (doc:node-kind target) '(:inline-object :block)))
                       (error "第 ~d 个节点是 ~a；这条命令只整节点替换对象或块（插入请写 +~d）"
                              index (doc:node-kind target) index))))
                 (let* ((node (page-node-from-source
                             source :requires (document-page-requires document)))
                      (kind (doc:node-kind node))
                      (operation (ecase kind
                                   (:inline-object :insert-object)
                                   (:block :insert-block)))
                      (range (doc:make-document-range
                              (doc:make-document-position index 0)
                              (doc:make-document-position
                               (if (or insert-p (>= index count)) index (1+ index))
                               0))))
                 (flet ((apply-node-edit ()
                          ;; 先显式过能力门：SESSION-EDIT 内部的拒绝走 :ABORT-EDIT 重启，
                          ;; 返回 NIL 而不报错（打字时静默拒绝是它的设计），命令层不能
                          ;; 把「没报错」当成功。
                          (base:ensure-document-operation session operation :node node)
                          (unless (base:session-edit session operation
                                                     :range range :nodes (list node))
                            (error "SESSION-EDIT 拒绝了这次节点编辑（模式 ~a 不允许 ~a？）"
                                   (base:session-mode session) operation))))
                   ;; 命令循环会给**当前缓冲区**（多半是聊天输入框）开一条事务，而这里要
                   ;; 编辑另一个 document；跨 document 不能嵌套事务，所以外层事务不是本
                   ;; 页面时先挂起它（与 CHATS-RENDER 同一套办法）。
                   (let ((outer (doc:current-document-transaction)))
                     (if (and outer
                              (not (eq (doc:document-transaction-document outer)
                                       document)))
                         (doc:call-with-document-transaction-suspended
                          #'apply-node-edit document)
                         (apply-node-edit))))
                   (document-surface-refresh pane)
                   (display-message "~:[已替换~;已插入~]节点 ~d：~a（现在共 ~d 个节点）"
                                         insert-p index kind
                                         (doc:document-node-count document))))))
         (error (condition)
           ;; 先显示，再把条件抛出去：命令层吞掉错误会让「没反应」和「成功」分不清
           ;; （2026-11-27 排查 @file 形式时踩过）。
           (display-message "换不了：~a" condition)
           (error condition)))))))

(define-internal-command (com-page-coalesce-runs
                          :name "Coalesce adjacent text runs"
                          :command-table document-editor)
    ()
  "把相邻的 text-run 合并成一条，不动块/对象/换行边界。

文本替换（以及每次输入 op）会在替换点把一条 run 切成两条：屏幕上一样，存盘的
`.eikon` 却变成 `\" of the one-\" \"slice\" \" factors\"` 这种碎片。这条命令
把每个「连续 text 段」重新合成一条，让源码回到一句一段的样子。一次撤销。"
  (multiple-value-bind (frame pane session)
      (document-current-target)
    (declare (ignore frame))
    (let ((document (and session (base:session-document session))))
      (when (null document)
        (error "这块窗格没有 document，没有 run 可合并"))
      (let* ((nodes (coerce (doc:document-nodes document) 'vector))
             (count (length nodes))
             (spans '())
             (start nil))
        (loop for i from 0 below count
              for text-p = (eq (doc:node-kind (aref nodes i)) :text)
              do (cond ((and text-p (null start)) (setf start i))
                       ((and (not text-p) start)
                        (push (cons start (1- i)) spans)
                        (setf start nil)))
              finally (when start (push (cons start (1- count)) spans)))
        (let ((merged 0))
          ;; SPANS 是「从右往左」排的（push 出来就是这个顺序），必须按这个顺序合并：
          ;; 先动右边的段，左边的节点下标才不会被前面的合并改掉。反过来做会在中途
          ;; 撞上「位置不是节点边界」（2026-11-27）。
          (dolist (span spans)
            (destructuring-bind (first-index . last-index) span
              (when (> last-index first-index)
                (let* ((all-text-p
                         (loop for i from first-index to last-index
                               always (eq (doc:node-kind
                                           (doc:document-node-at document i))
                                          :text)))
                       (text (when all-text-p
                               (with-output-to-string (out)
                                 (loop for i from first-index to last-index
                                       do (write-string
                                           (doc:node-plain-text
                                            (doc:document-node-at document i))
                                           out)))))
                       (range (and all-text-p
                                   (base::%canonical-document-range
                               document
                                   (doc:make-document-range
                                    (doc:make-document-position first-index 0)
                                    (doc:make-document-position (1+ last-index) 0)))))
                       (run (and text (doc:make-text-run text))))
                  (flet ((apply-merge ()
                           ;; 一次事务里把整段换成一条 run：与 SESSION-EDIT 的
                           ;; :REPLACE-TEXT 同一条 document 路径，只是这里允许跨节点
                           ;; 合并（那正是这条命令的目的）。
                           (doc:with-document-transaction (document)
                             (base::%stamp-session-transaction session document)
                             (let ((new (base::%session-replace session range (list run))))
                               (base::%session-note-edit session new)))))
                    (let ((outer (doc:current-document-transaction)))
                      (if (and outer
                               (not (eq (doc:document-transaction-document outer)
                                        document)))
                          (doc:call-with-document-transaction-suspended
                           #'apply-merge document)
                          (apply-merge))))
                  (incf merged (- last-index first-index))))))
          (document-surface-refresh pane)
          (display-message "已合并 ~d 处相邻 text-run（现在共 ~d 个节点）"
                                merged (doc:document-node-count document)))))))

(define-internal-command (com-page-replace-word
                          :name "Replace a word in all text nodes"
                          :command-table document-editor)
    ((spec 'string))
  "把 SPEC（「旧词 新词」）里的旧词在**所有文本节点**里整词替换。

与文本替换 op 的区别：一次替换整个节点（node 内 0..len 的区间），所以不会把一个段落
切成 `\"…one-\" \"segment\" \" factors\"` 那样的碎片；块、对象、换行不动，节点数不变。
大小写敏感，不做正则——这是文档级的「改名」，不是搜索替换。"
  (multiple-value-bind (frame pane session)
      (document-current-target)
    (declare (ignore frame))
    (let ((document (and session (base:session-document session))))
      (when (null document)
        (error "这块窗格没有 document，没有文字可替换"))
      (let* ((space (position #\Space spec))
             (old (and space (subseq spec 0 space)))
             (new (and space (string-left-trim '(#\Space #\Tab) (subseq spec space)))))
        (unless (and old new (plusp (length old)) (plusp (length new)))
          (error "要写成「旧词 新词」：~s" spec))
        (let* ((nodes (coerce (doc:document-nodes document) 'vector))
               (hits (loop for i from 0 below (length nodes)
                           when (and (eq (doc:node-kind (aref nodes i)) :text)
                                     (search old (doc:node-plain-text (aref nodes i))))
                             collect i))
               (changed 0))
          (dolist (index (reverse hits))
            (let* ((text (doc:node-plain-text (aref nodes index)))
                   (range (doc:make-document-range
                           (doc:make-document-position index 0)
                           (doc:make-document-position index (length text))))
                   (run (doc:make-text-run (substitute-word old new text))))
              (flet ((apply-rename ()
                       (doc:with-document-transaction (document)
                         (base::%stamp-session-transaction session document)
                         (let ((new-position
                                 (base::%session-replace session range (list run))))
                           (base::%session-note-edit session new-position)))))
                (let ((outer (doc:current-document-transaction)))
                  (if (and outer
                           (not (eq (doc:document-transaction-document outer) document)))
                      (doc:call-with-document-transaction-suspended
                       #'apply-rename document)
                      (apply-rename))))
              (incf changed)))
          (document-surface-refresh pane)
          (display-message "已替换 ~d 个节点里的「~a」→「~a」（节点总数 ~d 不变）"
                                changed old new (doc:document-node-count document)))))))

(define-user-command (page-set-node :name "Set page node from a page form"
                                    :command-table global-table
                                    :safety :write :approval :never
                                    :undo-group t :agent-callable :yes)
    ((spec 'string))
  "用户入口：用页面形式替换/插入一个对象或块节点（一次撤销）。

SPEC 写成 [+]节点序号 页面形式，例如 24 (make-math-formula (seq (var x))) 替换第 24
个节点，+24 (make-math-formula (seq (var y)) :style :display) 插在第 24 个
之前。这条命令的存在就是「公式和字符在页面里同级」的意思：文本有文本 op，节点有这条。"
  (com-page-set-node spec))

(define-user-command (page-coalesce-runs :name "Coalesce adjacent text runs"
                                         :command-table global-table
                                         :safety :write :approval :never
                                         :undo-group t :agent-callable :yes)
    ()
  "把页面上相邻的 text-run 合并成一条（一次撤销）。

文本替换会在替换点切断 run，存盘的源码因此变碎；这条命令把它合回去。块、对象、
换行的边界不动。"
  (com-page-coalesce-runs))

(define-user-command (page-replace-word :name "Replace a word in all text nodes"
                                        :command-table global-table
                                        :safety :write :approval :never
                                        :undo-group t :agent-callable :yes)
    ((spec 'string))
  "整词替换：SPEC 写成「旧词 新词」，在所有文本节点里替换，节点数不变（一次撤销）。

文本替换 op 会在匹配点切断 run；这条命令整节点重写，所以源码不会被切碎。"
  (com-page-replace-word spec))


(defun %document-editor-apply-structural-edit (session document edit)
  "把 `(RANGE NODES CARET-AFTER)' 的整块替换落成一次文档事务、一条撤销记录。

  列表项拆/并这类结构编辑不走 SESSION-EDIT 的文本操作（:DELETE-TEXT 只收文字
  区间），与 PAGE-SET-NODE 的整节点删除同一条路：document 事务 + 会话撤销记录。"
  (destructuring-bind (range nodes caret-after) edit
    (dolist (node nodes)
      (base:ensure-document-operation
       session
       (ecase (doc:node-kind node)
         ((:text :line-break) :delete-text)
         (:inline-object :insert-object)
         (:block :insert-block))
       :node node))
    (flet ((apply-edit ()
             (doc:with-document-transaction (document)
               (base::%stamp-session-transaction session document)
               (let ((new (base::%session-replace session range nodes)))
                 (base::%session-note-edit session new))
               (base::%session-note-caret session caret-after))))
      (let ((outer (doc:current-document-transaction)))
        (if (and outer
                 (not (eq (doc:document-transaction-document outer) document)))
            (doc:call-with-document-transaction-suspended #'apply-edit document)
            (apply-edit)))))
  (base::%session-note-caret session (third edit)))

(define-internal-command (com-document-editor-newline
                          :name "New line in document"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-edit-at-caret-p pane))
      (let* ((document (base:session-document session))
             (caret (eikonal.editor.surface:document-surface-caret pane))
             (link (and caret (link-value-at-position document caret))))
        (cond
          ;; 光标在带链接的文字上（生成的目录、图表目录、文献索引条目）：Enter 跟随
          ;; 链接，不插换行 —— 这些条目是派生内容，在上面按 Enter 想要的是「跳到那一节」，
          ;; 不是「多一行」（用户 2026-11-30）。
          ((and link (stringp link))
           (open-link link))
          (t
           ;; 光标在行内对象上时先让对象处理 Enter：公式会收尾并把光标交到自己后面，
           ;; 换行才落在公式之后（用户 2026-11-22）。
           (eikonal.editor.surface:document-surface-try-inline-object-newline pane)
           (let* ((caret (eikonal.editor.surface:document-surface-caret pane))
                  (split (and caret
                              (document-surface-list-item-split document caret))))
             (if split
                 ;; 列表项内回车：光标后的内容成为新的 :list-item（用户 2026-12-25）。
                 (progn
                   (%document-editor-apply-structural-edit session document split)
                   (%document-editor-after-edit pane))
                 (progn
                   (base:session-edit
                    session :insert-text
                    :range (doc:make-document-range caret caret)
                    :nodes (list (doc:make-line-break)))
                   (%document-editor-after-edit pane))))))))))

(defun %document-editor-caret-after-delete (document position)
  "删除从 POSITION 开始时，光标该落在哪里（行首 line-break 落到上一行行尾）。"
  (let ((index (doc:document-position-index position))
        (offset (doc:document-position-offset position)))
    (let ((node (and (< index (doc:document-node-count document))
                     (doc:document-node-at document index))))
      (cond
        ((and (>= index 1)
              node
              (eq (doc:node-kind node) :line-break))
         (let ((previous (doc:document-node-at document (1- index))))
           (if (and previous
                    (eq (doc:node-kind previous) :text))
               (doc:make-document-position
                (1- index) (length (doc:node-text previous)))
               (doc:make-document-position index 0))))
        ((and node (eq (doc:node-kind node) :text))
         (doc:make-document-position
          index (min offset (length (doc:node-text node)))))
        (t (doc:make-document-position index 0))))))

(defun %document-editor-kill-range (pane session range)
  (let* ((document (base:session-document session))
         (range (eikonal.editor.surface:%document-surface-normalize-range document range))
         (start (doc:document-range-start range))
         (nested-p (or (> (length (doc:document-position-path start)) 1)
                       (> (length (doc:document-position-path
                                       (doc:document-range-end range)))
                          1)))
         ;; 块内片段不能用 DOCUMENT-FRAGMENT（原语只接受根级边界）；kill ring
         ;; 存纯文本，删除仍走 session 的嵌套路径编辑。
         (value (if nested-p
                    (let ((text (eikonal.editor.surface:document-surface-range-plain-text
                                 document range)))
                      (when (plusp (length text))
                        (base:kill-ring-push text)
                        text))
                    (let ((fragment (doc:document-fragment document range)))
                      (base:kill-ring-push fragment)
                      fragment)))
         (caret-after (if nested-p
                          start
                          (%document-editor-caret-after-delete
                           document start))))
    (base:session-edit session :delete-text :range range)
    (base::%session-note-caret session caret-after)
    (%document-editor-after-edit pane)
    value))

(define-internal-command (com-document-editor-kill-region
                          :name "Kill document region"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-edit-at-caret-p pane))
      (let ((range (eikonal.editor.surface:document-surface-selection pane)))
        (when (and range (not (doc:range-empty-p range)))
          (%document-editor-kill-range pane session range))))))

(define-internal-command (com-document-editor-yank
                          :name "Yank into document"
                          :command-table document-editor)
    ()
  (clear-surface-yank)
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-edit-at-caret-p pane))
      (base:kill-ring-reset-index)
      (let ((fragment (yank-source-fragment)))
        (when fragment
          (yank-fragment-into-session
           session fragment :position (eikonal.editor.surface:document-surface-caret pane))
          (note-surface-yank session)
          (%document-editor-after-edit pane))))))

;;; ---------------------------------------------------------------------------
;;; 用户入口
;;; ---------------------------------------------------------------------------

(define-internal-command (com-show-document-editor
                          :name "Show document editor"
                          :command-table global-table)
    ()
  "Open the current buffer in an editable document window."
  (let ((buffer (current-buffer)))
    (if buffer
        (progn
          (eikonal.editor.surface:open-document-editor buffer)
          (display-message "Document editor 已打开：~a" (eikonal.clim.esa.utils:name buffer)))
        (display-message "当前没有缓冲区"))))

(define-user-command (show-document-editor :from com-show-document-editor
                      :name "Show document editor"
                      :command-table global-table)
    ()
  "用户入口：把当前缓冲区按可编辑 document 视图打开。")
