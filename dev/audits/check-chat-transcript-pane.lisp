;;; 审计：主聊天面板（surface 版）的窗格几何、只读 session、摊平投影与光标/选区。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-chat-transcript-pane.lisp
;;;
;;; 旧的自绘窗格（CHAT-TRANSCRIPT-BUFFER-PANE）正在被删（T8c-3）：这份审计原来验它的
;;; 行版面/命中/折叠坐标，现在改成验**它替代者**——聊天 surface。窗口里的鼠标、绘制
;;; 坐标仍由 dev/repl 的探针另外验。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-chat-pane-audit/state/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t)
  (ql:quickload "eikonal.chat" :silent t))

;;; ---------------------------------------------------------------------------
;;; 1. 窗格几何：尺寸跟 viewport，region 原点钉在 (0,0)
;;; ---------------------------------------------------------------------------

(let ((pane (make-instance 'eikonal.editor.base::chat-transcript-surface-pane
                           :display-function
                           'eikonal.editor.base:document-surface-display)))
  (check "聊天 surface 是 document-surface-pane"
         (typep pane 'eikonal.editor.base:document-surface-pane))
  ;; 流窗格默认按输出历史决定尺寸；对话画在负坐标上时 viewport 会把窗格放大、再二次
  ;; 滚动，底部就露不出来。尺寸必须钉成 viewport 给的大小、region 原点钉回 (0,0)。
  (let ((sr (eikonal.clim:compose-space pane :width 560 :height 700)))
    (check "聊天 surface 的高度跟 viewport 走"
           (and (= 700 (eikonal.clim:space-requirement-height sr))
                (= 700 (eikonal.clim:space-requirement-max-height sr)))
           (format nil "height=~a" (eikonal.clim:space-requirement-height sr))))
  (eikonal.clim:resize-sheet pane 560 700)
  (multiple-value-bind (x y w h)
      (eikonal.clim:bounding-rectangle* (eikonal.clim:sheet-region pane))
    (check "聊天 surface 的 region 原点钉在 (0,0)"
           (and (zerop x) (zerop y) (= 560 w) (= 700 h))
           (format nil "~a,~a ~a×~a" x y w h)))
  ;; 不带尺寸重算（WINDOW-CLEAR 每帧都这么调）不能缩成 100 那种占位值：高度必须还是
  ;; 当前 region 的 700。
  (let ((sr (eikonal.clim:compose-space pane)))
    (check "不带尺寸重算时高度不缩成占位值"
           (= 700 (eikonal.clim:space-requirement-height sr))
           (format nil "~a×~a"
                   (eikonal.clim:space-requirement-width sr)
                   (eikonal.clim:space-requirement-height sr))))
  (check "聊天 surface 默认跟底"
         (eikonal.editor.base::chat-transcript-surface-follow-p pane))
  (setf (eikonal.editor.base::chat-transcript-surface-follow-p pane) nil)
  (check "聊天 surface 上翻后可停跟"
         (not (eikonal.editor.base::chat-transcript-surface-follow-p pane)))
  ;; 往上移光标 = 读者在翻旧消息：必须停跟，否则下一次流式刷新把视图拉回底部。
  (setf (eikonal.editor.base::chat-transcript-surface-follow-p pane) t)
  (eikonal.editor.base::document-surface-caret-moved pane :up)
  (check "对话区往上移光标会停跟底"
         (not (eikonal.editor.base::chat-transcript-surface-follow-p pane)))
  (setf (eikonal.editor.base::chat-transcript-surface-follow-p pane) t)
  (eikonal.editor.base::document-surface-caret-moved pane :down)
  (check "对话区往下移光标不自动恢复跟底"
         (eikonal.editor.base::chat-transcript-surface-follow-p pane)))

;;; ---------------------------------------------------------------------------
;;; 2. 会话 -> 只读 session -> 摊平投影 -> 字符级光标/选区
;;; ---------------------------------------------------------------------------
;;; 不 graft 窗格：光标位移在这一层按 document 位置算（窗格只提供 session 与 view state），
;;; 这样审计不需要窗口，也就没有 graft 时序问题。绘制/点击的坐标另由窗口审计覆盖。

(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (chat (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message chat :user "问题" :kind :text)
  (eikonal.chat:chat-append-message chat :assistant "正式答案" :kind :text :final-p t)
  (setf (eikonal.editor.base::frame-chat-session frame) chat)
  (let* ((session (eikonal.editor.base::make-chat-transcript-surface-session frame))
         (document (and session (eikonal.base:session-document session)))
         (pane (make-instance 'eikonal.editor.base::chat-transcript-surface-pane
                              :display-function
                              'eikonal.editor.base:document-surface-display)))
    (setf (eikonal.editor.base:document-surface-session pane) session)
    (check "聊天 surface 的 session 是只读的"
           (and session (eikonal.base:session-read-only-p session)))
    (check "聊天 surface 的 session 用 read-only-document-mode"
           (eq (eikonal.base:session-mode session)
               (eikonal.base:find-mode "read-only-document-mode")))
    (check "聊天 document 是摊平投影（没有 message-node 块）"
           (null (loop for index below (eikonal.document:document-node-count document)
                       thereis (typep (eikonal.document:document-node-at document index)
                                      'eikonal.chat:message-node))))
    (check "摊平后每个节点都带消息下标"
           (loop for index below (eikonal.document:document-node-count document)
                 always (integerp (eikonal.chat:chat-flat-node-message
                                   (eikonal.document:document-node-at document index)))))
    ;; 字符级：同一个 text-run 里右移一格只加一个偏移（旧窗格是同样的性质）。
    (let ((node-index (loop for index below (eikonal.document:document-node-count document)
                            when (and (eq (eikonal.document:node-kind
                                           (eikonal.document:document-node-at
                                            document index))
                                          :text)
                                      (>= (length (eikonal.document:node-text
                                                   (eikonal.document:document-node-at
                                                    document index)))
                                          3))
                              return index)))
      (check "摊平投影里有足够长的 text-run 可测字符移动"
             (integerp node-index))
      (when node-index
        (multiple-value-bind (moved-index moved-offset)
            (eikonal.editor.base::%document-surface-move-right
             document node-index 1)
          (check "同一行里右移一格 = 偏移 +1"
                 (and (= moved-index node-index) (= moved-offset 2))
                 (format nil "~s:~s" moved-index moved-offset)))
        (multiple-value-bind (back-index back-offset)
            (eikonal.editor.base::%document-surface-move-left
             document node-index 2)
          (check "左移一格 = 偏移 -1"
                 (and (= back-index node-index) (= back-offset 1))
                 (format nil "~s:~s" back-index back-offset)))
        ;; 选区跨越两个节点，复制出来的文本是非空的。
        (eikonal.editor.base:document-surface-set-caret
         pane (eikonal.document:make-document-position node-index 0))
        (eikonal.editor.base:document-surface-set-mark pane)
        (eikonal.editor.base:document-surface-set-caret
         pane (eikonal.document:make-document-position (1+ node-index) 0))
        (let* ((fragment (eikonal.editor.base:document-surface-copy pane))
               (text (and fragment
                          (eikonal.document:document-fragment-plain-text fragment))))
          (check "摊平投影上能拉出非空选区并复制"
                 (and text (plusp (length text))
                      (search (string-trim '(#\Space #\Newline) text) text))
                 text)))))
  (check "聊天 message-node 块投影仍在（文档窗口用）"
         (let ((document (eikonal.chat:chat-session-document chat)))
           (and (typep (eikonal.document:document-node-at document 0)
                       'eikonal.chat:message-node)
                (= 2 (eikonal.document:document-node-count document))))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(report-audit :label "聊天窗格检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-TRANSCRIPT-PANE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-TRANSCRIPT-PANE-FAILED~%") (uiop:quit 1)))
