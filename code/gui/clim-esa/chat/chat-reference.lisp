;;;; chat-reference.lisp --- 把编辑区光标（或选区）的位置引用进聊天输入框。
;;;;
;;;; 用户 2026-11-26：在编辑面板里，想直接告诉 AI「就是这个位置」，不要把路径、
;;;; 行号、文档位置手打一遍。命令 CHAT-REFERENCE-POINT（C-,）取编辑区当前页的
;;;; 光标（有选区就取选区），生成一行给模型和人都能读的定位，并把当前位置的一行
;;;; 原文（或选区原文）作为引用追加到聊天输入框；不发送，用户接着写自己的问题。
;;;; 引用正文默认折在定位行末的 toggle 小块后面，点小块展开/收起（输入框和发送后的
;;;; 用户消息里都一样；折叠不改消息文本）。
;;;;
;;;; 定位同时写两种坐标：
;;;;   * 文本缓冲：`路径:行:列`，给人读；
;;;;   * 一律写 `[index, offset]`，这是 EDITOR-EDIT / 文档协议认的位置。
;;;; 路径/名字来自 EDITOR-PAGE-DESCRIPTION，tree 页面（.eikon/.md）也能引用。
(cl:in-package #:eikonal.editor.chat)

(defparameter +chat-reference-snippet-limit+ 200
  "引用里贴的当前行原文最多多少字符。")

(defparameter +chat-reference-selection-limit+ 600
  "引用里贴的选区原文最多多少字符。")

(defun %chat-reference-trim (text)
  (string-trim '(#\Space #\Tab #\Newline #\Return) (or text "")))

(defun %chat-reference-one-line (text &optional (limit +chat-reference-snippet-limit+))
  "TEXT 压成一行、截到 LIMIT；超长加省略号。"
  (let* ((text (substitute #\Space #\Tab (or text "")))
         (text (substitute #\Space #\Newline text))
         (text (substitute #\Space #\Return text)))
    (if (> (length text) limit)
        (concatenate 'string (subseq text 0 (max 0 (- limit 3))) "...")
        text)))

(defun %chat-reference-plain-text-offset (document position)
  "POSITION 在 DOCUMENT 纯文本投影里的字符偏移。"
  (let ((index (doc:document-position-index position))
        (offset (doc:document-position-offset position)))
    (loop for i below index
          sum (length (doc:node-plain-text (doc:document-node-at document i)))
            into total
          finally (return (+ total offset)))))

(defun %chat-reference-line-column (text offset)
  "TEXT 的 OFFSET 处是第几行第几列（都从 1 起）。"
  (let* ((offset (max 0 (min offset (length text))))
         (before (subseq text 0 offset))
         (line (1+ (count #\Newline before)))
         (last (position #\Newline before :from-end t))
         (column (1+ (- offset (if last (1+ last) 0)))))
    (values line column)))

(defun %chat-reference-line-at (text offset)
  "TEXT 里 OFFSET 所在的那一行（不含换行）。"
  (let* ((offset (max 0 (min offset (length text))))
         (previous (position #\Newline text :end offset :from-end t))
         (start (if previous (1+ previous) 0))
         (end (or (position #\Newline text :start offset) (length text))))
    (subseq text start end)))

(defun %chat-reference-quoted (text)
  "把 TEXT 每行写成 Markdown 引用行（`> …`）。"
  (with-output-to-string (out)
    (dolist (line (uiop:split-string (%chat-reference-trim text)
                                     :separator '(#\Newline)))
      (format out "> ~a~%" line))))

(defun %chat-reference-snippet (document caret plain)
  "CARET 所在行/节点的可读原文（先当前行，空行再退到节点纯文本）。"
  (let ((offset (%chat-reference-plain-text-offset document caret)))
    (if (> (doc:document-position-depth caret) 1)
        ;; 块/单元格里的位置：offset 是叶节点内偏移，按整条路径取所在节点的纯文本。
        ; swallow-ok: 聊天引用片段的可选提取；失败用空/部分片段
        (or (ignore-errors
              (doc:node-plain-text
               (doc:document-node-at-path document (doc:document-position-path caret))))
            "")
        (let ((line (%chat-reference-line-at plain offset)))
          (if (plusp (length (%chat-reference-trim line)))
              line
              ;; 公式/图片这类对象占位：退到光标所在节点的纯文本。
              ; swallow-ok: 聊天引用片段的可选提取；失败用空/部分片段
              (or (ignore-errors
                    (doc:node-plain-text
                     (doc:document-node-at document
                                           (doc:document-position-index caret))))
                  ""))))))

(defun %chat-reference-selection-text (document selection)
  "SELECTION 的纯文本；没有选区给 NIL。"
  (and selection
       (%chat-reference-trim
        ; swallow-ok: 聊天引用片段的可选提取；失败用空/部分片段
        (or (ignore-errors
              (doc:document-fragment-plain-text
               (doc:document-fragment document selection)))
            ""))))

(defun chat-reference-text (document caret &key page selection)
  "DOCUMENT 在 CARET（可选 SELECTION）处的引用文本。

PAGE 是 EDITOR-PAGE-DESCRIPTION 的 plist（名字/路径/kind）。返回一行定位 +
当前位置原文；不碰任何 UI。纯函数，供命令和审计共用。"
  (let* ((plain (doc:document-plain-text document))
         (offset (%chat-reference-plain-text-offset document caret))
         (index (doc:document-position-index caret))
         (node-offset (doc:document-position-offset caret))
         (kind (getf page :kind))
         (name (or (getf page :name) "未命名页面"))
         (path (getf page :path))
         (target (or path name))
         (kind-label (ecase kind
                       (:buffer "buffer")
                       (:document "document")
                       (t "page")))
         (selected (%chat-reference-selection-text document selection))
         (has-selection (and selected (plusp (length selected))))
         (snippet (if has-selection
                      (if (> (length selected) +chat-reference-selection-limit+)
                          (concatenate
                           'string
                           (subseq selected 0
                                   (max 0 (- +chat-reference-selection-limit+ 3)))
                           "...")
                          selected)
                      (%chat-reference-one-line
                       (%chat-reference-snippet document caret plain)))))
    (multiple-value-bind (line column)
        (%chat-reference-line-column plain offset)
      (let ((line-column (and (eq kind :buffer)
                              (format nil " ~d:~d" line column))))
        (with-output-to-string (out)
          (format out "@~a (~a)~a [~d, ~d]"
                  target kind-label (or line-column "")
                  index node-offset)
          (when has-selection
            (format out " selection [~d, ~d]-[~d, ~d]"
                    (doc:document-position-index (doc:document-range-start selection))
                    (doc:document-position-offset (doc:document-range-start selection))
                    (doc:document-position-index (doc:document-range-end selection))
                    (doc:document-position-offset (doc:document-range-end selection))))
          (terpri out)
          (when (plusp (length (%chat-reference-trim snippet)))
            (if has-selection
                (write-string (%chat-reference-quoted snippet) out)
                (format out "> ~a~%" (%chat-reference-one-line snippet)))))))))

(defun chat-reference-string (frame)
  "FRAME 的编辑区当前光标（或选区）的引用文本；没有可引用的页面给 NIL。"
  (let* ((session (eikonal.editor.chat:editor-page-session frame))
         (document (and session (base:session-document session)))
         (state (and session (base:session-view-state session)))
         (caret (and state (base:view-state-caret state)))
         (selection (and state (base:view-state-selection state))))
    (when (and document caret)
      (chat-reference-text document caret
                           :page (eikonal.editor.chat:editor-page-description frame)
                           :selection selection))))

;;; ---------------------------------------------------------------------------
;;; 引用的显示折叠：定位行末的小块 + 折叠适配器
;;; ---------------------------------------------------------------------------

(defun %chat-reference-chip-pad-x ()
  (max 4 (round (* 7 *ui-scale*))))

(defun %chat-reference-chip-pad-y ()
  (max 1 (round (* 2 *ui-scale*))))

(defun %chat-reference-chip-arrow-width ()
  (max 4 (round (* 5 *ui-scale*))))

(defun %chat-reference-chip-arrow-height ()
  (max 3 (round (* 4 *ui-scale*))))

(defun %chat-reference-chip-gap ()
  (max 3 (round (* 4 *ui-scale*))))

(defun %chat-reference-chip-radius ()
  (max 2 (round (* 5 *ui-scale*))))

(defun %chat-reference-chip-style (stream)
  (or (with-noted-errors () (eikonal.clim:medium-text-style stream))
      *chat-text-style*))

(defun %chat-reference-chip-label (object)
  (format nil "引用 ~d 行"
          (max 1 (eikonal.chat:chat-reference-toggle-line-count object))))

(defun %chat-reference-chip-background ()
  (or (with-noted-errors () (eikonal.theme:face-ink :chat-code :background nil))
      (eikonal.clim:make-gray-color 0.94)))

(defun %chat-reference-chip-metrics (object stream)
  "引用的 toggle 小块：(values WIDTH ASCENT DESCENT)。

宽度含左右 padding、箭头和文字；高度是文字行高加上下 padding。流不可量（还没
graft）时退到 *CHAT-TEXT-STYLE* 的固定估算，保证版面不因测量失败而崩。"
  (let* ((style (%chat-reference-chip-style stream))
         (label (%chat-reference-chip-label object))
         (pad-x (%chat-reference-chip-pad-x))
         (pad-y (%chat-reference-chip-pad-y))
         (arrow (%chat-reference-chip-arrow-width))
         (gap (%chat-reference-chip-gap)))
    (handler-case
        (multiple-value-bind (text-width ascent descent)
            (eikonal.typesetting.clim:text-render-metrics label stream style)
          (values (+ text-width (* 2 pad-x) arrow gap)
                  (+ ascent pad-y)
                  (+ descent pad-y)))
      (error ()
        (values (+ (* (length label) 9) (* 2 pad-x) arrow gap)
                (+ 14 pad-y)
                (+ 4 pad-y))))))

(defun %chat-reference-chip-folded-p (object stream)
  "这个引用当前是不是折着（key 存在 = 折着，与 block-fold 的普通适配器一致）。"
  (let ((session (and (typep stream 'eikonal.editor.surface:document-surface-pane)
                      (eikonal.editor.surface:document-surface-session stream))))
    (if session
        (eikonal.fold:fold-expanded-p
         (eikonal.editor.base:block-fold-state session)
         (eikonal.chat:chat-reference-fold-key
          (eikonal.chat:chat-reference-toggle-id object)))
        nil)))

(defmethod inline-object-p ((object eikonal.chat:chat-reference-toggle))
  t)

(defmethod inline-object-p ((object eikonal.chat:chat-reference-end-marker))
  t)

(defmethod inline-object-metrics ((object eikonal.chat:chat-reference-toggle) stream)
  (%chat-reference-chip-metrics object stream))

(defmethod inline-object-metrics ((object eikonal.chat:chat-reference-end-marker)
                                  stream)
  (declare (ignore object stream))
  (values 0 0 0))

(defmethod draw-inline-object ((object eikonal.chat:chat-reference-toggle)
                               stream x y ascent)
  (declare (ignore ascent))
  (multiple-value-bind (width chip-ascent descent)
      (inline-object-metrics object stream)
    (let* ((style (%chat-reference-chip-style stream))
           (label (%chat-reference-chip-label object))
           (pad-x (%chat-reference-chip-pad-x))
           (arrow (%chat-reference-chip-arrow-width))
           (arrow-height (%chat-reference-chip-arrow-height))
           (gap (%chat-reference-chip-gap))
           (radius (%chat-reference-chip-radius))
           (top (- y chip-ascent))
           (bottom (+ y descent))
           (center-y (/ (+ top bottom) 2.0))
           (arrow-x (+ x pad-x))
           (text-x (+ arrow-x arrow gap))
           (ink (chat-fold-ink))
           (folded (%chat-reference-chip-folded-p object stream)))
      (eikonal.clim.extensions:draw-rounded-rectangle*
       stream x top (+ x width) bottom
       :radius (min radius (floor (min width (- bottom top)) 2))
       :filled t :ink (%chat-reference-chip-background))
      (if folded
          (eikonal.clim:draw-polygon*
           stream
           (list arrow-x (- center-y arrow-height)
                 arrow-x (+ center-y arrow-height)
                 (+ arrow-x arrow) center-y)
           :filled t :ink ink)
          (eikonal.clim:draw-polygon*
           stream
           (list arrow-x (- center-y arrow-height)
                 (+ arrow-x arrow) (- center-y arrow-height)
                 (+ arrow-x (/ arrow 2)) (+ center-y arrow-height))
           :filled t :ink ink))
      (eikonal.clim:draw-text* stream label text-x y
                               :text-style style :ink ink))))

(defmethod draw-inline-object ((object eikonal.chat:chat-reference-end-marker)
                               stream x y ascent)
  (declare (ignore object stream x y ascent))
  nil)

(defun %chat-reference-toggle-in-pane (object pane)
  "点击 toggle：翻这个引用的折叠状态，重版面并刷新 PANE。"
  (let* ((session (and (typep pane 'eikonal.editor.surface:document-surface-pane)
                       (eikonal.editor.surface:document-surface-session pane)))
         (document (and session (base:session-document session)))
         (node (and document
                    (loop for index below (doc:document-node-count document)
                          for candidate = (doc:document-node-at document index)
                          when (and (eq (doc:node-kind candidate) :inline-object)
                                    (eq (doc:node-object candidate) object))
                            return candidate))))
    (when (and session node)
      (eikonal.editor.base:block-fold-toggle session node)
      (eikonal.editor.surface:document-surface-invalidate-layout pane)
      (eikonal.editor.surface:document-surface-refresh pane)
      t)))

(defmethod inline-object-mouse-p ((object eikonal.chat:chat-reference-toggle))
  (declare (ignore object))
  t)

(defmethod inline-object-mouse-up ((object eikonal.chat:chat-reference-toggle)
                                   pane x y button)
  (declare (ignore x y button))
  (%chat-reference-toggle-in-pane object pane))

(eikonal.editor.base:register-block-fold-adapter
 :chat-reference
 :foldable-p (lambda (node)
               (and (eq (doc:node-kind node) :inline-object)
                    (eikonal.chat:chat-reference-toggle-p
                     (doc:node-object node))))
 :key (lambda (node)
        (eikonal.chat:chat-reference-fold-key
         (eikonal.chat:chat-reference-toggle-id (doc:node-object node))))
 :hidden-end (lambda (document block index nodes)
               (declare (ignore document))
               (let ((id (eikonal.chat:chat-reference-toggle-id
                          (doc:node-object block))))
                 (loop for i from (1+ index) below (length nodes)
                       for node = (aref nodes i)
                       when (and (eq (doc:node-kind node) :inline-object)
                                 (eikonal.chat:chat-reference-end-marker-p
                                  (doc:node-object node))
                                 (equal (eikonal.chat:chat-reference-end-marker-id
                                         (doc:node-object node))
                                        id))
                         return (1+ i)
                       finally (return (1+ index))))))

;;; ---------------------------------------------------------------------------
;;; 追加到聊天输入框
;;; ---------------------------------------------------------------------------

(defun chat-input-append-text (buffer text &optional frame)
  "把 TEXT 追加到输入框 BUFFER 末尾；已有草稿时空一行隔开。光标留在末尾。"
  (let* ((existing (base:buffer-text buffer))
         (blank-lines (format nil "~%~%"))
         (prefix (if (plusp (length (%chat-reference-trim existing)))
                     blank-lines
                     "")))
    (eikonal.editor.chat:chat-input-set-text buffer (concatenate 'string existing prefix text
                                             blank-lines)
                         frame)
    (when frame
      (eikonal.editor.chat:chat-input-refresh-full frame))
    text))

(defun %chat-reference-parts (reference)
  "把 REFERENCE 拆成定位行和从换行开始的正文（rest 保留开头的换行）。"
  (let ((newline (position #\Newline reference)))
    (if newline
        (values (subseq reference 0 newline) (subseq reference newline))
        (values reference ""))))

(defun %chat-reference-body-line-count (body)
  (count-if (lambda (line)
              (plusp (length (string-trim '(#\Space #\Tab #\Return) line))))
            (uiop:split-string (string-left-trim '(#\Newline #\Return) (or body ""))
                               :separator '(#\Newline))))

(defun %chat-reference-insert-object (buffer line column object)
  "在 BUFFER 的 LINE/COLUMN 插入 OBJECT 的 inline-object 节点。"
  (let ((point (edit:point buffer)))
    (edit:move-cursor-to-line point line column)
    (base:insert-nodes-at-cursor
     buffer point (list (doc:make-inline-object object)))))

(defun chat-input-append-reference (buffer reference &optional frame)
  "把一次 C-, 引用追加到输入框；引用正文（`> 原文`）默认折在定位行末的小块后面。

输入框里的文档内容仍是完整的：定位行、toggle、`> 原文`、结束哨兵、空行。toggle
和哨兵不贡献显示文本，所以发给模型的是和原来一样的定位行 + `> 原文`；折叠只是
view-state，发送前不需要再展开。
"
  (multiple-value-bind (location rest) (%chat-reference-parts reference)
    (let ((body-lines (%chat-reference-body-line-count rest)))
      (if (zerop body-lines)
          (chat-input-append-text buffer reference frame)
          (let* ((blank-lines (format nil "~%~%"))
                 (prefix (if (plusp (length (%chat-reference-trim
                                             (chat-input-text buffer))))
                             blank-lines
                             ""))
                 (id (list :input (gensym "CHAT-REFERENCE-")))
                 (toggle (eikonal.chat:make-chat-reference-toggle
                          :id id :line-count body-lines))
                 (end (eikonal.chat:make-chat-reference-end-marker :id id))
                 (trimmed (string-right-trim '(#\Newline #\Return) reference))
                 (suffix (subseq reference (length trimmed))))
            (call-with-chat-input-edit
             buffer
             (lambda ()
               (doc:with-document-transaction (buffer)
                 (let ((point (edit:point buffer)))
                   (edit:move-cursor-to-line point
                                             (1- (edit:buffer-line-count buffer))
                                             :end)
                   (when (plusp (length prefix))
                     (insert-characters buffer point prefix))
                   (let ((start-line (edit:cursor-line-number point))
                         (start-column (edit:cursor-column point)))
                     (insert-characters buffer point trimmed)
                     (base:insert-nodes-at-cursor
                      buffer point (list (doc:make-inline-object end)))
                     (insert-characters buffer point (concatenate 'string suffix blank-lines))
                     (%chat-reference-insert-object buffer start-line
                                                    (+ start-column (length location))
                                                    toggle)))
                 (chat-input-sync-session-caret buffer t frame))))
            ;; 输入框的折叠状态在输入 surface 的 view-state 里；先记成折着再重画版面。
            (let* ((pane (and frame (frame-chat-input frame)))
                   (session (and pane
                                 (eikonal.editor.surface:document-surface-session pane))))
              (when session
                (setf (eikonal.fold:fold-expanded-p
                       (eikonal.editor.base:block-fold-state session)
                       (eikonal.chat:chat-reference-fold-key id))
                      t)))
            (when frame
              (eikonal.editor.chat:chat-input-refresh-full frame))
            reference)))))

(define-user-command (chat-reference-point
                       :name "Reference cursor position in chat"
                       :command-table global-table
                       :safety :read :approval :never) ()
  "把编辑区当前光标（有选区就用选区）的位置和原文引用到聊天输入框；引用正文默认折起。"
  (let* ((frame (and (boundp 'eikonal.clim:*application-frame*)
                     eikonal.clim:*application-frame*))
         (buffer (and (typep frame 'eikonal) (frame-chat-input-buffer frame)))
         (reference (and (typep frame 'eikonal) (chat-reference-string frame))))
    (cond
      ((not (typep frame 'eikonal)) nil)
      ((null buffer)
       (display-message "聊天输入框还没准备好"))
      ((null reference)
       (display-message "编辑区没有可引用的光标位置"))
      (t
       (when (eikonal.editor.chat:chat-goal-input-mode-p frame)
         (eikonal.editor.chat:chat-goal-input-cancel frame :focus nil))
       (chat-input-append-reference buffer reference frame)
       (eikonal.editor.chat:chat-input-start-typing frame)
       (display-message "已引用编辑区光标位置")))))

(set-key 'chat-reference-point 'global-table
             '((#\. :control)))
;; Keep the original C-, binding as an alias: some terminals do not send
;; Ctrl+period, and the reference audit has covered C-, since the command landed.
(set-key 'chat-reference-point 'global-table
             '((#\, :control)))
