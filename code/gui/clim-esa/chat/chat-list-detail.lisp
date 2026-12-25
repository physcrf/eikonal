;;;; chat-list-detail.lisp --- `*Chats*` 底部详情（MD1.2）。
;;;;
;;;; 清单本体、TAB 展开和键位仍归 CHAT-LIST / CHAT-LIST-FOLD；这里只把当前
;;;; 会话的概览交给共享 DETAIL-PANE 宿主显示。默认 TAB 仍展开看消息；底部只放
;;;; 选中会话的元数据 + 最近消息预览，不复制完整消息流。
(cl:in-package #:eikonal.editor.chat)

(defun chats-detail-session-signature (session)
  "详情需要关心的会话状态签名；同一 key 下这些字段变了也要重画。"
  (if session
      (list (eikonal.chat:chat-session-id session)
            (eikonal.chat:chat-session-folder session)
            (eikonal.chat:chat-session-state session)
            (eikonal.chat:chat-session-display-title session)
            (eikonal.chat:chat-session-message-count session)
            (eikonal.chat:chat-session-last-active session)
            (eikonal.chat:chat-session-anchor session))
      :none))

(defun chats-detail-source (buffer)
  "选中会话的 DETAIL-SOURCE；KEY 用落盘会话 id，没有 id 退回会话对象。

BUFFER 是清单缓冲区本身（不是临时窗口）；行表在 CHATS-RENDER 之后才更新，
所以刷新都在渲染/光标移动完成之后显式触发。"
  (eikonal.editor.base:make-detail-source
   :selected (lambda (frame)
               (declare (ignore frame))
               (let ((session (chats-current-session buffer)))
                 (values session
                         (and session (chats-fold-key session)))))
   :render (lambda (pane session inner-x inner-y inner-width inner-height)
             (chats-detail-render pane session
                                  inner-x inner-y inner-width inner-height))
   :height-policy #'eikonal.editor.base:default-detail-height
   :empty-text "（这一行不是对话）"))

(defun chats-detail-main-ink ()
  (eikonal.rich-text:content-face-ink :mode-line eikonal.clim:+gray20+))

(defun chats-detail-muted-ink ()
  (eikonal.rich-text:content-face-ink :shadow eikonal.clim:+gray40+))

(defun chats-detail-faint-ink ()
  (eikonal.rich-text:content-face-ink :mode-line-inactive eikonal.clim:+gray60+))

(defun chats-detail-folder-label (session)
  (case (eikonal.chat:chat-session-folder session)
    (:archived "已归档")
    (:trash "废纸篓")
    (:inbox "正常")
    (t "正常")))

(defun chats-detail-status-label (session)
  (if (eq (eikonal.chat:chat-session-state session) :running)
      "运行中"
      "空闲"))

(defun chats-detail-draw-text (pane text x y width ink &key (text-style nil))
  "把 TEXT 截到 WIDTH 后画在 (X,Y) 的行中线上；放不下就不画。"
  (when (and text (plusp (length text)) (plusp width))
    (let ((fitted (chat-fit-text pane text width)))
      (when fitted
        (if text-style
            (eikonal.clim:with-drawing-options
                (pane :ink ink :text-style text-style)
              (eikonal.clim:draw-text* pane fitted x y :align-y :center))
            (eikonal.clim:with-drawing-options (pane :ink ink)
              (eikonal.clim:draw-text* pane fitted x y :align-y :center)))))))

(defun chats-detail-render (pane session inner-x inner-y inner-width inner-height)
  "在宿主内区画选中会话概览：元数据 + 最近消息预览。"
  (when (and (plusp inner-width) (plusp inner-height))
    (if (null session)
        (chats-detail-draw-text
         pane "（选中一条对话查看概览）"
         inner-x (+ inner-y (floor inner-height 2))
         inner-width (chats-detail-muted-ink))
        (let* ((row-height (max 20 (round (* (design-px base:+dired-row-height+) 0.8))))
               (y (+ inner-y (floor row-height 2)))
               (icon (max 12 (design-px base:+dired-icon-size+)))
               (title-x (+ inner-x icon (max 6 (design-px base:+space-2+))))
               (rows (max 0 (floor inner-height row-height)))
               (title (eikonal.chat:chat-session-display-title session))
               (workspace (chats-workspace-name session))
               (count (eikonal.chat:chat-session-message-count session))
               (last-active (eikonal.chat:chat-session-last-active session))
               (created (eikonal.chat:chat-session-created-at session))
               (folder (chats-detail-folder-label session))
               (state (chats-detail-status-label session)))
          (draw-ui-icon pane :chat
                        inner-x (- y (floor icon 2)) icon
                        :ink (eikonal.rich-text:content-face-ink
                              :link eikonal.clim:+blue+))
          (chats-detail-draw-text
           pane title title-x y (- inner-width (- title-x inner-x))
           (chats-detail-main-ink) :text-style (chats-strong-style))
          (when (>= rows 2)
            (chats-detail-draw-text
             pane (format nil "~a · ~d 条 · ~a · ~a · 最后活动 ~a"
                          workspace count folder state
                          (chats-time-label last-active))
             inner-x (+ y row-height) inner-width (chats-detail-muted-ink)))
          (when (>= rows 3)
            (chats-detail-draw-text
             pane (format nil "创建于 ~a · 最近消息"
                          (chats-time-label created))
             inner-x (+ y (* 2 row-height)) inner-width
             (chats-detail-faint-ink)))
          ;; 最近消息预览：复用清单 TAB 展开用的同一组行，只取最后几条。
          (when (>= rows 4)
            (let ((lines (chats-message-preview-lines
                          (eikonal.chat:chat-session-messages session))))
              (loop for line in lines
                    for row from 3 below rows
                    do (chats-detail-draw-text
                        pane line inner-x (+ y (* row row-height))
                        inner-width (chats-detail-muted-ink)))))))))

(defun chats-detail-mount (frame buffer)
  "在 FRAME 的编辑列底部挂上 BUFFER 的会话详情 source。"
  (when (and (typep frame 'eikonal) buffer)
    (eikonal.editor.base:detail-pane-ensure frame (chats-detail-source buffer))))

(defun chats-detail-tick (frame &key force)
  "清单的选中行/会话元数据变化后刷新详情。FORCE 直接重画。

普通光标移动只比较 source 的稳定 key；重命名/归档/消息数/运行状态等同一会话内的
变化由签名发现并强制重画。"
  (let ((buffer (and (typep frame 'eikonal) (find-chats-buffer frame))))
    (when buffer
      (let* ((session (chats-current-session buffer))
             (signature (chats-detail-session-signature session))
             (old (base:buffer-local-value buffer :chats-detail-signature))
             (changed (not (equal signature old))))
        (when (or force changed)
          (setf (base:buffer-local-value buffer :chats-detail-signature)
                signature)
          (eikonal.editor.base:detail-pane-refresh
           frame :force (or force changed)))))))

(defmethod eikonal.editor.surface:document-surface-caret-moved :after
    ((pane eikonal.editor.surface:document-surface-pane) direction)
  "对话清单里任何光标移动（方向键/翻页/鼠标）都同步底部详情与当前选择的整行蓝底。"
  (declare (ignore direction))
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (buffer (and session (base:session-document session))))
    (when (chats-buffer-p buffer)
      (let ((frame (with-noted-errors () (eikonal.clim:pane-frame pane))))
        (when (typep frame 'eikonal)
          (chats-detail-tick frame)
          (chats-caret-selection-tick pane))))))
