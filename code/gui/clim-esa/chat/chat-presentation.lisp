;;; chat-presentation.lisp --- 聊天转录的主题化外观（绘制层）。
;;;
;;; 本文件只做**通用绘制**：按 EIKONAL.CHAT:*CHAT-PRESENTATION* 里的数据，把用户气泡、
;;; 代码卡、表格框、右侧时间画到 document surface 上；具体长什么样由主题决定（见
;;; code/themes/eikonal-chat-dsh/）。没有 presentation 时什么都不画，surface 仍是
;;; 通用文档窗格。
;;;
;;; 数据提示（:MESSAGE / :ROLE / :KIND / :CODE / :CODE-LANGUAGE / :TABLE-ROW /
;;; :TABLE-HEADER / :TIMESTAMP）由 eikonal.chat 的摊平投影与 eikonal.markdown 的块转换
;;; 提供；本文件只消费，不解析文本。

(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 读版面：一行属于哪条消息 / 是不是代码 / 是不是表格
;;; ---------------------------------------------------------------------------

(defun chat-presentation-line-node (document line)
  "LINE 的第一个盒对应的 document 节点；空行/越界给 NIL。"
  (let ((boxes (eikonal.typesetting:line-box-boxes line)))
    (when (and document boxes)
      (let ((index (eikonal.typesetting:line-box-node-first line)))
        (when (< index (eikonal.document:document-node-count document))
          (eikonal.document:document-node-at document index))))))

(defun chat-presentation-line-attributes (document line)
  (let ((node (chat-presentation-line-node document line)))
    (and node (eikonal.document:node-attributes node))))

(defun chat-presentation-line-top (line draw-y)
  (+ draw-y (eikonal.typesetting:line-box-y line)))

(defun chat-presentation-line-bottom (line draw-y)
  (+ draw-y
     (eikonal.typesetting:line-box-y line)
     (eikonal.typesetting:box-height line)))

(defun chat-presentation-visible-p (line draw-y scroll pane-height)
  (and (> (chat-presentation-line-bottom line draw-y) scroll)
       (< (chat-presentation-line-top line draw-y) (+ scroll pane-height))))

;;; ---------------------------------------------------------------------------
;;; 分组
;;; ---------------------------------------------------------------------------

(defun chat-presentation-group-lines (document layout key-function)
  "按 KEY-FUNCTION (ATTRIBUTES) 的返回值把连续完整行分组。

返回 ((KEY . LINES) ...)；KEY 为 NIL 的行不参与，也不打断当前组。"
  (let ((groups '())
        (current '())
        (current-key nil))
    (flet ((flush ()
             (when current
               (push (cons current-key (nreverse current)) groups)
               (setf current '() current-key nil))))
      (loop for line across (eikonal.typesetting:layout-lines layout)
            for attributes = (chat-presentation-line-attributes document line)
            for key = (and attributes (funcall key-function attributes))
            do (cond
                 ((null key)
                  ;; 空行/额外节点：留在组里当间隔，但不改 key。
                  nil)
                 ((equal key current-key)
                  (push line current))
                 (t
                  (flush)
                  (setf current (list line) current-key key))))
      (flush))
    (nreverse groups)))

(defvar *chat-presentation-group-cache* (make-hash-table :test #'eq :weakness :key)
  "版面对象 → (VERSION . ((KIND . GROUPS) ...))。

分组只跟版面有关，而版面在两次重绘之间是同一份。以前每次重绘都从头分组：2000 条消息
（约 4000 行）要分三遍组、每行还要取节点属性 —— 一次重绘十几毫秒，光标移动就卡在这里
（用户 2026-11-02 报）。缓存按 (版面, 版本) 认，版面一改就重算。")

(defun chat-presentation-groups (document layout kind key-function)
  "版面 LAYOUT 上按 KIND 缓存的分组；没有就现算并记下。"
  (let* ((version (eikonal.typesetting:layout-version layout))
         (entry (gethash layout *chat-presentation-group-cache*))
         (fresh (and entry (eql version (car entry))))
         (hit (and fresh (assoc kind (cdr entry)))))
    (if hit
        (cdr hit)
        (let ((groups (chat-presentation-group-lines document layout key-function)))
          (setf (gethash layout *chat-presentation-group-cache*)
                (cons version
                      (acons kind groups (if fresh (cdr entry) '()))))
          groups))))

(defun chat-presentation-message-groups (document layout)
  "按 :MESSAGE 分成消息组；返回 ((MESSAGE . LINES) ...)。"
  (chat-presentation-groups
   document layout :message (lambda (attributes) (getf attributes :message))))

(defun chat-presentation-code-groups (document layout)
  (chat-presentation-groups
   document layout :code (lambda (attributes) (and (getf attributes :code) t))))

(defun chat-presentation-table-groups (document layout)
  (chat-presentation-groups
   document layout :table (lambda (attributes) (and (getf attributes :table-row) t))))

;;; ---------------------------------------------------------------------------
;;; 小工具：颜色、圆角矩形、消息矩形
;;; ---------------------------------------------------------------------------

(defun chat-presentation-ink (face attribute fallback)
  (or (ignore-errors (theme:face-ink face attribute nil)) fallback))

(defun chat-presentation-draw-rounded (pane x1 y1 x2 y2 radius ink)
  (when (and (< x1 x2) (< y1 y2))
    (let* ((width (- x2 x1))
           (height (- y2 y1))
           (radius (max 0 (min radius (floor width 2) (floor height 2)))))
      (if (plusp radius)
          (eikonal.clim.extensions:draw-rounded-rectangle*
           pane x1 y1 x2 y2 :radius radius :filled t :ink ink)
          (eikonal.clim:draw-rectangle* pane x1 y1 x2 y2 :filled t :ink ink)))))

(defun chat-presentation-group-rect (group draw-y pad-x pad-top &optional (pad-bottom pad-top))
  "一组行（同一消息）的矩形 (values X1 Y1 X2 Y2)；没有盒给 NIL。"
  (let ((lines (cdr group))
        (min-x nil)
        (max-x nil)
        (top nil)
        (bottom nil))
    (dolist (line lines)
      (let ((boxes (eikonal.typesetting:line-box-boxes line)))
        (when boxes
          (let ((left (eikonal.typesetting:box-x (first boxes)))
                (right (+ (eikonal.typesetting:box-x (first boxes))
                          (eikonal.typesetting:box-width line))))
            (setf min-x (if min-x (min min-x left) left)
                  max-x (if max-x (max max-x right) right)))
          (setf top (if top (min top (chat-presentation-line-top line draw-y))
                        (chat-presentation-line-top line draw-y)))
          (setf bottom (if bottom
                           (max bottom (chat-presentation-line-bottom line draw-y))
                           (chat-presentation-line-bottom line draw-y))))))
    (when (and min-x max-x top bottom)
      (values (+ +document-surface-inset+ min-x (- pad-x))
              (- top pad-top)
              (+ +document-surface-inset+ max-x pad-x)
              (+ bottom pad-bottom)))))

(defun chat-presentation-line-role (document line)
  "LINE 所属消息的角色（:user / :assistant …）；没有属性就给 NIL。

**别再按消息号从头扫版面**：老写法每条消息都把整份版面扫一遍，一次重绘是 O(消息数²)，
2000 条消息实测 16 ms/次 —— 光标移动的卡顿就出在这里（用户 2026-11-02 报）。组里第一行
的属性本来就有 :ROLE，O(1) 就够。"
  (let ((attributes (chat-presentation-line-attributes document line)))
    (and attributes (getf attributes :role))))

;;; ---------------------------------------------------------------------------
;;; 背景：用户气泡、代码卡、表格框
;;; ---------------------------------------------------------------------------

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
                       (plusp content-width))
              (let* ((language (getf (chat-presentation-line-attributes
                                      document first)
                                     :code-language))
                     (header-height (if (and language (getf card :header t)) 22 0))
                     (x1 (+ +document-surface-inset+ (- padding)))
                     (x2 (+ +document-surface-inset+ content-width padding))
                     (y1 (- (chat-presentation-line-top first draw-y)
                            padding header-height))
                     (y2 (+ (chat-presentation-line-bottom last draw-y) padding)))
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
                    (eikonal.clim:draw-text* pane (string language)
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
;;; 排版：用户消息按主题的最大宽度右对齐 + 消息间距
;;; ---------------------------------------------------------------------------

(defun chat-paragraph-style (nodes width)
  "段落样式：聊天主题的用户消息右对齐/限宽，消息首行留间距。

NODES 是一段（在摊平投影里就是一行）的节点；WIDTH 是可用宽度。返回
`(:width :align :align-width :group :before)` 或 NIL。"
  (when (and eikonal.chat:*chat-presentation* nodes)
    (let* ((attributes (eikonal.document:node-attributes (first nodes)))
           (message (getf attributes :message))
           (role (getf attributes :role))
           (kind (getf attributes :kind))
           (first-p (getf attributes :message-first))
           (bubble (eikonal.chat:chat-presentation-value :user-bubble))
           (style '()))
      ;; 消息首行：按消息类型留间距（dsh 的 12/4px）。
      (when first-p
        (let ((gap (if (eq kind :text)
                       (eikonal.chat:chat-presentation-gap :message 16)
                       (eikonal.chat:chat-presentation-gap :process 4))))
          (when (and gap (plusp gap))
            (setf (getf style :before) gap))))
      ;; 代码卡有语言头时，第一行给抬头留出高度（painter 在那个空隙里画语言），
      ;; 再留 8px 和上一块隔开。
      (when (getf attributes :code-language)
        (incf (getf style :before 0)
              (if (eikonal.chat:chat-presentation-feature :code-card)
                  30 0)))
      ;; 表格第一行上方也留 8px，不要贴着上一段正文。
      (when (getf attributes :table-header)
        (incf (getf style :before 0) 8))
      ;; 用户消息：按 82% 宽折行，整条消息贴右；同一 :MESSAGE 的行是一组。
      (when (and (eq role :user)
                 (listp bubble)
                 (getf bubble :enabled))
        (let ((max-width (or (getf bubble :max-width) 0.82)))
          (setf (getf style :width) (* width max-width)
                (getf style :align) :right
                (getf style :align-width) width
                (getf style :group) (cons :message message))))
      (when style style))))

;;; ---------------------------------------------------------------------------
;;; 过程行图标：行内对象的尺寸与绘制
;;; ---------------------------------------------------------------------------

(defmethod inline-object-metrics ((object eikonal.chat:chat-icon-object) stream)
  "图标在行内占一个 +CHAT-ICON-BOX+ 见方的盒子，坐在基线上。"
  (declare (ignore stream))
  (values +chat-icon-box+ +chat-icon-box+ 0))

(defmethod draw-inline-object ((object eikonal.chat:chat-icon-object) stream x y ascent)
  "在 (X, Y) 的基线上把图标画进 ASCENT 高的盒子里。"
  (chat-draw-category-icon stream (eikonal.chat:chat-icon-category object)
                           x (- y ascent)))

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
         (language (getf (chat-presentation-line-attributes document first)
                         :code-language))
         (header-height (if (and language (getf card :header t)) 22 0)))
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
             ;; 复制按钮放表格**上方**右侧：表格很窄，压在表头会盖住文字；下方又
             ;; 会撞上紧跟的代码卡。
             (y1 (- (chat-presentation-line-top first draw-y) padding 18))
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
