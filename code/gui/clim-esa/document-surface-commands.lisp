;;; 链接命令、命令表同步与只读导航/滚动命令。
;;; 命令表定义在 DOCUMENT-SURFACE.LISP（必须最先）。
(cl:in-package #:eikonal.editor.base)

(defun document-surface-inline-object-at-caret (pane)
  "PANE 光标处的行内对象及其节点；不是行内对象就给 NIL。

解析本身在 `INLINE-OBJECT-AT-POSITION`（行内对象协议的公共入口，跟 session 后端
无关）；这里只把「窗格光标 + session 文档」翻成它要的两个参数。"
  (let* ((session (and pane (document-surface-session pane)))
         (document (and session (base:session-document session)))
         (caret (and session
                     (base:view-state-caret (base:session-view-state session)))))
    (and document caret
         (inline-object-at-position document caret))))

(defun document-surface-move-caret-with-object (pane direction)
  "让行内对象先吃方向键；没吃才移动文本光标，落到对象上时让它接管。"
  (unless (document-surface-try-inline-object-move pane direction)
    (document-surface-move-caret pane direction)
    (document-surface-try-inline-object-enter pane direction)))

(defun document-surface-try-inline-object-enter (pane direction)
  "光标刚落到行内对象上时让它接管；吃掉时返回 T。

公式拿它实现「按方向键进入公式区域」（用户 2026-11-22）：光标从左边进来就落在第一个
格，从右边进来就落在最后一个格；离开仍由公式自己的边到边退出负责。链接/图片/嵌入文档
的默认实现什么都不做，仍是一个整体。"
  (multiple-value-bind (object node) (document-surface-inline-object-at-caret pane)
    (when (and object node
               (document-surface-object-editable-p pane node)
               (inline-object-enter object direction))
      (document-surface-refresh pane)
      t)))

(defun document-surface-try-inline-object-move (pane direction)
  "让 PANE 光标处的行内对象吃掉方向键；吃掉时返回 T。

对象自己移动焦点（公式在子式之间走）时，文档光标必须留在对象上；否则返回 NIL，
调用方继续执行普通的文本光标移动。"
  (multiple-value-bind (object node) (document-surface-inline-object-at-caret pane)
    (when (and object node
               (document-surface-object-editable-p pane node)
               (inline-object-move object direction))
      (document-surface-refresh pane)
      t)))

(defun document-surface-try-inline-object-extend-selection (pane direction)
  "让 PANE 光标处的行内对象吃掉 Shift+方向键；吃掉时返回 T。

公式用它把结构选区从当前格延伸一格（MI1 M3）；没有对象的页面仍走普通 document
选区。"
  (multiple-value-bind (object node) (document-surface-inline-object-at-caret pane)
    (when (and object node
               (document-surface-object-editable-p pane node)
               (inline-object-extend-selection object direction))
      (document-surface-refresh pane)
      t)))

(defun document-surface-open-link-at-point (&optional (pane (document-surface-current-pane)))
  "打开 PANE 光标处的链接/对象；没有 pane 或没有链接给 NIL。"
  (let* ((session (and pane (document-surface-session pane)))
         (document (and session (base:session-document session)))
         (caret (and session (base:view-state-caret (base:session-view-state session)))))
    (when (and document caret)
      (let ((link (link-value-at-position document caret)))
        (if link
            (progn (open-link link) t)
            (progn (mini:display-message "光标处没有链接。") nil))))))

(define-internal-command (com-document-surface-open-link
                          :name "Open link at point"
                          :command-table document-surface-table)
    ()
  "打开光标处的链接/对象。"
  (document-surface-open-link-at-point))

(bind-key 'document-surface-table '((#\c :control) (#\o :control))
          'com-document-surface-open-link)

(defun document-surface-command-table-designator (pane)
  (if (document-surface-editable-p pane)
      'document-editor
      'document-surface-table))

(defun %document-surface-command-table-designator-for-session (session)
  (if (%document-surface-session-editable-p session)
      'document-editor
      'document-surface-table))

(defun document-surface-sync-command-table (frame)
  "按 SESSION 的能力给 FRAME 选命令表：可编辑用 document-editor，否则只读表。

窗格还没造出来（make-application-frame 之后、adopt 之前）时用 frame 自己的
session，不要求 pane 已经存在。只在 frame run 之前调用：已经 graft 的 frame 换表
会触发菜单栏重建，离屏 frame 没有 port 时会报 NO-APPLICABLE-METHOD。"
  (when frame
    (let* ((pane (document-surface-pane-of-frame frame))
           (session (or (and pane (document-surface-session pane))
                        (document-surface-frame-session frame))))
      (when session
        (setf (eikonal.clim:frame-command-table frame)
              (or (ignore-errors
                    (document-editor-command-table-override frame))
                  (%document-surface-command-table-designator-for-session
                   session))))))
  frame)

(define-internal-command (com-document-surface-quit
                          :name "Quit document surface"
                          :command-table document-surface-table)
    ()
  (eikonal.clim:frame-exit eikonal.clim:*application-frame*))

(define-internal-command (com-document-surface-scroll-down
                          :name "Scroll document down"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-scroll pane 32))))

(define-internal-command (com-document-surface-scroll-up
                          :name "Scroll document up"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-scroll pane -32))))

(define-internal-command (com-document-surface-page-down
                          :name "Scroll document page down"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-page pane :down))))

(define-internal-command (com-document-surface-page-up
                          :name "Scroll document page up"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane (document-surface-page pane :up))))

(define-internal-command (com-document-surface-scroll-top
                          :name "Scroll document to top"
                          :command-table document-surface-table)
    ()
  "Home：光标到文档开头并滚到顶。只滚视图会把光标留在原处，下一次方向键又把视图
拽回光标（`DOCUMENT-SURFACE-GOTO-POSITION`）。"
  (let ((pane (document-surface-current-pane)))
    (when pane
      (document-surface-goto-position
       pane (eikonal.document:make-document-position 0 0) :direction :up))))

(define-internal-command (com-document-surface-scroll-bottom
                          :name "Scroll document to bottom"
                          :command-table document-surface-table)
    ()
  "End：光标到文档末尾并滚到底（同上的另一半）。"
  (let ((pane (document-surface-current-pane)))
    (when pane
      (let* ((session (document-surface-session pane))
             (document (and session (base:session-document session))))
        (when document
          (document-surface-goto-position
           pane (eikonal.document:document-end-position document)
           :direction :down))))))

(define-internal-command (com-document-surface-up
                          :name "Document caret up"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane
      (unless (document-surface-try-inline-object-move pane :up)
        (document-surface-move-caret pane :up)))))

