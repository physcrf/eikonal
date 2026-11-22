;;; 审计：主编辑区的 document surface。
;;;
;;; T8d 之后主窗格从开窗起就是 surface（没有 text-pane + 视图层）。这里验证：
;;; txt/md 缓冲区的光标、选区、滚动能在 buffer backend 的 session 里往返，surface 里
;;; 编辑后能回到缓冲区的 point，line view（只读 session）仍是逃生口。
;;;
;;;   sbcl --non-interactive --load check-main-surface.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  ;; `.eikon` 的格式由 eikon 包注册；核心只留通用 tree document。
  (ql:quickload "eikonal.eikon" :silent t))

(defun make-buffer (&optional (text ""))
  (let ((buffer (eikonal.base:make-text-buffer-from-string text)))
    (eikonal.document:document-clear-undo-history buffer)
    buffer))

(defun text-mode-buffer (text)
  (let ((buffer (make-buffer text)))
    (eikonal.editor.base:set-buffer-mode
     buffer (eikonal.base:find-mode "text-mode") nil)
    buffer))

(defun markdown-buffer (text)
  (let ((buffer (make-buffer text)))
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.markdown" :silent t))
    (eikonal.editor.base:set-buffer-mode
     buffer (eikonal.base:find-mode "markdown-mode") nil)
    buffer))

(defun move-to (buffer line column)
  (eikonal.text.editing:move-cursor-to-line
   (eikonal.text.editing:point buffer) line column)
  buffer)

(defun set-mark (buffer line column)
  (let ((site (eikonal.text.editing:site buffer)))
    (eikonal.text.editing:move-cursor-to-line
     (eikonal.text.editing:point buffer) line column)
    (setf (eikonal.text.editing:mark site)
          (eikonal.text.editing:clone-cursor
           (eikonal.text.editing:point buffer)))
    (setf (eikonal.text.editing:mark-active-p site) t))
  buffer)

(defun surface-pane (frame)
  (eikonal.editor.base:document-surface-pane-of-frame frame))

(defun wait-frame-process (process &key (seconds 5))
  "等 frame 线程自己退出；不要 DESTROY-THREAD —— 在 SDL teardown 中途杀线程会
触发 C 侧 double free。等不到就让进程退出时统一收尾。"
  (loop repeat (round (* seconds 20))
        while (and process (bordeaux-threads:thread-alive-p process))
        do (sleep 0.05))
  process)

