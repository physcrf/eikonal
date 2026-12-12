;;; Kill-ring 查看器：把环里的片段按 document 画出来，并给每条片段标出来源。
;;;
;;; 环里存的是 document-fragment（节点 + 注解 + 纯文本 + 来源）。这里做两件事：
;;;
;;;   * 用 document 窗口展示每一条：文本/公式/图片按节点画，来源行带模式、行:列和
;;;     文件路径；带来源的行是 CLIM 链接，点一下回到那块缓冲区的原位置。
;;;   * 提供一个从别处调用的 OPEN-KILL-RING-ORIGIN 方法（DOCUMENT-WINDOW 的链接
;;;     处理器按类型分派到它）。没有它，来源就只是几行字，无法跳回去。
;;;
;;; 这是「不同模式之间查阅」的入口：比如在 Markdown 里复制一个公式，切到别的模式后
;;; 打开 C-c C-y，仍能看到它来自哪块缓冲区、哪个模式、哪一行，并跳回去。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 片段预览
;;; ---------------------------------------------------------------------------

(defparameter +kill-ring-preview-max-nodes+ 24
  "一条片段最多画多少节点，避免一次打开环就把整篇文档铺开。")

(defparameter +kill-ring-preview-max-chars+ 320
  "一条片段最多画多少字符；文字 run 超出的部分截断并补省略号。")

