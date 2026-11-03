;;;; chat-presentation-paint.lisp --- 聊天主题外观的绘制层。
;;;;
;;;; 从 CHAT-PRESENTATION.LISP 拆出（LF1 文件大小 ratchet）：气泡、代码卡、表格框、
;;;; 右侧时间、复制按钮以及它们的前景/背景绘制钩子。分组与段落样式仍在
;;;; CHAT-PRESENTATION.LISP —— 那些是「哪些行属于同一条消息/代码块」，这一份只负责
;;;; 「按主题数据画出来」。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 背景：用户气泡、代码卡、表格框
;;; ---------------------------------------------------------------------------

(defvar *chat-presentation-last-auto-dump* 0
  "上次自动倒 dump 的时刻（内部时间），用来限流：最多每 5 秒一份。")

(defun chat-presentation-auto-dump (pane)
  "气泡异常高时把版面 dump 到 `chat-layout-dump-auto.txt'（限流 5 秒一次）。"
  (let ((now (get-internal-real-time)))
    (when (> (- now *chat-presentation-last-auto-dump*)
             (* 5 internal-time-units-per-second))
      (setf *chat-presentation-last-auto-dump* now)
      (ignore-errors (chat-write-layout-dump (eikonal.clim:pane-frame pane))))))

(defun chat-presentation-draw-user-bubbles (pane document layout draw-y scroll pane-height)
  (let ((bubble (eikonal.chat:chat-presentation-value :user-bubble)))
    (when (and (listp bubble) (getf bubble :enabled))
      (let ((radius (or (getf bubble :radius) 20))
            (pad-x (or (getf bubble :padding-x) 14))
            (pad-y (or (getf bubble :padding-y) 5))
            (pad-bottom (or (getf bubble :padding-bottom) 18))
            (ink (chat-presentation-ink
                  (or (getf bubble :face) :chat-user) :background
                  (eikonal.clim:make-rgb-color 0.93 0.96 1.00))))
        (dolist (group (chat-presentation-message-groups document layout))
          (when (eq (chat-presentation-line-role document (first (cdr group))) :user)
            (let ((lines (cdr group)))
              (when (some (lambda (line)
                            (chat-presentation-visible-p line draw-y scroll pane-height))
                          lines)
                (multiple-value-bind (x1 y1 x2 y2)
                    (chat-presentation-group-rect group draw-y pad-x pad-y pad-bottom)
                  (when x1
                    ;; 气泡正常只有几十~一百多像素高。超过 320 就是出问题了（用户
                    ;; 2026-11-03 反复报「撑满界面」）—— **自动倒一份 dump**，省得用户
                    ;; 在忙的时候还要去按 M-x。
                    (when (> (- y2 y1) 320)
                      (chat-presentation-auto-dump pane))
                    (chat-presentation-draw-rounded
                     pane x1 y1 x2 y2 radius ink)))))))))))

