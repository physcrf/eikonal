;;;; chat-reference.lisp --- 把编辑区光标（或选区）的位置引用进聊天输入框。
;;;;
;;;; 用户 2026-11-26：在编辑面板里，想直接告诉 AI「就是这个位置」，不要把路径、
;;;; 行号、文档位置手打一遍。命令 CHAT-REFERENCE-POINT（C-,）取编辑区当前页的
;;;; 光标（有选区就取选区），生成一行给模型和人都能读的定位，并把当前位置的一行
;;;; 原文（或选区原文）作为引用追加到聊天输入框；不发送，用户接着写自己的问题。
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

(define-user-command (chat-reference-point
                       :name "Reference cursor position in chat"
                       :command-table global-table
                       :safety :read :approval :never) ()
  "把编辑区当前光标（有选区就用选区）的位置和原文引用到聊天输入框。"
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
       (chat-input-append-text buffer reference frame)
       (eikonal.editor.chat:chat-input-start-typing frame)
       (display-message "已引用编辑区光标位置")))))

(set-key 'chat-reference-point 'global-table
             '((#\. :control)))
;; Keep the original C-, binding as an alias: some terminals do not send
;; Ctrl+period, and the reference audit has covered C-, since the command landed.
(set-key 'chat-reference-point 'global-table
             '((#\, :control)))