(defun kill-ring-preview-nodes (fragment)
  "FRAGMENT 的可显示节点：最多 +KILL-RING-PREVIEW-MAX-NODES+ 个节点、
+KILL-RING-PREVIEW-MAX-CHARS+ 个字符；公式/图片/富文本对象原样保留。"
  (let ((out '())
        (chars 0)
        (nodes (doc:document-fragment-nodes fragment)))
    (loop for node in nodes
          for count from 0
          while (< count +kill-ring-preview-max-nodes+)
          do (case (doc:node-kind node)
               (:text
                (let* ((text (doc:node-text node))
                       (left (- +kill-ring-preview-max-chars+ chars)))
                  (when (plusp left)
                    (let ((shown (if (> (length text) left)
                                     (concatenate 'string
                                                  (subseq text 0 left)
                                                  "…")
                                     text)))
                      (push (doc:make-text-run
                             shown
                             :attributes (doc:node-attributes node))
                            out)
                      (incf chars (length shown))))))
               (:line-break
                (push (doc:make-line-break) out)
                (incf chars))
               (:inline-object
                (push node out)
                (incf chars))
               (t
                (push node out))))
    (nreverse out)))

;;; ---------------------------------------------------------------------------
;;; document
;;; ---------------------------------------------------------------------------

(defun kill-ring-document ()
  "把当前环做成一个 simple-document：每条片段是预览 + 来源链接。

  builder 每 0.5 秒重新调用一次，所以环变了（新 kill、上限挤掉旧条）窗口自己会更新。"
  (let ((entries (base:kill-ring-contents))
        (nodes '()))
    (labels ((emit (node) (push node nodes))
             (text (string &rest attributes)
               (emit (doc:make-text-run
                      string :attributes attributes)))
             (newline () (emit (doc:make-line-break))))
      (text (format nil "Kill ring — ~d 条（最新的在前）" (length entries))
            :bold t)
      (newline)
      (text "C-c C-y 打开这个列表；点带下划线的“↳ 来源”跳回原缓冲区/模式/位置。")
      (newline)
      (newline)
      (if (null entries)
          (text "Kill ring 是空的。")
          (loop for fragment in entries
                for index from 0
                do (text (format nil "~d. " (1+ index)) :bold t)
                   (dolist (node (kill-ring-preview-nodes fragment))
                     (emit node))
                   (newline)
                   (let ((origins
                           (doc:document-fragment-origins fragment)))
                     (if origins
                         (dolist (origin origins)
                           (emit
                            (doc:make-text-run
                             (format nil "   ↳ ~a"
                                     (base:kill-ring-origin-description origin))
                             :attributes (list :link origin))))
                         (text "   ↳ 无来源（程序放入）")))
                   (newline)
                   (newline)))
      ;; 用 block 而不是平铺的节点序列：typeset 只在画 block 的子节点时记 text
      ;; box，document 窗口要靠这些 box 命中来源链接（平铺的 text-run 只画不记
      ;; box）。
      (doc:make-simple-document
       :nodes (list (doc:make-block :kill-ring (nreverse nodes)))))))

;;; ---------------------------------------------------------------------------
;;; 窗口
;;; ---------------------------------------------------------------------------

(defvar *kill-ring-window* nil
  "最近打开的 kill-ring document 窗口；再按 C-c C-y 时复用。")

(defun kill-ring-window-live-p (frame)
  (and frame
       (member (with-noted-errors () (eikonal.clim:frame-state frame))
               '(:enabled :shrunk))))

(defun show-kill-ring-window ()
  "打开/复用 kill-ring 查看窗口。"
  (let ((frame *kill-ring-window*))
    (if (kill-ring-window-live-p frame)
        (progn
          (eikonal.clim:raise-frame frame)
          (eikonal.clim:redisplay-frame-pane
            frame (document-window-document-pane frame) :force-p t)
          frame)
        (setf *kill-ring-window*
              (eikonal.editor.surface:open-document-window nil
                                    :builder #'kill-ring-document
                                    :title "Kill ring")))))

;;; ---------------------------------------------------------------------------
;;; 跳回来源
;;; ---------------------------------------------------------------------------

(defun kill-ring-editor-frame ()
  "主编辑器 frame：链接从 document 窗口点进来时，*APPLICATION-FRAME* 是那个小窗口，
不能拿它来 SHOW-BUFFER。先找 eikonal frame，再退回最近接管的聊天窗口。"
  (let* ((frame eikonal.clim:*application-frame*)
         (manager (and frame
                       (with-noted-errors () (eikonal.clim:frame-manager frame)))))
    (or (and (typep frame 'eikonal) frame)
        (and manager
             (find-if (lambda (candidate)
                        (typep candidate 'eikonal))
                      (eikonal.clim:frame-manager-frames manager)))
        eikonal.editor.chat:*last-chat-frame*)))

(defmethod base:open-kill-ring-origin ((origin base:kill-ring-origin))
  "回到 ORIGIN 的来源：先找仍打开的缓冲区，没有就按 PATH 重新打开；然后把点放到
kill 当时的行/列并重画。"
  (let* ((frame (kill-ring-editor-frame))
         (buffer (base:kill-ring-origin-buffer origin))
         (path (base:kill-ring-origin-path origin)))
    (unless (and buffer frame (member buffer (eikonal.clim.esa.frame:buffers frame)))
      (when (and path frame)
        (let ((object (with-noted-errors () (open-path (namestring path)))))
          (when object
            (setf buffer (find-buffer-for-object object frame))))))
    (cond
      ((null frame)
       (display-message "找不到主编辑窗口。")
       nil)
      ((null buffer)
       (display-message "来源已关闭：~a"
                             (base:kill-ring-origin-description origin))
       nil)
      (t
       (show-buffer buffer frame)
       (let ((line (base:kill-ring-origin-start-line origin))
             (column (base:kill-ring-origin-start-column origin)))
         (when line
           (with-noted-errors ()
             ;; FM1.5：如果来源缓冲区已经显示在某个 session 里，走 caret/cursor；
             ;; 纯 buffer（没有 surface）才退回 point。
             (let* ((pane (eikonal.editor.surface:document-surface-current-pane))
                    (session (and pane
                                  (eikonal.editor.surface:document-surface-session pane))))
               (if (and session (eq (eikonal.base:session-document session) buffer))
                   (eikonal.base:session-set-caret
                    session
                    (eikonal.buffer:document-line-column-position
                     buffer line (or column 0)))
                   (edit:move-cursor-to-line (edit:point buffer) line (or column 0)))))))
       (refresh-current-pane frame)
       (display-message "来源：~a"
                             (base:kill-ring-origin-description origin))
       t))))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(eikonal.editor.base:define-internal-command (com-list-kill-ring
                                      :name "List kill ring"
                                      :command-table global-table) ()
  "C-c C-y：打开 kill-ring 查看器；每条片段列出预览、来源缓冲区和模式，来源可点。"
  (show-kill-ring-window)
  (display-message "Kill ring：~d 条" (base:kill-ring-length)))

(eikonal.editor.base:define-user-command (list-kill-ring :from com-list-kill-ring :name "List kill ring"
                                                   :command-table global-table) ()
  "用户入口：打开 kill-ring 查看器（C-c C-y）。")

(set-key 'list-kill-ring 'global-table '((#\c :control) (#\y :control)))
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