(defun chat-presentation-draw-code-cards (pane document layout draw-y scroll pane-height)
  (let ((card (eikonal.chat:chat-presentation-value :code-card)))
    (when (and (listp card) (getf card :enabled))
      (let ((radius (or (getf card :radius) 8))
            (padding (or (getf card :padding) 8))
            (fill (chat-presentation-ink
                   (or (getf card :face) :chat-code) :background
                   (eikonal.clim:make-gray-color 0.955)))
            (border (chat-presentation-ink
                     (or (getf card :border-face) :chat-code-border) :foreground
                     (eikonal.clim:make-gray-color 0.88)))
            (header-ink (chat-presentation-ink
                         (or (getf card :header-face) :chat-code-header)
                         :background (eikonal.clim:make-gray-color 0.92)))
            (content-width (or (document-surface-wrap-width pane) 0)))
        (dolist (group (chat-presentation-code-groups document layout))
          (let* ((lines (cdr group))
                 (first (first lines))
                 (last (car (last lines))))
            (when (and (some (lambda (line)
                               (chat-presentation-visible-p
                                line draw-y scroll pane-height))
                             lines)
                       (plusp content-width)
                       ;; **空的代码卡不画**：没有一行有可见文字时，卡片只剩语言标签和
                       ;; 「复制」按钮，看着就是个莫名其妙的空框（用户 2026-11-03 报）。
                       ;; 这是最后一道闸：投影那边已经丢空围栏了，画这一层再兜一次。
                       (some (lambda (line)
                               (let ((node (chat-presentation-line-node document line)))
                                 (and node
                                      (some (lambda (ch)
                                              (not (or (member ch '(#\Space #\Tab
                                                                    #\Newline #\Return
                                                                    #\`))
                                                       (member (char-code ch)
                                                               '(160 8203 65279)))))
                                            (eikonal.document:node-plain-text node)))))
                             lines))
              (let* ((language (getf (chat-presentation-line-attributes
                                      document first)
                                     :code-language))
                     (header-height (if (getf card :header t) 22 0))
                     (x1 (+ +document-surface-inset+ (- padding)))
                     (x2 (+ +document-surface-inset+ content-width padding))
                     (y1 (- (chat-presentation-line-top first draw-y)
                            padding header-height))
                     ;; 下沿只多出 2px：版面在代码块**下面**不留空，留满 padding 会让框
                     ;; 盖住下一行的上沿，看着像「下一句也被框进去了」（用户 2026-11-03 报）。
                     (y2 (+ (chat-presentation-line-bottom last draw-y) 2)))
                (chat-presentation-draw-rounded
                 pane x1 y1 x2 y2 radius fill)
                (when (plusp header-height)
                  (eikonal.clim:draw-rectangle*
                   pane x1 y1 x2 (+ y1 header-height)
                   :filled t :ink header-ink)
                  (eikonal.clim:with-drawing-options
                      (pane :ink (chat-presentation-ink :shadow :foreground
                                                        (eikonal.clim:make-gray-color 0.45))
                            :text-style (eikonal.clim:make-text-style
                                         :sans-serif :roman :small))
                    ;; 没有语言标签也要有一条抬头：旧视图写 “code”，dsh 的代码卡
                    ;; 同样有头栏。以前只在有语言时画，没语言的卡片内容直接顶到
                    ;; 卡片上沿、复制按钮也压在第一行上。
                    (eikonal.clim:draw-text* pane (if language (string language) "code")
                                             (+ x1 padding)
                                             (- (+ y1 header-height) 6))))
                ;; 边框最后画：标题带和底色都不能盖掉它。
                (eikonal.clim:draw-rectangle* pane x1 y1 x2 y2
                                               :filled nil :line-thickness 1
                                               :ink border)))))))))

(defun chat-presentation-draw-table-frames (pane document layout draw-y scroll pane-height)
  (let ((table (eikonal.chat:chat-presentation-value :table)))
    (when (and (listp table) (getf table :frame))
      (let ((padding (or (getf table :padding) 6))
            (border (chat-presentation-ink
                     (or (getf table :border-face) :chat-table-border) :foreground
                     (eikonal.clim:make-gray-color 0.78)))
            (header-ink (chat-presentation-ink
                         (or (getf table :header-face) :chat-table-header)
                         :background (eikonal.clim:make-gray-color 0.95))))
        (dolist (group (chat-presentation-table-groups document layout))
          (let* ((lines (cdr group))
                 (first (first lines))
                 (last (car (last lines))))
            (when (some (lambda (line)
                          (chat-presentation-visible-p
                           line draw-y scroll pane-height))
                        lines)
              (let* ((max-width (loop for line in lines
                                      maximize (eikonal.typesetting:box-width line)))
                     (x1 (+ +document-surface-inset+ (- padding)))
                     (x2 (+ +document-surface-inset+ max-width padding))
                     (y1 (- (chat-presentation-line-top first draw-y) padding))
                     (y2 (+ (chat-presentation-line-bottom last draw-y) padding)))
                (when (getf table :header)
                  (dolist (line lines)
                    (let ((attributes (chat-presentation-line-attributes document line)))
                      (when (getf attributes :table-header)
                        (eikonal.clim:draw-rectangle*
                         pane x1 y1 x2 (+ (chat-presentation-line-bottom line draw-y)
                                          padding)
                         :filled t :ink header-ink)
                        (eikonal.clim:draw-line*
                         pane x1 (chat-presentation-line-bottom line draw-y)
                         x2 (chat-presentation-line-bottom line draw-y)
                         :line-thickness 1 :ink border)))))
                ;; 外框最后画，表头底色不盖它。
                (eikonal.clim:draw-rectangle* pane x1 y1 x2 y2
                                               :filled nil :line-thickness 1
                                               :ink border)))))))))

(defun chat-presentation-paint-background (pane layout draw-y scroll pane-height)
  "document surface 的背景绘制钩子：按主题数据画画。"
  (when eikonal.chat:*chat-presentation*
    (let ((document (ignore-errors
                     (and (document-surface-session pane)
                          (base:session-document (document-surface-session pane))))))
      (when document
        (chat-presentation-draw-user-bubbles
         pane document layout draw-y scroll pane-height)
        (chat-presentation-draw-code-cards
         pane document layout draw-y scroll pane-height)
        (chat-presentation-draw-table-frames
         pane document layout draw-y scroll pane-height)))))

;;; ---------------------------------------------------------------------------
;;; 前景：用户消息右侧的时间
;;; ---------------------------------------------------------------------------

(defun chat-presentation-time-label (timestamp)
  (when (integerp timestamp)
    (multiple-value-bind (second minute hour) (decode-universal-time timestamp)
      (declare (ignore second))
      (format nil "~2,'0d:~2,'0d" hour minute))))

(defun chat-presentation-draw-times (pane document layout draw-y scroll pane-height)
  (when (eikonal.chat:chat-presentation-right-time-p)
    (let ((bubble (eikonal.chat:chat-presentation-value :user-bubble))
          (ink (chat-presentation-ink :shadow :foreground
                                      (eikonal.clim:make-gray-color 0.55)))
          (style (eikonal.clim:make-text-style :sans-serif :roman :small)))
      (when (listp bubble)
        (let ((pad-x (or (getf bubble :padding-x) 14))
              (pad-top (or (getf bubble :padding-y) 5))
              (pad-bottom (or (getf bubble :padding-bottom) 18)))
          (dolist (group (chat-presentation-message-groups document layout))
            (when (eq (chat-presentation-line-role
                       document (first (cdr group)))
                      :user)
              (let* ((lines (cdr group))
                     (timestamp (getf (chat-presentation-line-attributes
                                       document (first lines))
                                      :timestamp))
                     (label (chat-presentation-time-label timestamp)))
                (when (and label
                           (some (lambda (line)
                                   (chat-presentation-visible-p
                                    line draw-y scroll pane-height))
                                 lines))
                  (multiple-value-bind (x1 y1 x2 y2)
                      (chat-presentation-group-rect
                       group draw-y pad-x pad-top pad-bottom)
                    (declare (ignore x1 y1))
                    (let ((width (ignore-errors
                                   (eikonal.clim:stream-string-width pane label))))
                      (when (and width (< (+ width pad-x pad-x) (- x2 x1)))
                        (eikonal.clim:with-drawing-options
                            (pane :ink ink :text-style style)
                          (eikonal.clim:draw-text*
                           pane label
                           (- x2 pad-x width)
                           (- y2 6)))))))))))))))

(defun chat-presentation-paint-foreground (pane layout draw-y scroll pane-height)
  "document surface 的前景绘制钩子：右侧时间、代码卡/表格的复制按钮。"
  (if eikonal.chat:*chat-presentation*
      (let ((document (ignore-errors
                       (and (document-surface-session pane)
                            (base:session-document (document-surface-session pane))))))
        (when document
          (chat-presentation-draw-times pane document layout draw-y scroll pane-height)
          (chat-presentation-draw-actions pane document layout draw-y scroll pane-height)))
      (ignore-errors (setf (document-surface-action-regions pane) nil
                       (document-surface-hover-action pane) nil))))


;;; ---------------------------------------------------------------------------
;;; 交互：代码卡 / 表格右上角的“复制”
;;; ---------------------------------------------------------------------------

(defun chat-presentation-line-text (line)
  "一行里所有文字盒的文本（对象盒跳过）。"
  (with-output-to-string (out)
    (dolist (box (eikonal.typesetting:line-box-boxes line))
      (when (eikonal.typesetting:text-box-p box)
        (write-string (eikonal.typesetting:text-box-string box) out)))))

(defun chat-presentation-group-text (group)
  "一组行的纯文本：逐行拼接，换行分隔。"
  (with-output-to-string (out)
    (loop for line in (cdr group)
          for first = t then nil
          do (unless first (terpri out))
             (write-string (chat-presentation-line-text line) out))))

(defun chat-presentation-copy-button (pane x1 y1 x2 y2 kind text key hovered)
  "画一个“复制”小按钮并回答它的命中区 (X1 Y1 X2 Y2)；TEXT 是点击后复制的文本。"
  (let* ((label "复制")
         (width (or (ignore-errors (eikonal.clim:stream-string-width pane label)) 28))
         (button-width (+ width 10))
         (button-height 16)
         (bx1 (- x2 button-width 2))
         (bx2 (- x2 2))
         (by1 (+ y1 2))
         (by2 (+ by1 button-height)))
    (when hovered
      (chat-presentation-draw-rounded
       pane bx1 by1 bx2 by2 4
       (chat-presentation-ink :highlight :background
                              (eikonal.clim:make-gray-color 0.90))))
    (eikonal.clim:with-drawing-options
        (pane :ink (if hovered
                       (chat-presentation-ink :link :foreground
                                              eikonal.clim:+blue+)
                       (chat-presentation-ink :shadow :foreground
                                              (eikonal.clim:make-gray-color 0.55)))
              :text-style (eikonal.clim:make-text-style :sans-serif :roman :small))
      (eikonal.clim:draw-text* pane label (+ bx1 5) (- by2 4)))
    (list bx1 by1 bx2 by2 :copy text :kind kind :key key)))

(defun chat-presentation-code-action-region (pane document group draw-y scroll pane-height card)
  "一个代码卡组的“复制”命中区；不可见给 NIL。"
  (let* ((lines (cdr group))
         (first (first lines))
         (padding (or (getf card :padding) 8))
         (content-width (or (document-surface-wrap-width pane) 0))
         (header-height (if (getf card :header t) 22 0)))
    (when (and (plusp content-width)
               (some (lambda (line)
                       (chat-presentation-visible-p line draw-y scroll pane-height))
                     lines))
      (let* ((x1 (+ +document-surface-inset+ (- padding)))
             (x2 (+ +document-surface-inset+ content-width padding))
             (y1 (- (chat-presentation-line-top first draw-y)
                    padding header-height))
             (key (list :code (eikonal.typesetting:line-box-node-first first))))
        (chat-presentation-copy-button
         pane x1 y1 x2 y1 :code
         (chat-presentation-group-text group)
         key
         (equal (ignore-errors (document-surface-hover-action pane)) key))))))

(defun chat-presentation-table-action-region (pane document group draw-y scroll pane-height table)
  "一个表格组的“复制”命中区；不可见给 NIL。"
  (let* ((lines (cdr group))
         (first (first lines))
         (last (car (last lines)))
         (padding (or (getf table :padding) 6)))
    (when (some (lambda (line)
                  (chat-presentation-visible-p line draw-y scroll pane-height))
                lines)
      (let* ((max-width (loop for line in lines
                              maximize (eikonal.typesetting:box-width line)))
             (x1 (+ +document-surface-inset+ (- padding)))
             (x2 (+ +document-surface-inset+ max-width padding))
             ;; 复制按钮放表格**里面**，并且在表头那一行里**竖直居中**：以前浮在表格
             ;; 上沿外面 18px（跑到表格外），改到框内之后又贴上沿（偏高）—— 用户
             ;; 2026-11-03 两次都报了。按钮高 16（见 CHAT-PRESENTATION-COPY-BUTTON），
             ;; 所以「居中」= 行高减 16 的一半。
             (y1 (+ (chat-presentation-line-top first draw-y)
                    (max 0 (round (- (eikonal.typesetting:box-height first) 16) 2))))
             (key (list :table (eikonal.typesetting:line-box-node-first first))))
        (chat-presentation-copy-button
         pane x1 y1 x2 y1 :table
         (chat-presentation-group-text group)
         key
         (equal (ignore-errors (document-surface-hover-action pane)) key))))))

(defun chat-presentation-draw-actions (pane document layout draw-y scroll pane-height)
  "给可见的代码卡/表格画“复制”按钮，并把命中区存回 PANE。"
  (let ((regions '())
        (card (eikonal.chat:chat-presentation-value :code-card))
        (table (eikonal.chat:chat-presentation-value :table)))
    (when (and (listp card) (getf card :enabled))
      (dolist (group (chat-presentation-code-groups document layout))
        (let ((region (chat-presentation-code-action-region
                       pane document group draw-y scroll pane-height card)))
          (when region (push region regions)))))
    (when (and (listp table) (getf table :frame))
      (dolist (group (chat-presentation-table-groups document layout))
        (let ((region (chat-presentation-table-action-region
                       pane document group draw-y scroll pane-height table)))
          (when region (push region regions)))))
    (ignore-errors (setf (document-surface-action-regions pane) (nreverse regions)))))

(defun chat-presentation-region-at (pane x y)
  "PANE 当前生效的交互区里包含 (X, Y) 的那个；没有给 NIL。"
  (find-if (lambda (region)
             (destructuring-bind (x1 y1 x2 y2 &rest rest) region
               (declare (ignore rest))
               (and (<= x1 x x2) (<= y1 y y2))))
           (document-surface-action-regions pane)))