(define-internal-command (com-document-surface-down
                          :name "Document caret down"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane
      (unless (document-surface-try-inline-object-move pane :down)
        (document-surface-move-caret pane :down)))))

(define-internal-command (com-document-surface-left
                          :name "Document caret left"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane
      (unless (document-surface-try-inline-object-move pane :left)
        (document-surface-move-caret pane :left)))))

(define-internal-command (com-document-surface-right
                          :name "Document caret right"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane
      (unless (document-surface-try-inline-object-move pane :right)
        ;; 光标在公式**前面**时，右移不能直接跨过整个对象落到它后面：
        ;; 那样会和左移出公式组成「前 ↔ 后」循环（用户 2026-11-24：
        ;; f(x)=123 在 f 前后/1 后面来回跳）。先让对象接管，进入第一个格。
        (unless (document-surface-try-inline-object-enter pane :right)
          (document-surface-move-caret pane :right))))))

(define-internal-command (com-document-surface-extend-selection
                          :name "Extend document selection"
                          :command-table document-surface-table)
    ((direction 'keyword :prompt "direction"))
  "Shift+方向键：没有选区锚点时先把锚点放在光标处，再按 DIRECTION 移动光标。

选区本身由 `DOCUMENT-SURFACE-SET-CARET` 从 mark..光标推出，所以这里只做两件事：
补锚点、走已有的移动命令（它同时负责软换行边界与只重画选区/光标）。"
  (let ((pane (document-surface-current-pane)))
    (when pane
      (unless (document-surface-try-inline-object-extend-selection pane direction)
        (unless (document-surface-mark pane)
          (document-surface-set-mark pane))
        (document-surface-move-caret pane direction)))))

(define-internal-command (com-document-surface-set-mark
                          :name "Set document selection mark"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane
      (document-surface-set-mark pane)
      (mini:display-message "选区锚点已设置"))))

(define-internal-command (com-document-surface-clear-mark
                          :name "Clear document selection"
                          :command-table document-surface-table)
    ()
  (let ((pane (document-surface-current-pane)))
    (when pane
      (document-surface-clear-mark pane)
      (document-surface-refresh pane))))

;;; ---------------------------------------------------------------------------
;;; 共享文本编辑层：buffer point 与 surface 光标的唯一同步点
;;; ---------------------------------------------------------------------------
;;;
;;; buffer backend 的编辑（`%SESSION-INSERT` / `%SESSION-DELETE`）作用在**缓冲区的
;;; point** 上，而 surface 的光标在 session 的 view state 里。两套表示在编辑前后必须
;;; 对齐，否则插字会插到 point 所在的位置（常常是上一次编辑留下的旧位置），而屏幕上
;;; 的光标在别处。CH1-D 会把光标收敛成一份；在那之前，所有共享编辑命令都先过这里。

(defun document-surface-sync-buffer-point (pane)
  "把 buffer backend 的 point 挪到 PANE 的 surface 光标处，返回 flat 偏移。

只对 buffer backend 做；tree/builder document 没有缓冲区 point。找不到光标/文档时
返回 NIL（调用方照常执行，session-edit 会自己报错）。"
  (let* ((session (document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (and session (document-surface-caret pane))))
    (when (and document caret)
      (let ((flat (document-surface-flat-position document caret)))
        (when (typep document 'eikonal.base:buffer)
          (let ((text (eikonal.document:document-plain-text document))
                (line 0) (column 0))
            (loop for index below (min flat (length text))
                  do (if (char= (char text index) #\Newline)
                         (progn (incf line) (setf column 0))
                         (incf column)))
            (ignore-errors
              (eikonal.text.editing:move-cursor-to-line
               (eikonal.text.editing:point document) line column))))
        flat))))