(defun escape-command-name (table)
  "TABLE（含继承）里真键盘 :ESCAPE 落到哪条命令，NIL 表示没绑定。

盯住「Esc 不退出编辑器」：SDL2 的编辑键只发键名、没有字符，所以用真键盘事件查，
不用 (#\\Escape) 那种字符手势。"
  (let* ((tbl (and table (ignore-errors (eikonal.clim:find-command-table table))))
         (event (make-instance 'eikonal.clim:key-press-event
                               :sheet nil :x 0 :y 0
                               :key-name :escape :key-character nil
                               :modifier-state 0))
         (item (and tbl
                    (ignore-errors
                      (eikonal.clim:find-keystroke-item event tbl :errorp nil)))))
    (and item
         (eq (eikonal.clim:command-menu-item-type item) :command)
         (first (eikonal.clim:command-menu-item-value item)))))

(defun session-caret-line-column (session)
  (let* ((document (eikonal.base:session-document session))
         (caret (eikonal.base:view-state-caret
                 (eikonal.base:session-view-state session))))
    (multiple-value-bind (line column)
        (eikonal.editor.base::document-position-line-column document caret)
      (values line column))))

;;; ---------------------------------------------------------------------------
;;; 1. txt：view state 迁移 + surface 编辑 + 回到 line view
;;; ---------------------------------------------------------------------------

(let* ((buffer (text-mode-buffer (format nil "alpha~%beta~%gamma~%")))
       (frame nil))
  (move-to buffer 1 2)
  (unwind-protect
       (progn
         (setf frame (eikonal.editor.base::open-buffer-in-document-surface buffer))
         (check "txt 能开进 document surface" (not (null frame)))
         (check "surface frame 是 document-editor"
                (typep frame 'eikonal.editor.base::document-editor))
         (let* ((pane (progn
                        (wait-until (lambda ()
                                      (let ((pane (surface-pane frame)))
                                        (and pane
                                             (eikonal.editor.base:document-surface-session
                                              pane)))))
                        (surface-pane frame)))
                (session (eikonal.editor.base:document-surface-session pane))
                (document (eikonal.base:session-document session)))
           (check "txt surface 的 backend 是 :buffer"
                  (eq (eikonal.base:session-backend session) :buffer))
           (check "txt surface 的 mode 是 text-mode"
                  (eq (eikonal.base:session-mode session)
                      (eikonal.base:find-mode "text-mode")))
           (multiple-value-bind (line column)
               (session-caret-line-column session)
             (check "光标行迁进 view state" (= line 1) (format nil "~d" line))
             (check "光标列迁进 view state" (= column 2) (format nil "~d" column)))
           ;; 在 surface 里从光标处插字：走 session-edit，buffer 是 truth。
           (eikonal.base:session-edit
            session :insert-text
            :range (eikonal.document:make-document-range
                    (eikonal.base:view-state-caret
                     (eikonal.base:session-view-state session))
                    (eikonal.base:view-state-caret
                     (eikonal.base:session-view-state session)))
            :nodes "X")
           (check "surface 编辑写回 buffer"
                  (string= (eikonal.base:buffer-text buffer)
                           (format nil "alpha~%beXta~%gamma~%")))
           ;; 回到 line view：point 跟着 session 光标。
           (eikonal.editor.base::return-buffer-from-document-surface frame)
           (setf frame nil)
           (check "回 line view 后 point 行同步"
                  (= (eikonal.text.editing:cursor-line-number
                      (eikonal.text.editing:point buffer))
                     1))
           (check "回 line view 后 point 列同步"
                  (= (eikonal.text.editing:cursor-column
                      (eikonal.text.editing:point buffer))
                     3))))
    (when frame
      (ignore-errors (eikonal.clim:frame-exit frame)))
    (sleep 0.5)))

;;; ---------------------------------------------------------------------------
;;; 1b. 行尾（LINE-BREAK 上的位置）回 line view
;;; ---------------------------------------------------------------------------

(let* ((buffer (text-mode-buffer (format nil "one~%two~%")))
       (frame nil))
  (unwind-protect
       (progn
         (setf frame (eikonal.editor.base::open-buffer-in-document-surface buffer))
         (let* ((pane (progn
                        (wait-until (lambda ()
                                      (let ((pane (surface-pane frame)))
                                        (and pane
                                             (eikonal.editor.base:document-surface-session
                                              pane)))))
                        (surface-pane frame))))
           ;; 行尾就是 LINE-BREAK 上的位置（C-e 停下的地方）。
           (eikonal.editor.base:document-surface-set-caret
            pane (eikonal.base:document-line-column-position buffer 0 3))
           (eikonal.editor.base::return-buffer-from-document-surface frame)
           (setf frame nil)
           (check "行尾回 line view 不跳到下一行"
                  (= (eikonal.text.editing:cursor-line-number
                      (eikonal.text.editing:point buffer))
                     0))
           (check "行尾回 line view 的列是本行行尾"
                  (= (eikonal.text.editing:cursor-column
                      (eikonal.text.editing:point buffer))
                     3))))
    (when frame
      (ignore-errors (eikonal.clim:frame-exit frame)))
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------
;;; 2. 选区迁移
;;; ---------------------------------------------------------------------------

(let* ((buffer (text-mode-buffer (format nil "one two three~%")))
       (frame nil))
  (set-mark buffer 0 0)
  (move-to buffer 0 7)
  (unwind-protect
       (progn
         (setf frame (eikonal.editor.base::open-buffer-in-document-surface buffer))
         (let* ((pane (progn
                        (wait-until (lambda ()
                                      (let ((pane (surface-pane frame)))
                                        (and pane
                                             (eikonal.editor.base:document-surface-session
                                              pane)))))
                        (surface-pane frame)))
                (session (eikonal.editor.base:document-surface-session pane))
                (selection (eikonal.base:view-state-selection
                            (eikonal.base:session-view-state session))))
           (check "mark 活动时选区迁进 view state" (not (null selection)))
           (when selection
             (check "选区覆盖 one two"
                    (string= (eikonal.document:document-fragment-plain-text
                              (eikonal.document:document-fragment
                               (eikonal.base:session-document session)
                               selection))
                             "one two")))))
    (when frame
      (ignore-errors (eikonal.editor.base::return-buffer-from-document-surface frame)))
    (sleep 0.5)))

;;; ---------------------------------------------------------------------------
;;; 3. Markdown 也能进 surface；源码仍是 buffer
;;; ---------------------------------------------------------------------------

(let* ((buffer (markdown-buffer (format nil "# Title~%body~%")))
       (frame nil))
  (move-to buffer 1 0)
  (unwind-protect
       (progn
         (setf frame (eikonal.editor.base::open-buffer-in-document-surface buffer))
         (check "Markdown 能开进 document surface" (not (null frame)))
         (let* ((pane (progn
                        (wait-until (lambda ()
                                      (let ((pane (surface-pane frame)))
                                        (and pane
                                             (eikonal.editor.base:document-surface-session
                                              pane)))))
                        (surface-pane frame)))
                (session (eikonal.editor.base:document-surface-session pane)))
           (check "Markdown surface 的 mode 是 markdown-mode"
                  (eq (eikonal.base:session-mode session)
                      (eikonal.base:find-mode "markdown-mode")))
           (check "Markdown surface 的 backend 是 :buffer"
                  (eq (eikonal.base:session-backend session) :buffer))))
    (when frame
      (ignore-errors (eikonal.editor.base::return-buffer-from-document-surface frame)))
    (sleep 0.5)))

;;; ---------------------------------------------------------------------------
;;; 4. surface 里的 C-x C-s 对 buffer 也走 save-buffer-file
;;; ---------------------------------------------------------------------------

(let* ((path (merge-pathnames "eikonal-main-surface.txt"
                              (uiop:temporary-directory)))
       (buffer (text-mode-buffer (format nil "before~%"))))
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string (format nil "before~%") out))
  (setf (eikonal.esclados.buffer:filepath buffer) path
        (eikonal.esclados.buffer:file-write-time buffer) (file-write-date path))
  (eikonal.base:note-buffer-saved buffer)
  (move-to buffer 0 0)
  (let ((frame (eikonal.editor.base::open-buffer-in-document-surface buffer)))
    (unwind-protect
         (let* ((pane (progn
                        (wait-until (lambda ()
                                      (let ((pane (surface-pane frame)))
                                        (and pane
                                             (eikonal.editor.base:document-surface-session
                                              pane)))))
                        (surface-pane frame)))
                (session (eikonal.editor.base:document-surface-session pane)))
           (eikonal.base:session-edit
            session :insert-text
            :range (eikonal.document:make-document-range
                    (eikonal.base:view-state-caret
                     (eikonal.base:session-view-state session))
                    (eikonal.base:view-state-caret
                     (eikonal.base:session-view-state session)))
            :nodes "after ")
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.editor.base::com-document-editor-save))
           (let ((file-text (with-open-file (in path :external-format :utf-8)
                              (let ((text (make-string (file-length in))))
                                (read-sequence text in)
                                text))))
             (check "surface 的 C-x C-s 写回 buffer 文件"
                    (string= file-text (format nil "after before~%"))
                    (format nil "~s" file-text))))
      (ignore-errors (eikonal.editor.base::return-buffer-from-document-surface frame))
      (ignore-errors (delete-file path))
      (sleep 0.5))))

;;; ---------------------------------------------------------------------------
;;; 5. 主 frame 的当前窗格临时切到 surface，再切回 line view
;;; ---------------------------------------------------------------------------

(let* ((frame (eikonal.clim:make-application-frame
               'eikonal.editor.base::eikonal))
       (process (eikonal.clim.sys:make-process
                 (lambda () (eikonal.clim:run-frame-top-level frame))
                 :name "audit main surface")))
  (unwind-protect
       (progn
         (wait-until (lambda () (eikonal.editor.base::editor-window frame)))
         (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes frame))))
         (sleep 0.5)
         (let* ((window (eikonal.editor.base::editor-window frame))
                (buffer (eikonal.editor.base::window-buffer window))
                (old-table (eikonal.clim:frame-command-table frame)))
           ;; T8d：主窗格从创建起就是 document surface（不再有 text-pane + 视图）。
           (check "主 frame 初始窗格是 document surface"
                  (typep window 'eikonal.editor.base:document-surface-pane))
           (check "初始 session 可编辑且显示同一块缓冲区"
                  (and (eikonal.editor.base:document-surface-editable-p window)
                       (eq (eikonal.editor.base:document-surface-document window)
                           buffer)))
           (eikonal.text.editing:insert-items
            (eikonal.text.editing:point buffer) "hello main")
           (eikonal.editor.base:set-buffer-mode
            buffer (eikonal.base:find-mode "text-mode") frame)
           (eikonal.text.editing:move-cursor-to-line
            (eikonal.text.editing:point buffer) 0 5)
           ;; 内存 txt 缓冲区没有文件，不触发默认 auto；这里显式切。
           (let ((surface (eikonal.editor.base::open-main-document-surface frame)))
             (check "主 frame 切出 document surface"
                    (typep surface 'eikonal.editor.base:document-surface-pane))
             (check "主 frame 的 editor-window 变成 surface"
                    (eq (eikonal.editor.base::editor-window frame) surface))
             (check "surface 窗格能回答它显示的缓冲区"
                    (eq (eikonal.editor.base::buffer-of-pane surface) buffer))
             (check "主 frame 命令表切到 main surface 表"
                    (not (eq (eikonal.clim:frame-command-table frame)
                             old-table)))
             ;; surface 分窗：同一 session 的第二块 surface。
             (let ((second (eikonal.editor.base::split-window-in-frame
                            frame :horizontal
                            (eikonal.editor.base::editor-window frame))))
               (check "surface 能分窗"
                      (typep second 'eikonal.editor.base:document-surface-pane))
               (check "surface 分窗后有两块窗格"
                      (= (length (eikonal.esclados.frame:windows frame)) 2))
               (check "surface 分窗有独立 session"
                      (not (eq (eikonal.editor.base:document-surface-session second)
                               (eikonal.editor.base:document-surface-session surface))))
               (let ((primary (eikonal.editor.base:document-surface-session surface))
                     (extra (eikonal.editor.base:document-surface-session second)))
                 ;; T8d：主窗格开局就是 surface，光标在 surface 的 view state 里；
                 ;; 上面只动了 cluffer 的 point，这里把主 surface 的光标也摆到列 5。
                 (setf (eikonal.base:view-state-caret
                        (eikonal.base:session-view-state primary))
                       (eikonal.document:make-document-position 0 5)
                       (eikonal.base:view-state-caret
                        (eikonal.base:session-view-state extra))
                       (eikonal.document:make-document-position 0 0))
                 (check "surface 分窗光标各自独立"
                        (= (eikonal.document:document-position-offset
                            (eikonal.base:view-state-caret
                             (eikonal.base:session-view-state primary)))
                           5)))
               ;; 真实分窗上的每窗 undo：两块 surface 共享 document，但各有
               ;; local 栈；后编辑的窗格必须先撤，另一块不能越权。
               (let* ((primary-session
                        (eikonal.editor.base:document-surface-session surface))
                      (extra-session
                        (eikonal.editor.base:document-surface-session second))
                      (primary-caret
                        (eikonal.base:view-state-caret
                         (eikonal.base:session-view-state primary-session)))
                      (start (eikonal.document:make-document-position 0 0)))
                 (eikonal.base:session-edit
                  primary-session :insert-text
                  :range (eikonal.document:make-document-range
                          primary-caret primary-caret)
                  :nodes "P")
                 (eikonal.base:session-edit
                  extra-session :insert-text
                  :range (eikonal.document:make-document-range start start)
                  :nodes "E")
                 (check "分窗两块 surface 的编辑写回同一 document"
                        (string= (eikonal.base:buffer-text buffer)
                                 "EhelloP main")
                        (eikonal.base:buffer-text buffer))
                 (check "分窗后编辑的窗格不能先撤别的窗格"
                        (null (eikonal.base:session-undo primary-session)))
                 (check "分窗后编辑的窗格能撤自己的编辑"
                        (and (eikonal.base:session-undo extra-session)
                             (string= (eikonal.base:buffer-text buffer)
                                      "helloP main")))
                 (check "分窗另一块随后能撤自己的编辑"
                        (and (eikonal.base:session-undo primary-session)
                             (string= (eikonal.base:buffer-text buffer)
                                      "hello main")))
                 ;; 分窗 undo 会移动 session 光标；后续用例假设主 surface 的
                 ;; 光标仍在初始的 offset 5，这里显式还原。
                 (setf (eikonal.base:view-state-caret
                        (eikonal.base:session-view-state primary-session))
                       (eikonal.document:make-document-position 0 5)))
               (check "surface 分窗记在 frame 上"
                      (= (length (eikonal.editor.base::frame-main-surface-extra-panes
                                  frame))
                         1))
               ;; 当前在主 surface 上：C-M-1 只留它。
               (eikonal.editor.base::delete-other-windows-in-frame frame surface)
               (check "C-M-1 只留主 surface"
                      (and (null (eikonal.editor.base::frame-main-surface-extra-panes
                                  frame))
                           (= (length (eikonal.esclados.frame:windows frame)) 1)))
               ;; 再分一次，C-M-0 关分窗。
               (let ((again (eikonal.editor.base::split-window-in-frame
                             frame :horizontal
                             (eikonal.editor.base::editor-window frame))))
                 (eikonal.editor.base::delete-window-in-frame frame again)
                 (check "C-M-0 能关掉分窗 surface"
                        (and (null
                              (eikonal.editor.base::frame-main-surface-extra-panes
                               frame))
                             (= (length
                                 (eikonal.esclados.frame:windows frame))
                                1))))
               ;; 再分一次，验证回 line view 时也会清理。
               (eikonal.editor.base::split-window-in-frame
                frame :horizontal (eikonal.editor.base::editor-window frame)))
             (let* ((session (eikonal.editor.base::frame-main-surface-session frame))
                    (caret (eikonal.base:view-state-caret
                            (eikonal.base:session-view-state session))))
               (check "主 frame surface 的光标迁进 view state"
                      (and (= (eikonal.document:document-position-index caret) 0)
                           (= (eikonal.document:document-position-offset caret) 5)))
               (eikonal.base:session-edit
                session :insert-text
                :range (eikonal.document:make-document-range caret caret)
                :nodes "X"))
             (check "主 frame surface 里编辑写回 buffer"
                    (string= (eikonal.base:buffer-text buffer) "helloX main"))
             ;; 非 ASCII（IME 提交）也走 session：unbound hook + 插入命令。
             (setf (eikonal.editor.base::frame-chat-input-active frame) nil)
             (let ((command
                     (eikonal.esclados.command-processor:command-for-unbound-gestures
                      frame (list #\中))))
               ;; 编辑区收着时 PRESENT-WINDOW 指向输入框；非 ASCII 字符与编辑区
             ;; 共用 COM-DOCUMENT-EDITOR-INSERT（它作用于焦点 session）。
             (check "surface 上的非 ASCII 字符路由到共享插入命令"
                    (eq (first command)
                        'eikonal.editor.base::com-document-editor-insert)))
             ;; CH1-B 之后 COM-DOCUMENT-EDITOR-INSERT 作用于**焦点 session**：
             ;; 编辑区收着时 PRESENT-WINDOW 是输入框，字不会写进主 buffer。要验
             ;; 主 surface 的写入，就把编辑区打开、焦点交给它。
             (eikonal.editor.base::set-editor-visible frame t)
             (sleep 0.3)
             (setf (eikonal.editor.base::focus-target frame) :editor)
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.base::com-document-editor-insert #\中))
             (check "非 ASCII 字符写回 buffer"
                    (search "中" (eikonal.base:buffer-text buffer))
                    (format nil "~s" (eikonal.base:buffer-text buffer)))
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.base::com-document-editor-undo))
             (check "非 ASCII 插入可撤销"
                    (string= (eikonal.base:buffer-text buffer) "helloX main"))
             ;; undo 直接改 session 的 view-state caret；point 必须跟着走，
             ;; 否则模式行/搜索读到的是旧位置。
             (let* ((session (eikonal.editor.base::frame-main-surface-session frame))
                    (document (eikonal.base:session-document session))
                    (pane (eikonal.editor.base::frame-main-surface-pane frame)))
               (multiple-value-bind (caret-line)
                   (eikonal.editor.base::document-position-line-column
                    document (eikonal.editor.base:document-surface-caret pane))
                 (check "undo 后 caret 行 == buffer point 行"
                        (= caret-line (eikonal.editor.base::current-line-number buffer))
                        (format nil "caret=~s point=~s"
                                caret-line
                                (eikonal.editor.base::current-line-number buffer)))))
             ;; redo 也走同一个 session setter；再 undo 回原文，后面的搜索假设不变。
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.base::com-document-editor-redo))
             (check "redo 把中写回来"
                    (search "中" (eikonal.base:buffer-text buffer))
                    (format nil "~s" (eikonal.base:buffer-text buffer)))
             (let* ((session (eikonal.editor.base::frame-main-surface-session frame))
                    (document (eikonal.base:session-document session))
                    (pane (eikonal.editor.base::frame-main-surface-pane frame)))
               (multiple-value-bind (caret-line)
                   (eikonal.editor.base::document-position-line-column
                    document (eikonal.editor.base:document-surface-caret pane))
                 (check "redo 后 caret 行 == buffer point 行"
                        (= caret-line (eikonal.editor.base::current-line-number buffer))
                        (format nil "caret=~s point=~s"
                                caret-line
                                (eikonal.editor.base::current-line-number buffer)))))
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.base::com-document-editor-undo))
             (check "再 undo 回到原文"
                    (string= (eikonal.base:buffer-text buffer) "helloX main"))
             ;; 收回编辑区，后面的检查按「只聊天」布局继续。
             (eikonal.editor.base::set-editor-visible frame nil)
             (sleep 0.3)
             ;; 搜索：纯文本偏移 ↔ document 位置。
             (let* ((session (eikonal.editor.base::frame-main-surface-session frame))
                    (search-text
                      (eikonal.document:document-plain-text
                       (eikonal.base:session-document session)))
                    (offset (eikonal.editor.base::isearch-search-forward
                             search-text "main" 0)))
               (check "surface 搜索找得到 main"
                      (eql offset 7)
                      (format nil "~s" offset))
               (when offset
                 (let ((position
                         (eikonal.editor.base::document-surface-position-from-flat
                          (eikonal.base:session-document session) offset)))
                   (check "surface 搜索偏移映射回 document 位置"
                          (and (= (eikonal.document:document-position-index
                                   position)
                                  0)
                               (= (eikonal.document:document-position-offset
                                   position)
                                  7))))))
             ;; M-w（document surface 选区复制）→ C-y（surface yank）。
             ;; 先复制整行，端点正好落在行尾（fragment 边界归一化）。
             (eikonal.editor.base:document-surface-set-selection
              surface
              (eikonal.document:make-document-range
               (eikonal.document:make-document-position 0 0)
               (eikonal.document:make-document-position 0 11)))
             (check "surface 复制整行（行尾端点）"
                    (let ((fragment (eikonal.editor.base:document-surface-copy
                                     surface)))
                      (and fragment
                           (string= (eikonal.document:document-fragment-plain-text
                                     fragment)
                                    "helloX main"))))
             (eikonal.editor.base:document-surface-set-selection
              surface
              (eikonal.document:make-document-range
               (eikonal.document:make-document-position 0 0)
               (eikonal.document:make-document-position 0 5)))
             (eikonal.editor.base:document-surface-copy surface)
             (eikonal.editor.base:document-surface-set-caret
              surface (eikonal.document:make-document-position 0 6))
             ;; 剪贴板读成空：这条验的是「C-y 用 kill ring」，别让审计机的真实
             ;; 剪贴板内容把它带偏（C-y 现在会优先「环里没有」的外部文本）。
             (let ((eikonal.clim:*application-frame* frame)
                   (eikonal.editor.base::*clipboard-text-provider* (lambda () nil)))
               (eikonal.editor.base::com-main-surface-yank))
             (check "surface 里 M-w / C-y 走 kill ring"
                    (string= (eikonal.base:buffer-text buffer)
                             "helloXhello main")
                    (format nil "~s" (eikonal.base:buffer-text buffer)))
             ;; 用户 2026-11-16：编辑面板里的 Esc 走焦点分派（实际动作是开/收聊天面板，
             ;; 不是回 line view，更不是退出）。具体动作由 COM-FOCUS-ESCAPE 决定。
             (check "编辑面板的 Esc 走焦点分派"
                    (let ((table (eikonal.editor.base::%focus-target-editor-table
                                  frame (eikonal.clim:frame-command-table frame))))
                      (and (eq table
                               (eikonal.clim:find-command-table
                                'eikonal.editor.base::main-document-surface-table))
                           (eq (escape-command-name table)
                               'eikonal.editor.base::com-focus-escape))))
             (eikonal.editor.base::return-main-document-surface frame)
             (check "主 frame 回 line view（同一块 surface 换只读 session）"
                    (and (eikonal.editor.base::frame-main-surface-line-view-p frame)
                         (typep (eikonal.editor.base::frame-main-surface-pane frame)
                                'eikonal.editor.base:document-surface-pane)))
             (check "回 line view 后光标从头开始"
                    (zerop (eikonal.document:document-position-offset
                            (eikonal.editor.base:document-surface-caret
                             (eikonal.editor.base::frame-main-surface-pane frame)))))
             ;; 这里验的是 RETURN-MAIN-DOCUMENT-SURFACE 把 frame 的命令表换成 line view
             ;; 自己的表；焦点在聊天输入框时 find-applicable-command-table 会返回输入框那张
             ;; 表，与这条无关，所以直接看 frame 自己那张。
             (check "回 line view 后命令表是 line view 表"
                    (eq (eikonal.clim:frame-command-table frame)
                        (eikonal.clim:find-command-table
                         'eikonal.editor.base::main-line-view-table)))
             ;; 用户 2026-11-16 报的「Esc 连按三次退出」：line view 的 Esc 曾经落到
             ;; COM-DOCUMENT-SURFACE-QUIT（FRAME-EXIT），第二下就把 eikonal 关掉。
             ;; 现在 line view 的 Esc 是「回可编辑 surface」，而且焦点表（真正查表的那个
             ;; 答案）与 frame 表都必须是它。
             (check "line view 的 Esc 走焦点分派（不是退出 eikonal）"
                    (eq (escape-command-name
                         (eikonal.clim:frame-command-table frame))
                        'eikonal.editor.base::com-focus-escape))
             (check "line view 的焦点命令表 Esc 也不退出 eikonal"
                    (let ((table (eikonal.editor.base::%focus-target-editor-table
                                  frame (eikonal.clim:frame-command-table frame))))
                      (and (eq table
                               (eikonal.clim:find-command-table
                                'eikonal.editor.base::main-line-view-table))
                           (eq (escape-command-name table)
                               'eikonal.editor.base::com-focus-escape))))
             ;; 不只是查绑定：真的走一次 COM-FOCUS-ESCAPE，确认 line view 的 Esc
             ;; 回到可编辑 surface，而不是退出 frame。
             (check "line view 的 Esc 实际回到可编辑 surface"
                    (progn
                      ;; line view 必须真的显示在编辑区里，Esc 才有「回到 surface」的
                      ;; 语义；先把编辑区放出来并把焦点交给它。
                      (eikonal.editor.base::set-editor-visible frame t)
                      (sleep 0.2)
                      (setf (eikonal.editor.base::focus-target frame) :editor)
                      (let ((eikonal.clim:*application-frame* frame))
                        (eikonal.editor.base::com-focus-escape))
                      (not (eikonal.editor.base::frame-main-surface-line-view-p frame))))
             ;; 后面的检查仍按「只聊天」布局 + line view 的假设走，切回去。
             (eikonal.editor.base::return-main-document-surface frame)
             (eikonal.editor.base::set-editor-visible frame nil)
             (sleep 0.2)
             (check "回 line view 后主 surface 槽仍指着那块窗格"
                    (typep (eikonal.editor.base::frame-main-surface-pane frame)
                           'eikonal.editor.base:document-surface-pane))
             (check "回 line view 后分窗 surface 清掉"
                    (and (null (eikonal.editor.base::frame-main-surface-extra-panes
                                frame))
                         (= (length (eikonal.esclados.frame:windows frame)) 1)))
             (check "用户回 line view 后 auto 关闭"
                    (not (eikonal.editor.base::frame-main-surface-auto-p frame)))
             (eikonal.editor.base::show-buffer buffer frame)
             (check "auto 关闭后 show-buffer 留在 line view"
                    (eikonal.editor.base::frame-main-surface-line-view-p frame))
             ;; 没文件但名字普通的用户缓冲区也默认走 surface。
             (setf (eikonal.esclados.utils:name buffer) "notes"
                   (eikonal.editor.base::frame-main-surface-auto-p frame) t)
             (eikonal.editor.base::show-buffer buffer frame)
             (check "普通命名内存缓冲区默认走 surface"
                    (not (null (eikonal.editor.base::frame-main-surface-pane
                                frame))))
             (eikonal.editor.base::return-main-document-surface frame)
             (check "内存缓冲区回 line view（同一块 surface 换只读 session）"
                    (and (eikonal.editor.base::frame-main-surface-line-view-p frame)
                         (let ((session
                                 (eikonal.editor.base:document-surface-session
                                  (eikonal.editor.base::frame-main-surface-pane
                                   frame))))
                           (and session
                                (eikonal.base:session-read-only-p session)))))
             ;; 额外 surface 上按 C-M-1：提升它、摘掉主 surface。
             (let* ((again (eikonal.editor.base::open-main-document-surface frame))
                    (second (eikonal.editor.base::split-window-in-frame
                             frame :horizontal
                             (eikonal.editor.base::editor-window frame))))
               (declare (ignore again))
               (eikonal.editor.base::delete-other-windows-in-frame frame second)
               (check "C-M-1 把额外 surface 提升为主"
                      (eq (eikonal.editor.base::frame-main-surface-pane frame)
                          second))
               (check "C-M-1 后只剩一块窗格"
                      (= (length (eikonal.esclados.frame:windows frame)) 1)
                      (format nil "~s extras=~s main=~s"
                              (eikonal.esclados.frame:windows frame)
                              (eikonal.editor.base::frame-main-surface-extra-panes frame)
                              (eikonal.editor.base::frame-main-surface-pane frame)))
               (eikonal.editor.base::return-main-document-surface frame)
               (check "提升后的 surface 能回 line view"
                      (and (eikonal.editor.base::frame-main-surface-line-view-p frame)
                           (plusp (eikonal.document:document-node-count
                                   (eikonal.base:session-document
                                    (eikonal.editor.base:document-surface-session
                                     (eikonal.editor.base::frame-main-surface-pane
                                      frame)))))))))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.5)
    (ignore-errors (wait-frame-process process))))

;;; ---------------------------------------------------------------------------
;;; 6. 打开 txt 文件默认走 surface（不是只对内存缓冲区）
;;; ---------------------------------------------------------------------------

(let* ((path (merge-pathnames "eikonal-main-surface-default.txt"
                              (uiop:temporary-directory)))
       (frame (eikonal.clim:make-application-frame
               'eikonal.editor.base::eikonal))
       (process (eikonal.clim.sys:make-process
                 (lambda () (eikonal.clim:run-frame-top-level frame))
                 :name "audit main surface default")))
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (write-string (format nil "from file~%") out))
  (unwind-protect
       (progn
         (wait-until (lambda () (eikonal.editor.base::editor-window frame)))
         (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes frame))))
         (sleep 0.5)
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::open-path (namestring path)))
         (let ((surface (eikonal.editor.base::frame-main-surface-pane frame)))
           (check "打开 .txt 默认切到 surface" (not (null surface)))
           (when surface
             (let ((buffer (eikonal.editor.base::buffer-of-pane surface)))
               (check "打开的 .txt 在 text-mode"
                      (eq (eikonal.base:buffer-mode buffer)
                          (eikonal.base:find-mode "text-mode")))
               (check "打开的 .txt 正文进了 surface"
                      (string= (eikonal.base:buffer-text buffer)
                               (format nil "from file~%")))))
           (let* ((source (eikonal.editor.base::return-main-document-surface frame))
                  (line-session
                    (eikonal.editor.base:document-surface-session
                     (eikonal.editor.base::frame-main-surface-pane frame))))
             (check "打开文件后 Esc 能回 line view（同一块 surface 换只读 session）"
                    (and (eikonal.editor.base::frame-main-surface-line-view-p frame)
                         (typep (eikonal.editor.base::frame-main-surface-pane frame)
                                'eikonal.editor.base:document-surface-pane)))
             (check "line view 的 session 是只读的"
                    (and line-session
                         (eikonal.base:session-read-only-p line-session)))
             (check "line view 显示的就是原缓冲区（不再复制源码镜像）"
                    (and line-session
                         (eq (eikonal.base:session-document line-session) source)))
             (check "line view 正文与文件一致"
                    (string= (eikonal.document:document-plain-text
                              (eikonal.base:session-document line-session))
                             (format nil "from file~%")))
             ;; 从源码缓冲区切回 surface：应恢复原 buffer。
             (let ((pane (eikonal.editor.base::open-main-document-surface frame)))
               (check "从 line view 能切回 surface"
                      (typep pane 'eikonal.editor.base:document-surface-pane))
               (when pane
                 (let ((session (eikonal.editor.base:document-surface-session pane)))
                   (check "切回的是可编辑 session、同一个缓冲区"
                          (and (not (eikonal.base:session-read-only-p session))
                               (eq (eikonal.base:session-document session)
                                   source)))))))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.5)
    (ignore-errors (wait-frame-process process))
    (ignore-errors (delete-file path))))

;;; ---------------------------------------------------------------------------
;;; 6b. surface 的滚动带回 line view
;;; ---------------------------------------------------------------------------

(let* ((text (with-output-to-string (out)
               (dotimes (i 80) (format out "line ~d~%" i))))
       (buffer (make-buffer text))
       (frame (eikonal.clim:make-application-frame
               'eikonal.editor.base::eikonal))
       (process (eikonal.clim.sys:make-process
                 (lambda () (eikonal.clim:run-frame-top-level frame))
                 :name "audit main surface scroll")))
  (unwind-protect
       (progn
         (wait-until (lambda () (eikonal.editor.base::editor-window frame)))
         (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes frame))))
         (sleep 0.5)
         (eikonal.editor.base:set-buffer-mode
          buffer (eikonal.base:find-mode "text-mode") frame)
         (setf (eikonal.esclados.utils:name buffer) "long")
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::show-buffer buffer frame))
         (let* ((surface (eikonal.editor.base::frame-main-surface-pane frame))
                (session (eikonal.editor.base:document-surface-session surface)))
           (check "长文本缓冲区能进 surface" (not (null surface)))
           (setf (eikonal.base:view-state-scroll
                  (eikonal.base:session-view-state session))
                 120)
           (eikonal.editor.base::return-main-document-surface frame)
           (let* ((pane (eikonal.editor.base::frame-main-surface-pane frame))
                  (line-session
                    (and pane (eikonal.editor.base:document-surface-session pane))))
             (check "line view 换 session 后滚动从头开始"
                    (and line-session
                         (eikonal.base:session-read-only-p line-session)
                         (zerop (or (eikonal.base:view-state-scroll
                                     (eikonal.base:session-view-state line-session))
                                    0)))))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.5)
    (ignore-errors (wait-frame-process process))))

;;; ---------------------------------------------------------------------------
;;; 7. .eikon 在主窗格里用 tree session（对象不进 Cluffer）
;;; ---------------------------------------------------------------------------

(let* ((path (merge-pathnames "eikonal-main-surface.eikon"
                              (uiop:temporary-directory)))
       (page (eikonal.base:document
              "hello eikon" :line
              ;; 缺包对象的页面：形式保留为占位（装不了的包名才不会被解析回真实对象）。
              (eikonal.document:make-foreign-object
               "eikonal.nosuch:make-thing"
               "(eikonal.nosuch:make-thing \"site\")")))
       (source (eikonal.eikon:eikon-document-from-page page :path path))
       (frame (eikonal.clim:make-application-frame
               'eikonal.editor.base::eikonal))
       (process (eikonal.clim.sys:make-process
                 (lambda () (eikonal.clim:run-frame-top-level frame))
                 :name "audit main eik surface")))
  (eikonal.eikon:eikon-document-save source)
  (unwind-protect
       (progn
         (wait-until (lambda () (eikonal.editor.base::editor-window frame)))
         (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes frame))))
         (sleep 0.5)
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::open-path (namestring path)))
         (let* ((surface (eikonal.editor.base::frame-main-surface-pane frame))
                (session (and surface
                              (eikonal.editor.base:document-surface-session
                               surface))))
           (check ".eikon 在主窗格里切出 surface" (not (null surface)))
           (check ".eikon 主窗格 session 用 eikon-mode"
                  (eq (eikonal.base:session-mode session)
                      (eikonal.base:find-mode "eikon-mode")))
           (check ".eikon 主窗格 session 用 :tree backend"
                  (eq (eikonal.base:session-backend session) :tree))
           ;; tree surface 也能分窗：同 document、独立 session。
           (let ((second (eikonal.editor.base::split-window-in-frame
                          frame :horizontal
                          (eikonal.editor.base::editor-window frame))))
             (check ".eikon tree surface 能分窗"
                    (typep second 'eikonal.editor.base:document-surface-pane))
             (check ".eikon 分窗用独立 session、同一 document"
                    (let ((second-session
                            (eikonal.editor.base:document-surface-session
                             second)))
                      (and (not (eq second-session session))
                           (eq (eikonal.base:session-document second-session)
                               (eikonal.base:session-document session))))))
           (let ((document (eikonal.base:session-document session)))
             (let ((node (eikonal.document:document-node-at document 2)))
               (let ((object (eikonal.document:node-object node)))
                 (check ".eikon 主窗格保住缺包占位对象"
                        (eq (eikonal.document:document-object-kind object)
                            :foreign))))
             (eikonal.base:session-edit
              session :insert-text
              :range (eikonal.document:make-document-range
                      (eikonal.document:make-document-position 0 5)
                      (eikonal.document:make-document-position 0 5))
              :nodes "X")
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.base::com-document-editor-save)))
           (let* ((saved (eikonal.eikon:eikon-document-load path))
                  (saved-text (eikonal.document:document-plain-text saved)))
             (check ".eikon 主窗格 C-x C-s 写回文件"
                    (search "helloX eikon" saved-text)
                    (format nil "~s" saved-text)))
           ;; 系统剪贴板：C-M-y / C-y 在 tree 文档里也要落到光标处（2026-11-17）。
           ;; 命令体直接调用：EXECUTE-FRAME-COMMAND 在审计线程里只排队，看不到效果；
           ;; *ESCLADOS-INSTANCE* 是命令循环给 PRESENT-WINDOW 的绑定。
           (let ((eikonal.clim:*application-frame* frame)
                 (eikonal.editor.base::*clipboard-text-provider*
                   (lambda () "CLIP-TEXT"))
                 (eikonal.base::*kill-ring* nil)
                 (document (eikonal.base:session-document session)))
             (setf (eikonal.editor.base::focus-target frame) :editor)
             (eikonal.editor.base:document-surface-set-caret
              (eikonal.editor.base::frame-main-surface-pane frame)
              (eikonal.document:document-end-position document))
             (let ((eikonal.esclados.frame:*esclados-instance* frame))
               (eikonal.editor.base::com-paste-clipboard))
             (check ".eikon tree 文档里 C-M-y 粘上系统剪贴板文本"
                    (search "CLIP-TEXT"
                            (eikonal.document:document-plain-text document))
                    (format nil "~s" (eikonal.document:document-plain-text document)))
             (eikonal.editor.base:document-surface-set-caret
              (eikonal.editor.base::frame-main-surface-pane frame)
              (eikonal.document:document-end-position document))
             (let ((eikonal.editor.base::*clipboard-text-provider*
                     (lambda () "YANK-TEXT")))
               (let ((eikonal.esclados.frame:*esclados-instance* frame))
                 (eikonal.editor.base::com-main-surface-yank)))
             (check ".eikon tree 文档里 C-y 从系统剪贴板粘（环空）"
                    (search "YANK-TEXT"
                            (eikonal.document:document-plain-text document))
                    (format nil "~s" (eikonal.document:document-plain-text document))))
           (let ((document (eikonal.base:session-document session)))
             (eikonal.editor.base::return-main-document-surface frame)
             (let* ((pane (eikonal.editor.base::frame-main-surface-pane frame))
                    (line-session
                      (and pane (eikonal.editor.base:document-surface-session pane))))
               (check ".eikon 主窗格回 line view 后仍是 surface"
                      (typep pane 'eikonal.editor.base:document-surface-pane))
               (check ".eikon line view 是只读 session，显示同一棵 tree document"
                      (and line-session
                           (eikonal.base:session-read-only-p line-session)
                           (eq (eikonal.base:session-document line-session) document)))
               (check ".eikon line view 内容是最新页面"
                      (and line-session
                           (search "helloX eikon"
                                   (eikonal.document:document-plain-text
                                    (eikonal.base:session-document line-session)))))
               ;; 再从 line view 切回同一棵树。
               (let* ((again (eikonal.editor.base::open-main-document-surface frame))
                      (again-session
                        (and (typep again 'eikonal.editor.base:document-surface-pane)
                             (eikonal.editor.base:document-surface-session again))))
                 (check ".eikon 从 line view 能切回 surface"
                        (typep again 'eikonal.editor.base:document-surface-pane))
                 (check ".eikon 切回的是同一棵 tree document"
                        (and again-session
                             (eq (eikonal.base:session-document again-session)
                                 document)))
                 (eikonal.editor.base::return-main-document-surface frame))))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.5)
    (ignore-errors (wait-frame-process process))
    (ignore-errors (delete-file path))))

;;; ---------------------------------------------------------------------------
;;; 8. 不支持的模式明确拒绝；line view 默认逃生口仍在
;;; ---------------------------------------------------------------------------

(check "没有模式时拒绝 surface"
       (not (eikonal.editor.base::document-main-mode-p nil)))
;; T8d-3：视图工厂已删除；纯文本缓冲区仍能进 surface（line view 是它的只读 session）。

;;; ---------------------------------------------------------------------------
;;; 9. 自动保存：快照文件格式、读回、恢复缓冲区
;;; ---------------------------------------------------------------------------

(check "自动保存的定时事件是 CLIM 的 timer-event（不是普通 event，才能带 :sheet）"
       (subtypep 'eikonal.editor.base::autosave-tick-event
                 'eikonal.clim:timer-event))

(let ((old (uiop:getenv "EIKONAL_AUTOSAVE"))
      (old-enabled eikonal.editor.base::*autosave-enabled*))
  (unwind-protect
       (progn
         (setf eikonal.editor.base::*autosave-enabled* t)
         (setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
         (check "EIKONAL_AUTOSAVE=0 无条件关掉自动保存"
                (not (eikonal.editor.base::autosave-active-p))))
    (setf eikonal.editor.base::*autosave-enabled* old-enabled)
    (setf (uiop:getenv "EIKONAL_AUTOSAVE") (or old ""))))

(let* ((root (merge-pathnames "eikonal-autosave-audit/"
                              (uiop:temporary-directory)))
       (old-autosave (uiop:getenv "EIKONAL_AUTOSAVE_DIR")))
  (unwind-protect
       (progn
         (ignore-errors
          (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))
         (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR") (namestring root))
         (let* ((path (merge-pathnames "note.txt" root))
                (buffer (text-mode-buffer (format nil "hello~%world")))
                (snapshot nil))
           (setf (eikonal.esclados.buffer:filepath buffer) path
                 (eikonal.base:buffer-file-format buffer) :text
                 ;; 模拟「打开文件时记下的盘上基准」早于快照时刻。
                 (eikonal.base:buffer-file-write-time buffer) 1700000000
                 snapshot (eikonal.editor.base::autosave-write-buffer buffer path))
           (check "自动保存写出了快照文件"
                  (and snapshot (probe-file snapshot))
                  (format nil "~s" snapshot))
           (let ((entry (first (eikonal.editor.base::autosave-entries))))
             (check "快照能读回原路径"
                    (equal (getf entry :path) (namestring path))
                    (format nil "~s" (getf entry :path)))
             (check "快照能读回原文"
                    (equal (getf entry :text) (format nil "hello~%world"))
                    (format nil "~s" (getf entry :text)))
             (let ((recovered (eikonal.editor.base::autosave-text-entry-buffer entry nil)))
               (check "恢复的缓冲区名字带 [autosave]"
                      (string= (eikonal.esclados.utils:name recovered)
                               "note.txt [autosave]")
                      (format nil "~s" (eikonal.esclados.utils:name recovered)))
               (check "恢复的正文是快照内容"
                      (string= (eikonal.base:buffer-text recovered)
                               (format nil "hello~%world"))
                      (format nil "~s" (eikonal.base:buffer-text recovered)))
               (check "恢复的缓冲区指向原文件"
                      (equal (eikonal.editor.base:buffer-file recovered) path)
                      (format nil "~s" (eikonal.editor.base:buffer-file recovered)))
               (check "恢复的缓冲区算修改过"
                      (eikonal.base:buffer-modified-p recovered))
               ;; 回归（2026-11-15）：恢复缓冲区必须带**快照前缓冲区记的原文件**
               ;; 写盘基准；NIL 或 saved-at 都会让 BUFFER-EXTERNAL-CHANGE-P 看不到
               ;; 「打开后、快照前」的外部改动，第一次 C-x C-s 静默覆盖。
               (check "恢复的缓冲区带快照前的原文件写盘基准"
                      (and (= 1700000000 (getf entry :write-time))
                           (= 1700000000
                              (eikonal.base:buffer-file-write-time recovered)))
                      (format nil "write-time=~s known=~s"
                              (getf entry :write-time)
                              (eikonal.base:buffer-file-write-time recovered)))))
           ;; 策略：只拍「改过的 :text 文件缓冲区」。
           (let ((clean (text-mode-buffer "clean")))
             (setf (eikonal.esclados.buffer:filepath clean)
                   (merge-pathnames "clean.txt" root)
                   (eikonal.base:buffer-file-format clean) :text)
             (eikonal.base:note-buffer-saved clean)
             (check "未修改的文件缓冲区不自动保存"
                    (null (eikonal.editor.base::autosave-buffer clean))))
           (let ((page-path (merge-pathnames "page.eikon" root)))
             (with-open-file (out page-path :direction :output
                                           :if-exists :supersede
                                           :external-format :utf-8)
               (format out ";;; eikonal-version: 3~%(eikonal.base:document \"a\" :line \"b\")~%"))
             (let* ((document (eikonal.base:tree-document-load page-path))
                    (mode (eikonal.base:find-mode "eikon-mode"))
                    (session (eikonal.base:make-document-session
                              document :mode mode :backend :tree)))
               (eikonal.document:document-insert
                document (eikonal.document:make-document-position 0 0)
                (list (eikonal.document:make-text-run "X")))
               (check "tree session 改过之后算 modified"
                      (eikonal.base:tree-document-modified-p document))
               (check "tree session 写出快照"
                      (not (null (eikonal.editor.base::autosave-session session))))
               (let ((entry (find :document (eikonal.editor.base::autosave-entries)
                                  :key (lambda (e) (getf e :format)))))
                 (check "tree 快照格式是 :document"
                        (not (null entry)))
                 (check "tree 快照源含新内容"
                        (and entry (search "\"X\"" (getf entry :text))))
                 (when entry
                   (let ((sidecar (eikonal.editor.base::autosave-write-recovered-sidecar
                                   entry)))
                     (check "tree 恢复写出 sidecar 文件"
                            (probe-file sidecar))
                     (check "sidecar 内容就是快照源"
                            (equal (uiop:read-file-string sidecar)
                                   (getf entry :text)))
                     (ignore-errors (delete-file sidecar)))))))
           (let ((v1 (merge-pathnames "v1.autosave" root)))
             (with-open-file (out v1 :direction :output :if-exists :supersede
                                     :external-format :utf-8)
               (format out ";;; eikonal-autosave v1~%;;; path: /tmp/x.txt~%;;; saved-at: 1~%hello"))
             (let ((entry (eikonal.editor.base::autosave-read-file v1)))
               (check "v1 快照按 :text 读" (eq :text (getf entry :format)))
               (check "v1 快照正文可读" (string= "hello" (getf entry :text)))))
           (check "没有文件的缓冲区不自动保存"
                  (null (eikonal.editor.base::autosave-buffer
                         (text-mode-buffer "scratch"))))
           (check "策略检查写了两份快照（text + tree）"
                  (= 2 (length (eikonal.editor.base::autosave-files))))
           (eikonal.editor.base::autosave-forget-saved-buffer buffer path)
           (check "原文件保存后快照被删掉"
                  (not (probe-file snapshot))
                  (format nil "~s" snapshot))))
    (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR") (or old-autosave ""))
    (ignore-errors
     (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))))


;;; ---------------------------------------------------------------------------
;;; 10. close-buffer 的关闭确认接线（Cancel 保留 / Discard 摘掉）
;;; ---------------------------------------------------------------------------

(let* ((frame (eikonal.clim:make-application-frame
               'eikonal.editor.base::eikonal))
       (process (eikonal.clim.sys:make-process
                 (lambda () (eikonal.clim:run-frame-top-level frame))
                 :name "audit close guard")))
  (unwind-protect
       (progn
         (wait-until (lambda () (eikonal.editor.base::editor-window frame)))
         (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes frame))))
         (sleep 0.5)
         (let* ((eikonal.clim:*application-frame* frame)
                (replacement (text-mode-buffer "replacement"))
                (buffer (text-mode-buffer "dirty close guard")))
           (setf (eikonal.esclados.utils:name replacement)
                 (eikonal.editor.base::unique-buffer-name frame "replacement")
                 (eikonal.esclados.utils:name buffer)
                 (eikonal.editor.base::unique-buffer-name frame "close-guard"))
           (eikonal.editor.base::show-buffer replacement frame)
           (eikonal.editor.base::show-buffer buffer frame)
           (eikonal.text.editing:insert-items
            (eikonal.text.editing:point buffer) "!")
           (check "关闭确认：目标缓冲区在 frame 里"
                  (member buffer (eikonal.esclados.frame:buffers frame) :test #'eq))
           (let ((eikonal.editor.base::*kill-modified-buffer-answerer*
                   (lambda (b) (declare (ignore b)) :cancel)))
             (eikonal.editor.base::close-buffer buffer frame :confirm t)
             (check "Cancel 后缓冲区还在 frame 里"
                    (member buffer (eikonal.esclados.frame:buffers frame) :test #'eq)))
           (let ((eikonal.editor.base::*kill-modified-buffer-answerer*
                   (lambda (b) (declare (ignore b)) :discard)))
             (eikonal.editor.base::close-buffer buffer frame :confirm t)
             (check "Discard 后缓冲区从 frame 摘掉"
                    (not (member buffer (eikonal.esclados.frame:buffers frame) :test #'eq))
                    (format nil "order=~s state=~s"
                            (mapcar (lambda (b)
                                      (ignore-errors (eikonal.esclados.utils:name b)))
                                    (eikonal.editor.base::frame-buffer-order frame))
                            (eikonal.clim:frame-state frame))))
           ;; 程序化关闭（包提交完自己的修改后）默认不弹窗；否则非交互进程会挂住。
           (let* ((programmatic (text-mode-buffer "programmatic close"))
                  (asked nil))
             (setf (eikonal.esclados.utils:name programmatic)
                   (eikonal.editor.base::unique-buffer-name frame "programmatic-close"))
             (eikonal.editor.base::show-buffer programmatic frame)
             (eikonal.text.editing:insert-items
              (eikonal.text.editing:point programmatic) "!")
             (let ((eikonal.editor.base::*kill-modified-buffer-answerer*
                     (lambda (b) (declare (ignore b)) (setf asked t) :cancel)))
               (eikonal.editor.base::close-buffer programmatic frame)
               (check "程序化关闭不弹确认"
                      (and (not asked)
                           (not (member programmatic
                                        (eikonal.esclados.frame:buffers frame)
                                        :test #'eq)))))
           ;; 命令层：没有当前缓冲区时 Close buffer 只提示，不该把 NIL 交给 close-buffer。
           (check "没有当前缓冲区时 Close buffer 不报错"
                  (progn (eikonal.editor.base::com-close-buffer) t)))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.5)
    (ignore-errors (wait-frame-process process))))


;;; ---------------------------------------------------------------------------
;;; 11. :document 恢复 end-to-end：sidecar → 独立 tree frame
;;; ---------------------------------------------------------------------------

(let* ((root (merge-pathnames "eikonal-recover-doc/" (uiop:temporary-directory)))
       (original (merge-pathnames "original.eikon" root))
       (old-autosave (uiop:getenv "EIKONAL_AUTOSAVE_DIR")))
  (unwind-protect
       (progn
         (ignore-errors
          (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))
         (ensure-directories-exist original)
         (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR") (namestring root))
         (with-open-file (out original :direction :output :if-exists :supersede
                                       :external-format :utf-8)
           (format out ";;; eikonal-version: 3~%(eikonal.base:document \"a\" :line \"b\")~%"))
         (let* ((document (eikonal.base:tree-document-load original))
                (mode (eikonal.base:find-mode "eikon-mode"))
                (session (eikonal.base:make-document-session
                          document :mode mode :backend :tree)))
           (eikonal.document:document-insert
            document (eikonal.document:make-document-position 0 0)
            (list (eikonal.document:make-text-run "X")))
           (check "恢复演练：快照写出"
                  (not (null (eikonal.editor.base::autosave-session session))))
           (let* ((entry (first (eikonal.editor.base::autosave-entries)))
                  (snapshot (and entry (getf entry :file)))
                  (sidecar (and entry (eikonal.editor.base::autosave-recovered-sidecar-path entry)))
                  (object (and entry (eikonal.editor.base::autosave-document-entry entry)))
                  (frame (and sidecar
                              (cdr (assoc sidecar
                                          eikonal.editor.base::*tree-document-frames*
                                          :test #'equal)))))
             (check "恢复演练：返回打开对象" (not (null object)))
             (check "恢复演练：sidecar 落盘" (and sidecar (probe-file sidecar)))
             (check "恢复演练：开成独立 tree frame" (not (null frame)))
             (when frame
               (let ((session (eikonal.editor.base:document-editor-session frame)))
                 (eikonal.document:document-insert
                  (eikonal.base:session-document session)
                  (eikonal.document:make-document-position 0 0)
                  (list (eikonal.document:make-text-run "Y")))
                 (check "恢复 frame 的 session 不是只读"
                        (not (eikonal.base:session-read-only-p session)))
                 (check "恢复 frame 的 document 算 modified"
                        (eikonal.base:tree-document-modified-p
                         (eikonal.base:session-document session)))
                 (check "恢复 frame 的 document 有路径"
                        (not (null (eikonal.base:tree-document-path
                                    (eikonal.base:session-document session)))))
                 (check "独立 tree frame 被 autosave-now 扫到"
                        (plusp (or (eikonal.editor.base::autosave-now frame) 0)))))
             (check "恢复演练：快照在打开后删除"
                    (and snapshot (not (probe-file snapshot))))
             (when frame
               (let* ((snapshot (and sidecar
                                     (eikonal.editor.base::autosave-file-for-path sidecar)))
                      (session (eikonal.editor.base:document-editor-session frame)))
                 (when snapshot (ignore-errors (delete-file snapshot)))
                 (eikonal.document:document-insert
                  (eikonal.base:session-document session)
                  (eikonal.document:make-document-position 0 0)
                  (list (eikonal.document:make-text-run "Z")))
                 ;; FRAME-EXIT 在 frame 线程里跑；动态绑定传不过去，用环境变量，
                 ;; 和真实开窗（EIKONAL_RUN=1）同一条路。
                 (let ((old-run (uiop:getenv "EIKONAL_RUN")))
                   (setf (uiop:getenv "EIKONAL_RUN") "1")
                   (unwind-protect
                        (progn
                          (eikonal.clim:disable-frame frame)
                          (sleep 0.5))
                     (setf (uiop:getenv "EIKONAL_RUN") (or old-run ""))))
                 (check "关窗前对独立 tree frame 再拍一次"
                        (and snapshot (probe-file snapshot)))
                 (when snapshot (ignore-errors (delete-file snapshot)))))
             (when sidecar
               (setf eikonal.editor.base::*tree-document-frames*
                     (remove sidecar eikonal.editor.base::*tree-document-frames*
                             :key #'car :test #'equal))
               (ignore-errors (delete-file sidecar))))))
    (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR") (or old-autosave ""))
    (ignore-errors
     (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))))

;;; ---------------------------------------------------------------------------
;;; 7. tree 文档的 C-x C-r / C-M-W 不碰「上一个缓冲区」（2026-11-16 回归）
;;; ---------------------------------------------------------------------------
;;;
;;; `.md` 是 tree document，不在 FRAME:BUFFERS 里，FRAME:CURRENT-BUFFER 会回落到
;;; 上一个缓冲区。旧实现下：
;;;   * 在 b.md 上按 C-x C-r 会重读 a.txt，a.txt 未保存的改动无声消失；
;;;   * 按 C-M-W 会去关 a.txt。
;;; 现在 revert 按当前 session 的 tree document 路径重装，close 明确拒绝。

(let* ((dir (merge-pathnames "eikonal-revert-tree-audit/"
                             (uiop:temporary-directory)))
       (txt (merge-pathnames "a.txt" dir))
       (md (merge-pathnames "b.md" dir))
       (frame (eikonal.clim:make-application-frame
               'eikonal.editor.base::eikonal))
       (process (eikonal.clim.sys:make-process
                 (lambda () (eikonal.clim:run-frame-top-level frame))
                 :name "audit tree revert")))
  (ensure-directories-exist txt)
  (with-open-file (out txt :direction :output :if-exists :supersede
                           :if-does-not-exist :create :external-format :utf-8)
    (write-string (format nil "alpha~%") out))
  (with-open-file (out md :direction :output :if-exists :supersede
                          :if-does-not-exist :create :external-format :utf-8)
    (write-string (format nil "# H~%~%para~%") out))
  (unwind-protect
       (progn
         (wait-until (lambda () (eikonal.editor.base::editor-window frame)))
         (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes frame))))
         (sleep 0.5)
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::open-path (namestring txt))
           (sleep 0.4)
           (let* ((pane (eikonal.editor.base::frame-main-surface-pane frame))
                  (buffer (eikonal.editor.base::buffer-of-pane pane)))
             (eikonal.document:document-insert
              buffer
              (eikonal.document:document-end-position buffer)
              (list (eikonal.document:make-text-run "UNSAVED")))
             (check "a.txt 有未保存改动"
                    (eikonal.base:buffer-modified-p buffer))
             (eikonal.editor.base::open-path (namestring md))
             (sleep 0.4)
             (let* ((pane (eikonal.editor.base::frame-main-surface-pane frame))
                    (session (eikonal.editor.base:document-surface-session pane))
                    (document (and session (eikonal.base:session-document session))))
               (check "b.md 打开在 tree document 上"
                      (typep document 'eikonal.base:tree-document))
               (eikonal.editor.base::com-revert-buffer)
               (sleep 0.4)
               (check "C-x C-r 后 a.txt 的未保存改动还在"
                      (and (member buffer (eikonal.esclados.frame:buffers frame) :test #'eq)
                           (search "UNSAVED" (eikonal.base:buffer-text buffer))
                           (eikonal.base:buffer-modified-p buffer))
                      (format nil "~s" (eikonal.base:buffer-text buffer)))
               (let* ((pane (eikonal.editor.base::frame-main-surface-pane frame))
                      (session (eikonal.editor.base:document-surface-session pane))
                      (document (and session (eikonal.base:session-document session))))
                 (check "C-x C-r 重读的是 b.md，内容不变"
                        (and (typep document 'eikonal.base:tree-document)
                             (equal (eikonal.base:tree-document-path document) md)
                             (let ((text (eikonal.document:document-plain-text document)))
                               (and (search "H" text) (search "para" text))))
                        (format nil "path=~s text=~s"
                                (and document (eikonal.base:tree-document-path document))
                                (and document
                                     (eikonal.document:document-plain-text document)))))
               (eikonal.editor.base::com-close-buffer)
               (check "C-M-W 在 tree 文档上不会关掉 a.txt"
                      (member buffer (eikonal.esclados.frame:buffers frame) :test #'eq)
                      (format nil "buffers=~s"
                              (mapcar (lambda (b) (ignore-errors
                                                    (eikonal.esclados.utils:name b)))
                                      (eikonal.esclados.frame:buffers frame))))))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.5)
    (ignore-errors (wait-frame-process process))
    (ignore-errors
     (uiop:delete-directory-tree dir :validate t :if-does-not-exist :ignore))))

;;; ---------------------------------------------------------------------------
;;; 9b. 翻页：视图和光标一起走（用户 2026-11-16 报「翻到顶再按上又回到底部」）
;;; ---------------------------------------------------------------------------

(let* ((text (with-output-to-string (out)
               (dotimes (i 120) (format out "page line ~d~%" i))))
       (buffer (text-mode-buffer text))
       (frame (eikonal.clim:make-application-frame
               'eikonal.editor.base::eikonal))
       (process (eikonal.clim.sys:make-process
                 (lambda () (eikonal.clim:run-frame-top-level frame))
                 :name "audit main surface paging")))
  (unwind-protect
       (progn
         (loop repeat 100
               until (eikonal.editor.base::editor-window frame)
               do (sleep 0.1))
         (loop repeat 100
               until (ignore-errors (eikonal.clim:frame-panes frame))
               do (sleep 0.1))
         (sleep 0.5)
         (setf (eikonal.esclados.utils:name buffer) "page-probe")
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::show-buffer buffer frame))
         (sleep 0.3)
         (let* ((pane (eikonal.editor.base::frame-main-surface-pane frame))
                (session (and pane (eikonal.editor.base:document-surface-session pane))))
           (when (and pane session)
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.base:document-surface-set-caret
                pane (eikonal.document:make-document-position 0 0))
               (eikonal.editor.base::document-surface-ensure-caret-visible pane)
               ;; 光标留在开头，视图翻到底：光标必须被带进视口（不再被落下）。
               (dotimes (i 20)
                 (eikonal.editor.base::document-surface-page pane :down))
               (check "翻页把光标一起带走（光标仍在视口里）"
                      (eikonal.editor.base::document-surface-caret-in-viewport-p pane)
                      (format nil "caret=~s scroll=~s"
                              (eikonal.editor.base:document-surface-caret pane)
                              (eikonal.base:view-state-scroll
                               (eikonal.base:session-view-state session))))
               ;; 再一路翻回顶端，然后按一下「上」：视图不许被光标拽走。
               (dotimes (i 30)
                 (eikonal.editor.base::document-surface-page pane :up))
               (let ((scroll-at-top (eikonal.base:view-state-scroll
                                     (eikonal.base:session-view-state session))))
                 (check "翻到顶端时视图在 0"
                        (zerop scroll-at-top)
                        (format nil "scroll=~s" scroll-at-top))
                 (check "翻到顶端时光标在文档开头"
                        (equalp (eikonal.editor.base:document-surface-caret pane)
                                (eikonal.document:make-document-position 0 0))
                        (format nil "caret=~s"
                                (eikonal.editor.base:document-surface-caret pane)))
                 (eikonal.editor.base::document-surface-move-caret pane :down)
                 (check "翻到顶后按方向键不把视图拽到底"
                        (< (eikonal.base:view-state-scroll
                            (eikonal.base:session-view-state session))
                           200)
                        (format nil "scroll=~s"
                                (eikonal.base:view-state-scroll
                                 (eikonal.base:session-view-state session))))
                 ;; 用户 2026-11-16 反复怀疑「两套光标」：走 20 步，view-state
                 ;; caret 的行号必须一直等于 buffer point 的行号。
                 (let ((mismatch nil))
                   (dotimes (i 20)
                     (eikonal.editor.base::document-surface-move-caret
                      pane (if (evenp i) :down :up))
                     (let ((caret-line
                             (nth-value 0 (session-caret-line-column session)))
                           (point-line (eikonal.editor.base::current-line-number
                                        buffer)))
                       (unless (eql caret-line point-line)
                         (setf mismatch (list i caret-line point-line)))))
                   (check "20 次方向键后 caret 行始终等于 point 行"
                          (null mismatch)
                          (format nil "mismatch=~s" mismatch)))
                 ;; 跳帧欠账（2026-11-16）：队列里还有后续键时中间帧不画，模型上一格
                 ;; 不再是屏幕上那一格；下一次真正落帧必须整块重画。标志只由「画」清，
                 ;; 只改模型（SET-CARET）不能清。
                 (setf (eikonal.editor.base::document-surface-caret-repaint-deferred-p
                        pane)
                       t)
                 (eikonal.editor.base:document-surface-set-caret
                  pane (eikonal.editor.base:document-surface-caret pane))
                 (check "只改光标不落帧：跳帧欠账还在"
                        (eikonal.editor.base::document-surface-caret-repaint-deferred-p pane))
                 (eikonal.editor.base:document-surface-refresh pane)
                 (check "整块落帧清掉跳帧欠账"
                        (not (eikonal.editor.base::document-surface-caret-repaint-deferred-p
                              pane)))
                 ;; 焦点从别处切回编辑区时，point 必须对齐当前 surface caret：
                 ;; 模拟后台窗格把 point 留在第 30 行，切焦点后应回到 caret 的首行。
                 (eikonal.editor.base:document-surface-set-caret
                  pane (eikonal.document:make-document-position 0 0))
                 (eikonal.text.editing:move-cursor-to-line
                  (eikonal.text.editing:point buffer) 30 0)
                 (setf (eikonal.editor.base::focus-target frame) :editor)
                 (check "切回编辑区时 point 对齐 surface caret"
                        (zerop (eikonal.editor.base::current-line-number buffer))
                        (format nil "point=~s"
                                (eikonal.editor.base::current-line-number buffer)))
                 ;; 用户 2026-11-16 报「到顶部继续按上回到底部，反过来也是」。
                 ;; 光标在首/末行再按同方向必须停住，不能环绕。
                 (let ((start (eikonal.document:make-document-position 0 0))
                       (end (eikonal.document:document-end-position
                             (eikonal.base:session-document session))))
                   (eikonal.editor.base:document-surface-set-caret pane start)
                   (eikonal.editor.base::document-surface-move-caret pane :up)
                   (check "首行继续按上不环绕到末尾"
                          (equalp (eikonal.editor.base:document-surface-caret pane)
                                  start)
                          (format nil "caret=~s"
                                  (eikonal.editor.base:document-surface-caret pane)))
                   (eikonal.editor.base:document-surface-set-caret pane end)
                   (eikonal.editor.base::document-surface-move-caret pane :down)
                   (check "末行继续按下不环绕到开头"
                          (equalp (eikonal.editor.base:document-surface-caret pane)
                                  end)
                          (format nil "caret=~s"
                                  (eikonal.editor.base:document-surface-caret pane)))))))))
    ;; Esc 序列：编辑 -> 收聊天列 -> 放回来 -> 再收，全程不退出 frame。
    (let ((eikonal.clim:*application-frame* frame))
      (eikonal.editor.base::set-editor-visible frame t)
      (sleep 0.2)
      (setf (eikonal.editor.base::focus-target frame) :editor)
      (eikonal.editor.base::com-focus-escape)
      (check "Esc 序列第 1 下：收起聊天列"
             (not (eikonal.editor.base::frame-chat-visible-p frame))
             (format nil "chat=~s"
                     (eikonal.editor.base::frame-chat-visible-p frame)))
      (eikonal.editor.base::com-focus-escape)
      (check "Esc 序列第 2 下：聊天列放回来、光标进聊天"
             (and (eikonal.editor.base::frame-chat-visible-p frame)
                  (member (eikonal.editor.base::focus-target-kind
                           (eikonal.editor.base::focus-target frame))
                          '(:input :transcript)))
             (format nil "chat=~s focus=~s"
                     (eikonal.editor.base::frame-chat-visible-p frame)
                     (eikonal.editor.base::focus-target-kind
                      (eikonal.editor.base::focus-target frame))))
      (eikonal.editor.base::com-focus-escape)
      (check "Esc 序列第 3 下：frame 仍活着（没有 frame-exit）"
             (member (eikonal.clim:frame-state frame) '(:enabled :shrunk))
             (format nil "state=~s" (eikonal.clim:frame-state frame))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.5)
    (ignore-errors (wait-frame-process process))))

;;; ---------------------------------------------------------------------------
;;; 10. 列表项里的中文 caret 格：不能拿 marker 盒的宽度
;;; ---------------------------------------------------------------------------

(let* ((block (eikonal.document:make-block
               :list-item (list (eikonal.document:make-text-run "读某个.eikon"))
               :attributes (list :marker "2.")))
       (document (eikonal.document:make-simple-document :nodes (list block)))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics) :width 300))
       (position (eikonal.document:make-document-position-path #(0 0) 0)))
  (multiple-value-bind (width char)
      (eikonal.editor.base::document-surface-caret-cell
       layout 0 0 nil position)
    (check "列表项中文 caret 格宽取读字本身（不是 marker 的 2. 宽度）"
           (and (= width 16.0) (char= char #\读))
           (format nil "width=~s char=~s" width char))))

;;; ---------------------------------------------------------------------------
;;; 12. 独立 tree frame：C-x C-q 后命令表要跟着换（2026-11-22 用户报「仍打不了字」）
;;; ---------------------------------------------------------------------------

(let* ((path (merge-pathnames "eikonal-tree-read-only.eikon"
                              (uiop:temporary-directory)))
       (document (eikonal.base:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "ro"))
                  :path path
                  :read-only t))
       (session (eikonal.base:make-document-session
                 document
                 :mode (eikonal.base:find-mode "eikon-mode")
                 :backend :tree
                 :read-only t))
       (frame (eikonal.editor.base:open-document-session session :title "ro")))
  (unwind-protect
       (progn
         (wait-until (lambda ()
                       (let ((pane (and frame
                                        (eikonal.editor.base:document-surface-pane-of-frame
                                         frame))))
                         (and pane
                              (eikonal.editor.base:document-surface-session pane))))
                     :seconds 15)
         (let ((pane (eikonal.editor.base:document-surface-pane-of-frame frame)))
           (check "只读 tree frame 选只读命令表"
                  (eq (eikonal.clim:frame-command-table frame)
                      'eikonal.editor.base:document-surface-table)
                  (format nil "table=~s" (eikonal.clim:frame-command-table frame)))
           (check "只读 tree frame 的 surface 不可编辑"
                  (not (eikonal.editor.base:document-surface-editable-p pane)))
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.editor.base::com-toggle-read-only))
           (check "C-x C-q 后命令表切到编辑表"
                  (eq (eikonal.clim:frame-command-table frame)
                      'eikonal.editor.base::document-editor)
                  (format nil "table=~s ro=~s"
                          (eikonal.clim:frame-command-table frame)
                          (eikonal.base:session-read-only-p session)))
           (check "C-x C-q 后 surface 可编辑"
                  (eikonal.editor.base:document-surface-editable-p pane))
           ;; 再翻回去：命令表要跟着切回只读，别只修一个方向。
           (let ((eikonal.clim:*application-frame* frame))
             (eikonal.editor.base::com-toggle-read-only))
           (check "再按 C-x C-q 后命令表切回只读表"
                  (eq (eikonal.clim:frame-command-table frame)
                      'eikonal.editor.base:document-surface-table)
                  (format nil "table=~s ro=~s"
                          (eikonal.clim:frame-command-table frame)
                          (eikonal.base:session-read-only-p session)))
           (check "再按 C-x C-q 后 surface 不可编辑"
                  (not (eikonal.editor.base:document-surface-editable-p pane)))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.5)))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(report-audit :label "main surface 桥检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ MAIN-SURFACE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MAIN-SURFACE-FAILED~%") (uiop:quit 1)))
