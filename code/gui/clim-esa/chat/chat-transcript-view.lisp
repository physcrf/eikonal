;;;; chat-transcript-view.lisp --- 缓冲区窗格的富文本视图
;;;;
;;;; 聊天窗格（CHAT-TRANSCRIPT-BUFFER-PANE）把一段对话排成照 dsh web 对齐的界面：
;;;; Markdown 标题 / 行内代码 / 代码卡 / 表格 / 用户淡蓝气泡 / 折叠行的灰与图标 / 报错红。
;;;;
;;;; 这个文件先把「一条消息怎么排」做成**带样式的行**：
;;;;
;;;;   - LINES：每一行一个字符串（光标 / 选区仍然按 (行, 列) 走，坐标不变成像素）；
;;;;   - LINE-RUNS：与 LINES 平行，每行一串 run，run 带 :STYLE / :INK / :KIND；
;;;;   - LINE-META：行级信息（这条消息、这一行是不是代码卡 / 表格 / 用户气泡、
;;;;     折叠项、图标、右对齐、悬挂缩进……）。
;;;;
;;;; 然后按窗格宽度折行并只画**最后一页**（页的滚动仍在 CHAT-TRANSCRIPT-BUFFER-SCROLL，
;;;; 0 = 最新一页）。折行按 run 自己的字宽量（标题大一号、代码小一号），所以光标方块、
;;;; 选区、点击落点仍然与看到的字对得上。
;;;;
;;;; 这些行只描述样式，不直接写输出记录（真正画在文件后半的 DISPLAY 里）；解析仍走
;;;; 语言中立层
;;;; （EIKONAL.CHAT 的 CHAT-MARKDOWN-BLOCKS / CHAT-TRANSCRIPT-ITEMS / 折叠摘要）。

(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 字宽 / run / 行
;;; ---------------------------------------------------------------------------

(defparameter +chat-fold-arrow-width+ (round (* 12 *ui-scale*))
  "展开后替换类别图标的向下箭头宽度（画在原来那个图标框里）。")

(defparameter +chat-fold-arrow-height+ (round (* 8 *ui-scale*))
  "向下箭头的高度。")

(defparameter +chat-fold-body-indent+ (round (* 16 *ui-scale*))
  "展开后的正文比摘要文字再往里缩多少。

摘要行与下一项的摘要行同一个缩进；正文不再缩进的话，下一项看起来就像上一项的正文
（用户 2026-10-22 报「展开第一条，第二条 description 也像被展开了」）。多缩这一档，
展开内容与后面的折叠行一眼能分开。")

(defvar *chat-transcript-char-width-cache* (make-hash-table :test #'equal)
  "文本样式 + 字符 → 像素宽。新窗格一页几十行，按字符现量会把翻页拖慢；
折行与光标定位都吃这张表。")

(defvar *chat-transcript-message-lines-cache*
  (make-hash-table :test #'eq :weakness :key)
  "消息对象 → 已经排好的显示行（文本 / 样式 / 元数据）。
一条消息落定之后不会再变；每次追加新消息都把三千条重新解析一遍 Markdown 是浪费。
值里带一份正文对象与 LABEL，流式改字 / 换前缀时自动失效。")

(defvar *chat-transcript-line-wrap-cache*
  (make-hash-table :test #'eq :weakness :key)
  "行 plist → (宽度 . 折好的屏幕段)。行对象按 EQ 复用（见上一条），
所以追加一条消息只折新来的那几行，前面的页不用重排。")

(defun chat-transcript-style-key (style)
  "文本样式在字宽缓存里的键（族 / face / 字号；nil 就是窗格默认那档）。"
  (let ((style (or style *info-pane-text-style*)))
    (list (eikonal.clim:text-style-family style)
          (eikonal.clim:text-style-face style)
          (eikonal.clim:text-style-size style))))

(defun chat-transcript-char-width (pane character style)
  "CHARACTER 在 STYLE 下**实际排版步进**（像素）；量不到按半字号算。

不能直接用 `STREAM-CHARACTER-WIDTH`：在 Noto Sans Mono CJK 里它对拉丁字返回的是字形
墨宽（A=13、D=15），而窗格实际排出来的步进是 13。逐字累加墨宽会让光标越走越偏——
「ABCD」之后方块就压到右边那个字上（用户 2026-10-22 报的「显示的字符和真实字符错位」）。
`STREAM-STRING-WIDTH` 给的是排版步进，和 DRAW-TEXT* 的落点一致。"
  (let* ((style (or style *info-pane-text-style*))
         (key (cons (chat-transcript-style-key style) (char-code character))))
    (or (gethash key *chat-transcript-char-width-cache*)
        (setf (gethash key *chat-transcript-char-width-cache*)
              (max 1 (or (and (ignore-errors (eikonal.clim:sheet-grafted-p pane))
                              (ignore-errors
                                (eikonal.clim:with-text-style (pane style)
                                  (eikonal.clim:stream-string-width
                                   pane (string character)))))
                         ;; 无窗口审计 / 刚造出窗格：没有 medium 可量，退回字符接口。
                         (ignore-errors
                           (eikonal.clim:with-text-style (pane style)
                             (eikonal.clim:stream-character-width pane character)))
                         (round (* 0.5 *font-size*))))))))

(defun chat-transcript-code-font-size ()
  "代码块字号（比正文小一档，照 dsh web 的代码块比例）。"
  (max 9 (round (* 22 *ui-scale*))))

(defun chat-transcript-run-at (runs column)
  "RUNS 里盖住 COLUMN 的那一条；列落在行尾时给最后一条。"
  (or (find-if (lambda (run)
                 (and (<= (getf run :start) column)
                      (< column (getf run :end))))
               runs)
      (car (last runs))))

(defun chat-transcript-run-style-at (runs column)
  (let ((run (chat-transcript-run-at runs column)))
    (and run (getf run :style))))

(defun chat-transcript-run-ink-at (runs column)
  (let ((run (chat-transcript-run-at runs column)))
    (and run (getf run :ink))))

(defun chat-transcript-text-width (pane string runs &optional (start 0) (end (length string)))
  "STRING 的 [START, END) 在 RUNS 各自的样式下排出来有多宽。

按**每一段 run 的子串**量 `STREAM-STRING-WIDTH`，而不是逐字累加：后者会把字形的墨宽
当成步进（见 CHAT-TRANSCRIPT-CHAR-WIDTH）。"
  (let ((end (min end (length string))))
    (loop with index = start
          while (< index end)
          for run = (chat-transcript-run-at runs index)
          for style = (or (and run (getf run :style)) *info-pane-text-style*)
          for run-end = (min end (if run (getf run :end) end))
          sum (or (ignore-errors
                    (eikonal.clim:with-text-style (pane style)
                      (eikonal.clim:stream-string-width
                       pane (subseq string index run-end))))
                  ;; 无 medium（无窗口审计）：逐字退回字符宽度接口。
                  (loop for char-index from index below run-end
                        for char-style = (or (and (chat-transcript-run-at runs char-index)
                                                  (getf (chat-transcript-run-at
                                                         runs char-index)
                                                        :style))
                                             *info-pane-text-style*)
                        sum (chat-transcript-char-width
                             pane (char string char-index) char-style)))
          do (setf index (max (1+ index) run-end)))))

(defun chat-transcript-string-columns (string)
  "按等宽网格算 STRING 占几列（拉丁 1、汉字 / 全角 2）。表格列宽用它，不必先开窗。"
  (loop for character across string
        sum (if (> (char-code character) 127) 2 1)))

(defun chat-transcript-line (pieces &key meta)
  "把若干 (TEXT STYLE INK KIND) 拼成一行；Pieces 允许空串（空行）。
返回 plist：:TEXT / :RUNS / :META。"
  (let ((text (make-string-output-stream))
        (runs '())
        (column 0))
    (dolist (piece pieces)
      (destructuring-bind (string style ink kind) piece
        (when (and string (plusp (length string)))
          (write-string string text)
          (push (list :start column
                      :end (+ column (length string))
                      :text string
                      :style style
                      :ink ink
                      :kind kind)
                runs)
          (incf column (length string)))))
    (list :text (get-output-stream-string text)
          :runs (nreverse runs)
          :meta meta)))

(defun chat-transcript-line-blank-p (line)
  (zerop (length (string-trim '(#\Space #\Tab) (getf line :text)))))

;;; ---------------------------------------------------------------------------
;;; 消息 → 行
;;; ---------------------------------------------------------------------------

(defun chat-transcript-markdown-pieces (runs base-style base-ink
                                        &key size family ink)
  "把 Markdown 的 run 表翻成这块视图要的 (TEXT STYLE INK KIND) 片段。"
  (let ((pieces '()))
    (dolist (run runs)
      (let ((text (or (getf run :text) "")))
        (when (plusp (length text))
          (push (list text
                      (chat-markdown-run-style run base-style size family)
                      (cond ((getf run :link) eikonal.clim:+blue+)
                            ((getf run :code) eikonal.clim:+dark-red+)
                            (t (or ink base-ink)))
                      (cond ((getf run :link) :link)
                            ((getf run :code) :inline-code)
                            ((getf run :bold) :bold)
                            ((getf run :italic) :italic)
                            (t nil)))
                pieces))))
    (nreverse pieces)))

(defun chat-transcript-plain-message-lines (message &key label)
  "一条非 Markdown 的消息：整段纯文本，可选行内前缀（问题 / 出错 / 打断……）。
只把消息自己的正文分行；前缀只加在第一行。"
  (let* ((text (string-right-trim '(#\Newline #\Return)
                                   (chat:chat-message-text message)))
         (style (chat-message-text-style message))
         (ink (chat-message-ink message))
         (prefix (if label
                     (if (eq (chat:chat-message-kind message) :error)
                         (concatenate 'string "● " (chat-message-label message))
                         (chat-message-label message))
                     ""))
         (lines (uiop:split-string text :separator '(#\Newline)))
         (lines (or lines (list ""))))
    (loop for line in lines
          for index from 0
          collect (chat-transcript-line
                   (append (when (and (zerop index) (plusp (length prefix)))
                             (list (list prefix style ink :label)))
                           (list (list line style ink nil)))
                   :meta (list :message message :ink ink :style style)))))

(defun chat-transcript-user-message-lines (message)
  "你自己发的那条：整块靠右、淡蓝填充，时间写在正文下面。
折行宽度留给气泡（+CHAT-USER-MESSAGE-MAX-WIDTH-FRACTION+），绘制时按右沿贴齐。"
  (let* ((text (string-right-trim '(#\Newline #\Return)
                                   (chat:chat-message-text message)))
         (style (chat-message-text-style message))
         (ink (chat-message-ink message))
         (lines (or (uiop:split-string text :separator '(#\Newline))
                    (list "")))
         (meta (list :message message
                     :user t
                     :align :right
                     :group (cons :user message)
                     :group-kind :user
                     :ink ink
                     :style style
                     :right-margin +chat-user-message-right-margin+
                     :max-width-fraction +chat-user-message-max-width-fraction+))
         (body (loop for line in lines
                     collect (chat-transcript-line
                              (list (list line style ink nil))
                              :meta meta))))
    (multiple-value-bind (time-meta time-style)
        (let ((time (chat-format-message-time message)))
          (if time
              (values meta
                      (eikonal.clim:make-text-style
                       :fix :roman (max 9 (- *font-size* 6))))
              nil))
      (declare (ignore time-meta))
      (if time-style
          (append body
                  (let ((time (chat-format-message-time message)))
                    (list (chat-transcript-line
                           (list (list time time-style +chat-fold-ink+ :time))
                           :meta (append meta (list :time t))))))
          body))))

(defun chat-transcript-table-lines (block base-style base-ink)
  "把 Markdown 表格排成等宽字符网格：表头加粗、竖线 `│`、表头下一条 `─`。
列宽按汉字 2 列算；绘制层再给表头铺底色 / 整张表套外框。"
  (let* ((header (getf block :header))
         (rows (getf block :rows))
         (aligns (getf block :aligns))
         (columns (length header)))
    (when (and header (plusp columns))
      (let* ((widths
               (loop for column below columns
                     collect (max 3
                                  (loop for cells in (cons header rows)
                                        maximize (chat-transcript-string-columns
                                                  (or (nth column cells) ""))))))
             (fit (lambda (text width align)
                    (let* ((text (or text ""))
                           (count (chat-transcript-string-columns text))
                           (padding (max 0 (- width count)))
                           (left (case align
                                   (:right padding)
                                   (:center (floor padding 2))
                                   (t 0)))
                           (right (- padding left)))
                      (concatenate 'string
                                   (make-string left :initial-element #\Space)
                                   text
                                   (make-string right :initial-element #\Space)))))
             (join (lambda (cells)
                     (format nil "~{~a~^ │ ~}"
                             (loop for cell in cells
                                   for width in widths
                                   for align in aligns
                                   collect (funcall fit cell width align)))))
             (header-text (funcall join header))
             (separator (make-string (chat-transcript-string-columns header-text)
                                     :initial-element #\─))
             (header-style (eikonal.clim:merge-text-styles
                            (eikonal.clim:make-text-style nil :bold nil)
                            base-style))
             (lines (list (chat-transcript-line
                           (list (list header-text header-style base-ink :table-header))
                           :meta (list :table t :table-header t :table-first t))
                          (chat-transcript-line
                           (list (list separator base-style eikonal.clim:+gray+ :table-rule))
                           :meta (list :table t)))))
        (dolist (row rows)
          (push (chat-transcript-line
                 (list (list (funcall join row) base-style base-ink :table-cell))
                 :meta (list :table t))
                lines))
        (setf lines (nreverse lines))
        (when lines
          (setf (getf (getf (car (last lines)) :meta) :table-last) t))
        lines))))

(defun chat-transcript-markdown-lines (message)
  "助手正常回答的 Markdown → 带样式的行。块规则与语言中立层完全同源
（EIKONAL.CHAT 的 CHAT-MARKDOWN-BLOCKS），这里只决定行怎么排。"
  (let* ((base-style (chat-message-text-style message))
         (base-ink (chat-message-ink message))
         (blocks (chat:chat-message-markdown-blocks message))
         (out '()))
    (labels ((emit (line) (push line out))
             (emit-blank ()
               (unless (and out (chat-transcript-line-blank-p (first out)))
                 (emit (chat-transcript-line '() :meta '(:kind :blank)))))
             (emit-inline (runs &key meta size family ink)
               (emit (chat-transcript-line
                      (chat-transcript-markdown-pieces
                       runs base-style base-ink :size size :family family :ink ink)
                      :meta (append (list :message message :ink base-ink
                                          :style base-style)
                                    meta)))))
      (loop while blocks
            do (let ((block (first blocks)))
                 (case (getf block :kind)
                   (:blank
                    (emit-blank)
                    (pop blocks))
                   (:rule
                    (emit (chat-transcript-line
                           (list (list (make-string 48 :initial-element #\─)
                                       base-style eikonal.clim:+gray+ :rule))
                           :meta (list :message message :kind :rule :ink base-ink
                                       :style base-style)))
                    (pop blocks))
                   (:heading
                    (let* ((level (or (getf block :level) 1))
                           (size (chat-heading-size level)))
                      (emit-blank)
                      (emit-inline (getf block :runs)
                                   :meta (list :kind :heading :level level)
                                   :size size
                                   :family *chat-heading-font-family*)
                      (emit-blank)
                      (pop blocks)))
                   (:code
                    (let ((codes '()))
                      (loop while (and blocks
                                       (eq (getf (first blocks) :kind) :code))
                            do (push (pop blocks) codes))
                      (setf codes (nreverse codes))
                      (emit-blank)
                      (let* ((language (getf (first codes) :language))
                             (header-style (eikonal.clim:make-text-style
                                            :fix :roman
                                            (max 8 (- (chat-transcript-code-font-size) 4)))))
                        (emit (chat-transcript-line
                               (list (list (format nil "  ~a"
                                                   (if (and language
                                                            (plusp (length language)))
                                                       language
                                                       "code"))
                                           header-style +chat-fold-ink+ :code-header))
                               :meta (list :message message :kind :code
                                           :card :code :card-first t
                                           :group (list :code message)
                                           :group-kind :code
                                           :card-header t :ink base-ink
                                           :style header-style)))
                        (loop for code in codes
                              for index from 0
                              for last = (= index (1- (length codes)))
                              do (emit (chat-transcript-line
                                        (list (list (or (getf code :text) "")
                                                    (eikonal.clim:make-text-style
                                                     :fix :roman
                                                     (chat-transcript-code-font-size))
                                                    eikonal.clim:+dark-red+
                                                    :code))
                                        :meta (list :message message :kind :code
                                                    :card :code :card-last last
                                                    :group (list :code message)
                                                    :group-kind :code
                                                    :ink base-ink)))))
                      (emit-blank)))
                   (:table
                    (let ((lines (chat-transcript-table-lines block base-style base-ink)))
                      (when lines
                        (emit-blank)
                        (dolist (line lines)
                          (emit (list :text (getf line :text)
                                      :runs (getf line :runs)
                                      :meta (append (getf line :meta)
                                                    (list :message message
                                                          :group (list :table message)
                                                          :group-kind :table
                                                          :ink base-ink
                                                          :style base-style)))))
                        (emit-blank)))
                    (pop blocks))
                   (:bullet
                    (let ((marker "• "))
                      (emit-inline (getf block :runs)
                                   :meta (list :kind :bullet
                                               :hang-columns (length marker)))
                      ;; 把 marker 放到这一行最前面：上面 emit-inline 已经排好正文，
                      ;; 这里直接改最后一行，避免再拼一次 run。
                      (let* ((line (first out))
                             (text (concatenate 'string marker (getf line :text)))
                             (runs (loop for run in (getf line :runs)
                                         collect (list :start (+ (length marker)
                                                                 (getf run :start))
                                                       :end (+ (length marker)
                                                               (getf run :end))
                                                       :text (getf run :text)
                                                       :style (getf run :style)
                                                       :ink (getf run :ink)
                                                       :kind (getf run :kind))))
                             (marker-run (list :start 0 :end (length marker)
                                               :text marker :style base-style
                                               :ink base-ink :kind :marker)))
                        (setf (first out)
                              (list :text text
                                    :runs (cons marker-run runs)
                                    :meta (append (getf line :meta)
                                                  (list :hang-columns
                                                        (length marker)))))))
                    (pop blocks))
                   (:numbered
                    (let ((marker (format nil "~a " (getf block :marker))))
                      (emit-inline (getf block :runs)
                                   :meta (list :kind :numbered
                                               :hang-columns (length marker)))
                      (let* ((line (first out))
                             (text (concatenate 'string marker (getf line :text)))
                             (runs (loop for run in (getf line :runs)
                                         collect (list :start (+ (length marker)
                                                                 (getf run :start))
                                                       :end (+ (length marker)
                                                               (getf run :end))
                                                       :text (getf run :text)
                                                       :style (getf run :style)
                                                       :ink (getf run :ink)
                                                       :kind (getf run :kind))))
                             (marker-run (list :start 0 :end (length marker)
                                               :text marker :style base-style
                                               :ink base-ink :kind :marker)))
                        (setf (first out)
                              (list :text text
                                    :runs (cons marker-run runs)
                                    :meta (append (getf line :meta)
                                                  (list :hang-columns
                                                        (length marker)))))))
                    (pop blocks))
                   (:quote
                    (let ((marker "│ "))
                      (emit-inline (getf block :runs)
                                   :meta (list :kind :quote
                                               :hang-columns (length marker)
                                               :ink eikonal.clim:+gray+)
                                   :ink eikonal.clim:+gray+)
                      (let* ((line (first out))
                             (text (concatenate 'string marker (getf line :text)))
                             (runs (loop for run in (getf line :runs)
                                         collect (list :start (+ (length marker)
                                                                 (getf run :start))
                                                       :end (+ (length marker)
                                                               (getf run :end))
                                                       :text (getf run :text)
                                                       :style (getf run :style)
                                                       :ink (getf run :ink)
                                                       :kind (getf run :kind))))
                             (marker-run (list :start 0 :end (length marker)
                                               :text marker :style base-style
                                               :ink eikonal.clim:+gray+
                                               :kind :quote-bar)))
                        (setf (first out)
                              (list :text text
                                    :runs (cons marker-run runs)
                                    :meta (append (getf line :meta)
                                                  (list :hang-columns
                                                        (length marker)))))))
                    (pop blocks))
                   (t
                    (emit-inline (getf block :runs)
                                 :meta (list :kind (getf block :kind)))
                    (pop blocks)))))
      (nreverse out))))

(defun chat-transcript-message-lines (message &key label)
  "一条消息的显示行（不含折叠摘要）；按消息对象缓存，流式改字时失效。"
  (let* ((text (chat:chat-message-text message))
         (role (chat:chat-message-role message))
         (kind (chat:chat-message-kind message))
         (cached (gethash message *chat-transcript-message-lines-cache*)))
    (if (and cached
             (eq text (getf cached :text))
             (eq label (getf cached :label))
             (eq role (getf cached :role))
             (eq kind (getf cached :kind)))
        (getf cached :lines)
        (let ((lines
                (cond
                  ((chat-markdown-message-p message)
                   (chat-transcript-markdown-lines message))
                  ((chat-user-message-p message)
                   (chat-transcript-user-message-lines message))
                  (t
                   (chat-transcript-plain-message-lines message :label label)))))
          (setf (gethash message *chat-transcript-message-lines-cache*)
                (list :text text :label label :role role :kind kind :lines lines))
          lines))))

(defun chat-transcript-fold-layout (item &key member)
  "折叠行与展开正文的横向布局，返回 plist。

:INDENT     摘要文字（以及展开后的正文）从页区左沿往里多少
:ICON-X     类别图标的位置；展开时向下箭头画在同一个位置
:CATEGORY   类别图标；一串过程内容没有（那一行不收也不展都不画东西）
:EXPANDED   这一项现在展开没有"
  (let* ((base (if member (round (* 16 *ui-scale*)) 0))
         (category (and (not (consp item))
                        (chat:chat-message-display-category item)))
         (text-indent (if category
                          (+ base +chat-icon-box+ (round (* 6 *ui-scale*)))
                          base))
         (expanded (if (consp item)
                       (chat-group-expanded-p (first item))
                       (chat-message-expanded-p item))))
    (list :indent text-indent
          :icon-x base
          :category category
          :expanded expanded)))

(defun chat-transcript-fold-summary-lines (item frame &key member)
  "折叠项的摘要行。MEMBER 为真时是过程串里的某一条成员（缩进、带图标）。

行首**没有单独的箭头**：收起时画类别图标，展开时那个图标变成向下箭头（见
CHAT-TRANSCRIPT-DRAW-FOLD-MARKS）。「已完成」那类过程串总账没有类别图标，所以它展开也
不显示箭头。展开时这一行仍然保留，作为这一项的标题；正文缩进在它下面。"
  (let* ((text (chat-fold-item-summary item :context frame))
         (ink (chat-fold-item-ink item))
         (style *info-pane-text-style*)
         (layout (chat-transcript-fold-layout item :member member)))
    (list (chat-transcript-line
           (list (list text style ink :fold))
           :meta (list :fold t
                       :fold-item item
                       :fold-kind (if (consp item) :group :message)
                       :message (unless (consp item) item)
                       :ink ink
                       :style style
                       :icon (getf layout :category)
                       :icon-x (getf layout :icon-x)
                       :expanded (getf layout :expanded)
                       :truncate t
                       :indent (getf layout :indent))))))

(defun chat-transcript-indent-lines (line-list indent)
  "把 LINE-LIST 每行的 :INDENT 加上 INDENT，返回新表。

**必须复制**：这些行按消息对象缓存在 *CHAT-TRANSCRIPT-MESSAGE-LINES-CACHE*，就地改
:INDENT 会把缩进累积到下一次重排。"
  (if (and line-list (plusp indent))
      (mapcar (lambda (line)
                (let ((meta (copy-list (getf line :meta))))
                  (setf (getf meta :indent)
                        (+ (or (getf meta :indent) 0) indent))
                  (list :text (getf line :text)
                        :runs (getf line :runs)
                        :meta meta)))
              line-list)
      line-list))

;;; ---------------------------------------------------------------------------
;;; 会话 → 视图
;;; ---------------------------------------------------------------------------

(defun chat-transcript-buffer-view-signature (frame)
  "当前会话里会影响视图文本的那几样，外加折叠开关的数量。
方向键每走一步都会重画一次窗格；没有这份指纹的话每次都要把整段对话重新排版。"
  (let ((session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (when session
      (let ((messages (chat:chat-session-messages session)))
        (list (length messages)
              (eq (chat:chat-session-state session) :running)
              (loop for message in messages
                    sum (length (chat:chat-message-text message)))
              (length (chat:chat-session-live-answer session))
              (sxhash (chat:chat-session-live-answer session))
              (length (chat:chat-session-live-reasoning session))
              (sxhash (chat:chat-session-live-reasoning session))
              (hash-table-count *chat-expanded-groups*)
              (hash-table-count *chat-expanded-messages*))))))

(defun build-chat-transcript-buffer-view (frame)
  "把 FRAME 的当前会话排成新窗格要显示的富文本视图。

返回 `CHAT-TRANSCRIPT-BUFFER-VIEW`：TEXT / LINES 是显示器要的行，LINE-RUNS /
LINE-META 是样式，INTERVALS / FOLD-LINES / LINE-INTERVALS 仍按 (行, 列) 索引。
"
  (let* ((session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (messages (and session (chat:chat-session-messages session)))
         (running (and session (eq (chat:chat-session-state session) :running)))
         (items (if session
                    (chat:chat-transcript-items messages :running running)
                    '()))
         (lines '())
         (intervals '())
         (fold-lines (make-hash-table :test #'eql))
         (line-intervals (make-hash-table :test #'eql))
         (first-item t)
         (previous-item nil))
    (labels ((emit-lines (line-list &key message fold-item fold-kind)
               ;; 项与项之间已经空过一行时，消息自己的 Markdown 首行不要再补一个空行。
               (when (and lines
                          line-list
                          (chat-transcript-line-blank-p (first lines))
                          (chat-transcript-line-blank-p (first line-list)))
                 (setf line-list (rest line-list)))
               (let ((start (length lines)))
                 (dolist (line line-list)
                   (push line lines))
                 (when (or message fold-item)
                   (let* ((end (length lines))
                          (interval (list :message message
                                         :fold-item fold-item
                                         :fold-kind fold-kind
                                         :start-line start
                                         :end-line end)))
                     (push interval intervals)
                     (loop for row from start below end
                           do (setf (gethash row line-intervals) interval))
                     (when fold-item
                       (setf (gethash start fold-lines)
                             (list :item fold-item
                                   :kind fold-kind
                                   :message message)))))))
             (fold-item-p (item)
               "ITEM 是不是一个折叠框（单独一条或一串过程内容）。"
               (and item
                    (or (consp item)
                        (chat:chat-message-default-fold-p item))))
             (emit-blank ()
               (unless (and lines (chat-transcript-line-blank-p (first lines)))
                 (emit-lines (list (chat-transcript-line
                                    '() :meta '(:kind :blank))))))
             (begin-item (item)
               ;; 两个折叠框挨着时不再空行：正在跑的回合里思考 / 工具调用 / 工具结果
               ;; 各是一条摘要行，中间空一行会把这一列拉得很稀（用户 2026-10-23 要的
               ;; 是「折叠框之间不用加空行」）。折叠框和正文之间仍然空一行，保留分组。
               (when (and (not first-item)
                          (not (and (fold-item-p previous-item)
                                    (fold-item-p item))))
                 (emit-blank))
               (setf first-item nil
                     previous-item item)))
      (dolist (item items)
        (begin-item item)
        (cond
          ;; 一串过程内容：一张总账；展开后成员各占一行（收着的成员仍是摘要行）。
          ((consp item)
           (emit-lines (chat-transcript-fold-summary-lines item frame)
                       :fold-item item :fold-kind :group)
           (when (chat-group-expanded-p (first item))
             (dolist (member item)
               (let ((layout (chat-transcript-fold-layout member :member t)))
                 ;; 展开的成员也保留折叠头（箭头朝下），正文缩进在它下面。
                 (emit-lines (chat-transcript-fold-summary-lines
                              member frame :member t)
                             :message member
                             :fold-item member
                             :fold-kind :message)
                 (when (chat-message-expanded-p member)
                   (emit-lines (chat-transcript-indent-lines
                                (chat-transcript-message-lines member :label nil)
                                (+ (getf layout :indent)
                                   +chat-fold-body-indent+))
                               :message member))))))
          ;; 单独一条要折的过程内容。
          ((chat:chat-message-default-fold-p item)
           (emit-lines (chat-transcript-fold-summary-lines item frame)
                       :message item :fold-item item :fold-kind :message)
           (when (chat-message-expanded-p item)
             (emit-lines (chat-transcript-indent-lines
                          (chat-transcript-message-lines item :label nil)
                          (+ (getf (chat-transcript-fold-layout item) :indent)
                             +chat-fold-body-indent+))
                         :message item)))
          ;; 不折的消息：用户气泡 / 助手正文 / 问题 / 出错 / 打断 / 系统消息。
          (t
           (emit-lines (chat-transcript-message-lines
                        item
                        :label (not (chat-markdown-message-p item)))
                       :message item))))
      ;; 回合跑着时的实时行（思考或回答）：同一句文案，图标 + 灰字。
      (when (and session
                 (or (plusp (length (chat:chat-session-live-answer session)))
                     (plusp (length (chat:chat-session-live-reasoning session)))))
        (let* ((answer (chat:chat-session-live-answer session))
               (answer-p (and answer (plusp (length answer))))
               (text (if answer-p
                         answer
                         (chat:chat-session-live-reasoning session)))
               (label (if answer-p "回答（实时）" "思考（实时）"))
               (line-text (chat-live-reasoning-line-pane frame text)))
          (begin-item nil)
          (emit-lines
           (list (chat-transcript-line
                  (list (list (format nil "~a · ~a" label line-text)
                              *info-pane-text-style* +chat-fold-ink+ :live))
                  :meta (list :ink +chat-fold-ink+
                              :style *info-pane-text-style*
                              :icon :think
                              :indent (+ +chat-icon-box+ (round (* 6 *ui-scale*)))))))))
      (let* ((lines (nreverse lines)))
        ;; 文末空行不必占页：最新一条应该贴着底边。
        (loop while (and lines (chat-transcript-line-blank-p (car (last lines))))
              do (setf lines (butlast lines)))
        (unless lines
          (setf lines (list (chat-transcript-line '() :meta '(:kind :blank)))))
        (let* ((lines-vector
                 (coerce (mapcar (lambda (line) (getf line :text)) lines) 'vector))
               (runs-vector
                 (coerce (mapcar (lambda (line) (getf line :runs)) lines) 'vector))
               (meta-vector
                 (coerce (mapcar (lambda (line) (getf line :meta)) lines) 'vector))
               (text (with-output-to-string (out)
                       (loop for line across lines-vector
                             for index from 0
                             do (when (plusp index) (write-char #\Newline out))
                                (write-string line out)))))
          (%make-chat-transcript-buffer-view
           :text text
           :lines lines-vector
           :intervals (coerce (nreverse intervals) 'vector)
           :fold-lines fold-lines
           :line-intervals line-intervals
           :line-runs runs-vector
           :line-meta meta-vector
           :line-lines (coerce lines 'vector)))))))

(defun chat-live-reasoning-line-pane (frame text)
  "实时行的最后一行（与 CHAT-LIVE-REASONING-LINE 同口径）。
有窗格时按窗格宽度折行取最后一行；无窗口审计里退化为源文本最后一行。"
  (let ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame))))
    (if (and pane
             (eikonal.clim:sheet-grafted-p pane)
             (ignore-errors
               (eikonal.clim.extensions:stream-line-width pane)))
        (chat-live-reasoning-line pane text)
        (let* ((lines (uiop:split-string text :separator '(#\Newline)))
               (last (position-if-not (lambda (line) (zerop (length line)))
                                      lines :from-end t)))
          (or (and last (nth last lines)) "")))))

;;; ---------------------------------------------------------------------------
;;; 折行
;;; ---------------------------------------------------------------------------

(defun chat-transcript-line-indent (pane line meta)
  "这一行第一段从页区左沿再往里多少像素（图标 / 成员缩进）。"
  (declare (ignore line))
  (or (getf meta :indent) 0))

(defun chat-transcript-line-hang (pane line meta)
  "续行再往里缩多少像素（列表项 / 引用的悬挂缩进）。"
  (let ((columns (getf meta :hang-columns)))
    (if columns
        (chat-transcript-text-width pane (getf line :text) (getf line :runs) 0
                                    (min columns (length (getf line :text))))
        0)))

(defun chat-transcript-wrap-line (pane line line-index width)
  "带缓存的折行：行对象与宽度没变就复用上一份屏幕段；行号变了只改行号、不重量。"
  (let ((cached (gethash line *chat-transcript-line-wrap-cache*)))
    (if (and cached (= width (car cached)))
        (let ((entries (cdr cached)))
          (if (or (null entries)
                  (= line-index (second (first entries))))
              entries
              (mapcar (lambda (entry)
                        (list (first entry) line-index (third entry)
                              (fourth entry) (fifth entry) (sixth entry)))
                      entries)))
        (let ((entries (%chat-transcript-wrap-line pane line line-index width)))
          (setf (gethash line *chat-transcript-line-wrap-cache*)
                (cons width entries))
          entries))))

(defun %chat-transcript-chunk-runs (text runs start end)
  "RUNS 在 [START, END) 上的片段（坐标相对 START），给一个屏幕段用。"
  (loop for run in runs
        for run-start = (getf run :start)
        for run-end = (getf run :end)
        for a = (max start run-start)
        for b = (min end run-end)
        when (< a b)
          collect (list :start (- a start)
                        :end (- b start)
                        :text (subseq text a b)
                        :style (getf run :style)
                        :ink (getf run :ink)
                        :kind (getf run :kind))))

(defun %chat-transcript-truncate-line (pane line line-index width)
  "把一行截成**一个**屏幕段：放不下就退到省略号放得下的位置，末尾补 `…`。

折叠摘要行走这条路。摘要很长时不能折成好几行——续行会顶到下一项的图标前面，看起来
像「第二项的图标跑到第一项换行后的内容前面」（用户 2026-10-22 报的）。"
  (let* ((text (getf line :text))
         (runs (getf line :runs))
         (meta (getf line :meta))
         (indent (chat-transcript-line-indent pane line meta))
         (limit (max 1 (- width indent (or (getf meta :right-margin) 0))))
         (length (length text))
         (end 0)
         (used 0))
    ;; 截断**不**退到最后一个空格：摘要尾巴常常是一长串没有空格的词（工具输出、路径），
    ;; 退回去会只剩「工具调用 · …」这种半截货。按宽度切，末尾补省略号。
    (loop while (< end length)
          for character = (char text end)
          for style = (chat-transcript-run-style-at runs end)
          for char-width = (chat-transcript-char-width pane character style)
          while (<= (+ used char-width) limit)
          do (incf used char-width)
             (incf end))
    (cond
      ((>= end length)
       (list (list text line-index 0
                   (%chat-transcript-chunk-runs text runs 0 length)
                   meta indent)))
      (t
       (let* ((ellipsis "…")
              (style (chat-transcript-run-style-at runs (max 0 (1- end))))
              (ink (chat-transcript-run-ink-at runs (max 0 (1- end))))
              (ellipsis-width (chat-transcript-char-width
                               pane (char ellipsis 0) style))
              (trimmed (chat-transcript-text-width pane text runs 0 end)))
         ;; 退到省略号放得下的位置。
         (loop while (and (> end 0)
                          (> (+ trimmed ellipsis-width) limit))
               do (decf end)
                  (decf trimmed (chat-transcript-char-width
                                 pane (char text end)
                                 (chat-transcript-run-style-at runs end))))
         (let ((chunk (concatenate 'string (subseq text 0 end) ellipsis)))
           (list (list chunk line-index 0
                       (append (%chat-transcript-chunk-runs text runs 0 end)
                               (list (list :start end
                                           :end (1+ end)
                                           :text ellipsis
                                           :style style
                                           :ink ink
                                           :kind :ellipsis)))
                       meta indent))))))))

(defun %chat-transcript-wrap-line (pane line line-index width)
  "把一行按 WIDTH 折成屏幕段，返回 (CHUNK LINE-INDEX START-COLUMN RUNS META INDENT)。"
  (let* ((text (getf line :text))
         (runs (getf line :runs))
         (meta (getf line :meta))
         (indent (chat-transcript-line-indent pane line meta))
         (hang (chat-transcript-line-hang pane line meta))
         (right-margin (or (getf meta :right-margin) 0))
         (fraction (getf meta :max-width-fraction))
         (base (max 1 (- width indent right-margin)))
         (first-width (max 1 (if fraction (floor (* base fraction)) base)))
         (next-width (max 1 (- base hang))))
    (cond
      ((zerop (length text))
       (list (list "" line-index 0 nil meta indent)))
      ((getf meta :truncate)
       (%chat-transcript-truncate-line pane line line-index width))
      (t
        (let ((entries '())
              (start 0)
              (length (length text))
              (first-p t))
          (loop while (< start length)
                do (let* ((limit (if first-p first-width next-width))
                          (end start)
                          (used 0)
                          (last-space nil))
                     (loop while (< end length)
                           for character = (char text end)
                           for style = (chat-transcript-run-style-at runs end)
                           for char-width = (chat-transcript-char-width pane character style)
                           while (<= (+ used char-width) limit)
                           do (when (char= character #\Space)
                                (setf last-space end))
                              (incf used char-width)
                              (incf end))
                     (when (= end start)
                       (incf end))
                     (let* ((break (if (and last-space
                                            (> last-space start)
                                            (< end length))
                                       (1+ last-space)
                                       end))
                            (chunk (subseq text start break))
                            (chunk-runs
                              (loop for run in runs
                                    for run-start = (getf run :start)
                                    for run-end = (getf run :end)
                                    for a = (max start run-start)
                                    for b = (min break run-end)
                                    when (< a b)
                                      collect (list :start (- a start)
                                                    :end (- b start)
                                                    :text (subseq text a b)
                                                    :style (getf run :style)
                                                    :ink (getf run :ink)
                                                    :kind (getf run :kind)))))
                       (push (list chunk line-index start chunk-runs meta
                                   (if first-p indent (+ indent hang)))
                             entries)
                       (setf start break
                             first-p nil))))
          (nreverse entries))))))

(defun chat-transcript-buffer-entries (pane view width)
  "VIEW 按 WIDTH 折成屏幕行；缓存挂在这块窗格上（文本 / 宽度 / 视图任一变化就重排）。"
  (let ((text (chat-transcript-buffer-view-text view)))
    (if (and (eq view (chat-transcript-chunk-view pane))
             (string= text (chat-transcript-chunk-text pane))
             (equal width (chat-transcript-chunk-width pane))
             (chat-transcript-chunks pane))
        (chat-transcript-chunks pane)
        (let ((head '())
              (tail nil))
          ;; 不要对缓存返回的 entries 直接 NCONC：那会把缓存链表的尾巴接到下一行上，
          ;; 再折一次时缓存里已经带着后面几行的段，页数会指数增长（真实窗口里表现为
          ;; Tab 展开后卡死，见 2026-10-21 探针）。这里只复制 cons，不动缓存。
          (flet ((add (entries)
                   (dolist (entry entries)
                     (let ((cell (list entry)))
                       (if tail
                           (setf (cdr tail) cell)
                           (setf head cell))
                       (setf tail cell)))))
            (loop for line across (chat-transcript-buffer-view-line-lines view)
                  for line-index from 0
                  do (add (chat-transcript-wrap-line pane line line-index width))))
          (let ((computed head))
            (setf (chat-transcript-chunk-view pane) view
                  (chat-transcript-chunk-text pane) text
                  (chat-transcript-chunk-width pane) width
                  (chat-transcript-chunks pane) computed)
            computed)))))

;;; ---------------------------------------------------------------------------
;;; 页高 / 行高
;;; ---------------------------------------------------------------------------

(defun chat-transcript-entry-styles (pane entry)
  (let ((runs (nth 3 entry)))
    (or (mapcar (lambda (run)
                  (or (getf run :style) *info-pane-text-style*))
                runs)
        (list *info-pane-text-style*))))

(defun chat-transcript-entry-ascent (pane entry)
  (loop for style in (chat-transcript-entry-styles pane entry)
        maximize (or (ignore-errors (eikonal.clim:text-style-ascent style pane))
                     (round (* *font-size* 0.8)))))

(defun chat-transcript-entry-height (pane entry)
  (loop for style in (chat-transcript-entry-styles pane entry)
        maximize (+ (or (ignore-errors (eikonal.clim:text-style-ascent style pane))
                        (round (* *font-size* 0.8)))
                    (or (ignore-errors (eikonal.clim:text-style-descent style pane))
                        (round (* *font-size* 0.2))))))

(defun chat-transcript-buffer-page-window (pane entries &optional scroll reserve)
  "从 ENTRIES 里选出 (START END USED-HEIGHT)；SCROLL 是从底部往上数几段。
0 表示最后一页；页面高度是窗格顶部 / 底部各让一档后的可用高度。RESERVE 是给
模型提问的选择框留的高度（没有就是 0）。"
  (let* ((scroll (max 0 (min (or scroll (chat-transcript-buffer-scroll pane))
                             (length entries))))
         (available (max 1 (- *chat-scroll-height*
                              (* 2 +chat-transcript-vertical-margin+)
                              (or reserve 0))))
         (end (max 0 (- (length entries) scroll)))
         (start end)
         (used 0))
    (loop while (> start 0)
          for height = (chat-transcript-entry-height pane (nth (1- start) entries))
          while (<= (+ used height) available)
          do (decf start)
             (incf used height))
    ;; 一行都放不下（超长标题）时至少画那一行，别给一页空白。
    (when (and (= start end) (plusp end))
      (decf start)
      (setf used (chat-transcript-entry-height pane (nth start entries))))
    (values start end used)))

;;; ---------------------------------------------------------------------------
;;; 绘制
;;; ---------------------------------------------------------------------------

(defun chat-transcript-chunk-x-at-column (pane chunk runs chunk-start column x1)
  "CHUNK 从源列 CHUNK-START 起、左沿 X1：源列 COLUMN 落在哪儿（绝对 x）。"
  (let* ((offset (max 0 (min (- column chunk-start) (length chunk))))
         (prefix (subseq chunk 0 offset)))
    (+ x1 (chat-transcript-text-width pane prefix runs 0 (length prefix)))))

(defun chat-transcript-buffer-chunk-column-at-x (pane chunk runs chunk-start x1 x)
  "X 落在这个屏幕段的第几列（源列，0 基；右越界给行尾）。"
  (let ((best chunk-start)
        (used 0)
        (length (length chunk)))
    (loop for index from 0 below length
          for character = (char chunk index)
          for style = (chat-transcript-run-style-at runs index)
          for char-width = (chat-transcript-char-width pane character style)
          while (<= (+ x1 used char-width) x)
          do (incf used char-width)
             (setf best (+ chunk-start index 1)))
    best))

(defun chat-transcript-draw-runs (pane chunk runs x baseline)
  "按 RUNS 各自的样式与墨色画 CHUNK。"
  (if (null runs)
      (eikonal.clim:draw-text* pane chunk x baseline)
      (dolist (run runs)
        (let* ((start (getf run :start))
               (end (getf run :end))
               (prefix (subseq chunk 0 start))
               (rx (+ x (chat-transcript-text-width pane prefix runs 0 (length prefix))))
               (style (or (getf run :style) *info-pane-text-style*))
               (ink (or (getf run :ink) eikonal.clim:+black+)))
          (eikonal.clim:with-text-style (pane style)
            (eikonal.clim:with-drawing-options (pane :ink ink)
              (eikonal.clim:draw-text* pane (subseq chunk start end) rx baseline)))))))

(defun chat-transcript-draw-backgrounds (pane boxes view)
  "给用户气泡 / 代码卡 / 表格铺底色与外框。按连续、同一 GROUP 的屏幕行成组画。"
  (declare (ignore view))
  (let ((index 0)
        (count (length boxes)))
    (loop while (< index count)
          do (let* ((box (nth index boxes))
                    (meta (nth 8 box))
                    (group (getf meta :group))
                    (end index))
               (if (null group)
                   (setf index (1+ index))
                   (progn
                     (loop while (and (< end count)
                                      (equal group
                                             (getf (nth 8 (nth end boxes)) :group)))
                           do (incf end))
                     (let* ((group-boxes (subseq boxes index end))
                            (kind (getf meta :group-kind))
                            (first-box (first group-boxes))
                            (last-box (car (last group-boxes)))
                            (top (nth 4 first-box))
                            (bottom (nth 5 last-box)))
                       (case kind
                         (:user
                          (let* ((left (reduce #'min group-boxes :key (lambda (b) (nth 2 b))))
                                 (right (reduce #'max group-boxes :key (lambda (b) (nth 3 b))))
                                 (pad-x +chat-user-message-border-padding-x+)
                                 (pad-y +chat-user-message-border-padding-y+))
                            (eikonal.clim:with-drawing-options
                                (pane :ink +chat-user-message-fill-ink+)
                              (eikonal.clim.extensions:draw-rounded-rectangle*
                               pane (- left pad-x) (- top pad-y)
                               (+ right pad-x) (+ bottom pad-y)
                               :radius +chat-user-message-border-radius+
                               :filled t))))
                         (:code
                          ;; 左边跟随这一组文字的 x1：展开的折叠正文缩进之后，代码卡
                          ;; 不能还从页区左沿起画（会跟缩进的正文错开）。
                          (let ((left (reduce #'min group-boxes
                                              :key (lambda (b) (nth 2 b))))
                                (right (+ +chat-transcript-side-margin+
                                          (max 80 (- (or (ignore-errors
                                                           (eikonal.clim:stream-text-margin pane))
                                                         (+ +chat-transcript-side-margin+ 640))
                                                     +chat-transcript-side-margin+)))))
                            (eikonal.clim:with-drawing-options
                                (pane :ink +chat-code-block-ink+)
                              (eikonal.clim.extensions:draw-rounded-rectangle*
                               pane left top right bottom
                               :radius +chat-code-block-radius+ :filled t))
                            (when (getf meta :card-header)
                              (eikonal.clim:with-drawing-options
                                  (pane :ink +chat-code-block-header-ink+)
                                (eikonal.clim.extensions:draw-rounded-rectangle*
                                 pane left top right
                                 (+ top (- (nth 5 first-box) (nth 4 first-box)))
                                 :radius 4 :filled t)))
                            (eikonal.clim:with-drawing-options
                                (pane :ink +chat-code-block-border-ink+)
                              (eikonal.clim.extensions:draw-rounded-rectangle*
                               pane left top right bottom
                               :radius +chat-code-block-radius+
                               :filled nil :line-thickness 1))))
                         (:table
                          (let* ((left (reduce #'min group-boxes :key (lambda (b) (nth 2 b))))
                                 (right (reduce #'max group-boxes :key (lambda (b) (nth 3 b)))))
                            (dolist (row-box group-boxes)
                              (when (getf (nth 8 row-box) :table-header)
                                (eikonal.clim:with-drawing-options
                                    (pane :ink +chat-table-header-ink+)
                                  (eikonal.clim.extensions:draw-rounded-rectangle*
                                   pane left (nth 4 row-box) right (nth 5 row-box)
                                   :radius 4 :filled t))))
                            (eikonal.clim:with-drawing-options
                                (pane :ink +chat-table-outer-border-ink+)
                              (eikonal.clim.extensions:draw-rounded-rectangle*
                               pane left top right bottom
                               :radius 8 :filled nil :line-thickness 1))))))
                     (setf index end)))))))

(defun chat-transcript-draw-selection (pane boxes view)
  (dolist (box boxes)
    (destructuring-bind (line-index start-column x1 x2 y1 y2 chunk runs meta
                                     indent line-ascent)
        box
      (declare (ignore x2 indent line-ascent))
      (multiple-value-bind (sel-start sel-end)
          (chat-transcript-buffer-line-selection pane view line-index)
        (when sel-start
          (let* ((a (max sel-start start-column))
                 (b (min sel-end (+ start-column (length chunk)))))
            (when (< a b)
              (let ((left (chat-transcript-chunk-x-at-column
                           pane chunk runs start-column a x1))
                    (right (chat-transcript-chunk-x-at-column
                            pane chunk runs start-column b x1)))
                (eikonal.clim:draw-rectangle* pane left y1 right y2
                                              :ink +chat-transcript-selection-ink+
                                              :filled t)))))))))

(defun chat-transcript-draw-fold-arrow (pane x y)
  "在 (X, Y) 画一个向下箭头（展开状态），大小见 +CHAT-FOLD-ARROW-*+。"
  (let ((w +chat-fold-arrow-width+)
        (h +chat-fold-arrow-height+)
        (thickness (chat-icon-line-thickness)))
    (eikonal.clim:draw-polygon* pane
                                (list x y
                                      (+ x (round w 2)) (+ y h)
                                      (+ x w) y)
                                :filled nil :line-thickness thickness)))

(defun chat-transcript-draw-fold-marks (pane meta line-top line-height)
  "折叠行行首的标记：收起画类别图标，展开把它换成向下箭头。

「已完成」那类过程串总账没有类别图标，所以收起 / 展开都不画东西（用户 2026-10-22
要的：那一项不用显示箭头）。图标和箭头画在同一条输出记录里 —— 分两条时后画的那条会
落进前一条的记录、整条不见（实测）。"
  (let ((category (getf meta :icon)))
    (when category
      (let ((record
              (eikonal.clim:with-output-to-output-record (pane)
                (if (getf meta :expanded)
                    (chat-transcript-draw-fold-arrow
                     pane
                     (+ +chat-transcript-side-margin+
                        (or (getf meta :icon-x) 0)
                        (round (- +chat-icon-box+ +chat-fold-arrow-width+) 2))
                     (+ line-top
                        (round (- line-height +chat-fold-arrow-height+) 2)))
                    (chat-draw-category-icon
                     pane category
                     (+ +chat-transcript-side-margin+ (or (getf meta :icon-x) 0))
                     (+ line-top
                        (round (- line-height +chat-icon-box+) 2)))))))
        (eikonal.clim:stream-add-output-record pane record)
        record))))

(defun chat-transcript-draw-icons (pane boxes)
  (dolist (box boxes)
    (let* ((meta (nth 8 box))
           (start-column (nth 1 box))
           (line-top (nth 4 box))
           (line-height (- (nth 5 box) line-top)))
      ;; 只画在一条行的**第一段**上：折行后的续段带着同一份 meta，照画就会在续行前面
      ;; 再冒一个图标（看起来像下一项的图标插到了这一项的内容前面）。
      (when (and (zerop start-column) (getf meta :icon))
        (eikonal.clim:with-drawing-options
            (pane :ink (or (getf meta :ink) +chat-fold-ink+))
          (chat-transcript-draw-fold-marks pane meta line-top line-height))))))

(defun chat-transcript-buffer-draw-boxes (pane boxes view)
  (let ((eikonal.clim.internals::*changing-stream* pane)
        (eikonal.clim.internals::*deferred-stream-changes* '()))
    (dolist (box boxes)
      (destructuring-bind (line-index start-column x1 x2 y1 y2 chunk runs meta
                                       indent line-ascent)
          box
        (declare (ignore x2 indent))
        (let ((message (getf (gethash line-index
                                      (chat-transcript-buffer-view-line-intervals view))
                             :message)))
          (if message
              (eikonal.clim:with-output-as-presentation
                  (pane message 'chat-message-presentation :single-box t)
                (chat-transcript-draw-runs pane chunk runs x1 (+ y1 line-ascent)))
              (chat-transcript-draw-runs pane chunk runs x1 (+ y1 line-ascent)))))))
  (eikonal.clim:stream-finish-output pane))

(defun display-chat-transcript-document (frame pane)
  "把会话 document 画进聊天窗格，但沿用上一版富文本/折叠视图的排版。

document 模式仍是默认：像素滚动、消息/字符级选区、isearch 都用 document 状态；
显示层把 CHAT-TRANSCRIPT-BUFFER-VIEW 的带样式屏幕行铺开，所以右侧用户气泡、折叠摘要、
Markdown 表格/代码卡与上一版面板一致，而不是 message-node 的裸文本角色行。

**过渡边界**：这里复用的是旧的「消息 → 带样式行」排版器，只是把行交给 document 的
像素滚动/选中状态来画。下一步应把这段行生成搬成 message-node 的 renderer（document
原生），届时旧的 CHAT-TRANSCRIPT-BUFFER-VIEW 分页绘制和 C-c C-d 回退路径可以一起删。"
  (eikonal.clim:window-clear pane)
  (setf (chat-transcript-document-caret-drawn pane) nil)
  ;; 搜索/选区/折叠的旧命令仍按 CHAT-TRANSCRIPT-BUFFER-VIEW 的 (行,列) 工作；document
  ;; 模式也把它建好（显示层复用它的行），这样 C-s/C-r、C-c C-w 这些交互不会因为换了
  ;; 显示而失效。
  (let* ((signature (chat-transcript-buffer-view-signature frame)))
    (unless (and (chat-transcript-buffer-view pane)
                 (equal signature (chat-transcript-buffer-view-stamp pane)))
      (setf (chat-transcript-buffer-view pane)
            (build-chat-transcript-buffer-view frame)
            (chat-transcript-buffer-view-stamp pane) signature))
    (when (null (chat-transcript-buffer-point-line pane))
      (setf (chat-transcript-buffer-point-line pane) 0
            (chat-transcript-buffer-point-column pane) 0
            (chat-transcript-buffer-goal-column pane) 0)))
  (let* ((session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (margin +chat-transcript-side-margin+)
         (pane-height (or (ignore-errors
                            (round (eikonal.clim:bounding-rectangle-height pane)))
                          0))
         (pane-width (or (ignore-errors
                           (round (eikonal.clim:bounding-rectangle-width pane)))
                         0))
         (width (max 80 (- pane-width (* 2 margin)))))
    (if (null session)
        (eikonal.clim:draw-text* pane "没有对话。" margin
                                 +chat-transcript-vertical-margin+)
        (let* ((view (chat-transcript-buffer-view pane))
               (entries (chat-transcript-buffer-entries pane view width))
               (heights (mapcar (lambda (entry)
                                  (chat-transcript-entry-height pane entry))
                                entries))
               (content-height (reduce #'+ heights :initial-value 0))
               (limit (max 0 (- (+ content-height
                                   (* 2 +chat-transcript-vertical-margin+))
                                pane-height)))
               (scroll (if (chat-transcript-document-follow-p pane)
                           limit
                           (max 0 (min limit (chat-transcript-document-scroll pane)))))
               (messages (chat:chat-session-messages session))
               (index-table (make-hash-table :test #'eq))
               (offsets (make-hash-table :test #'eq))
               (message-spans (make-hash-table :test #'eq))
               (fold-items (make-hash-table :test #'eql))
               ;; 两套纵坐标，别混：
               ;;   * SCREEN-Y 是**窗格坐标**（页面盒子画图、命中都要它），从顶边留白开始；
               ;;   * DOCUMENT-Y 是**内容坐标**（0 = 第一条消息的顶边），document 的
               ;;     光标/选区/搜索/消息命中都用它，调用方再加 `-MARGIN+SCROLL` 换成
               ;;     屏幕坐标。以前这里只有 SCREEN-Y 一套，点击与光标画出来就差了一个
               ;;     留白（看起来「点不进聊天框」）。
               (screen-y (- +chat-transcript-vertical-margin+ scroll))
               (document-y 0)
               (boxes '())
               (text-boxes '())
               (text-box-runs (make-hash-table :test #'eq)))
          (loop for message in messages
                for index from 0
                do (setf (gethash message index-table) index))
          (loop for entry in entries
                for line-height = (chat-transcript-entry-height pane entry)
                for line-ascent = (chat-transcript-entry-ascent pane entry)
                do (destructuring-bind (chunk line-index start-column runs meta indent)
                       entry
                     (let* ((text-width (chat-transcript-text-width pane chunk runs))
                            (right-p (eq (getf meta :align) :right))
                            (right-margin (or (getf meta :right-margin) 0))
                            (x1 (if right-p
                                    (max margin (- (+ margin width)
                                                   right-margin text-width))
                                    (+ margin indent)))
                            (x2 (+ x1 text-width)))
                       (push (list line-index start-column x1 x2 screen-y
                                   (+ screen-y line-height) chunk runs meta indent
                                   line-ascent)
                             boxes)
                       (let* ((message (getf meta :message))
                              (fold-p (getf meta :fold))
                              (fold-item (getf meta :fold-item))
                              (message-index (and message (gethash message index-table)))
                              ;; 折叠摘要行不是消息正文：给它一个**半整数**下标，落在
                              ;; 前一消息与这条消息之间（组合块再往前让 1/4），这样光标
                              ;; 从正文能走进摘要行，摘要行又能走进展开后的正文 —— 若
                              ;; 和消息正文共用整数下标，偏移会重新从 0 开始，光标会
                              ;; 以为还在原处而不动。
                              (index
                                (cond
                                  ((not fold-p) message-index)
                                  ((eq (getf meta :fold-kind) :group)
                                   (let ((first (and (consp fold-item)
                                                     (first fold-item))))
                                     (let ((first-index (and first
                                                             (gethash first
                                                                      index-table))))
                                       (and first-index (- first-index 3/4)))))
                                  (t (and message-index (- message-index 1/2)))))
                              (start (if fold-p 0 (gethash message offsets 0)))
                              (end (+ start (length chunk))))
                         (when index
                           (let ((box (list index start end x1 document-y
                                            text-width line-height line-index chunk
                                            (loop for run in runs
                                                  thereis (getf run :link)))))
                             (push box text-boxes)
                             (setf (gethash box text-box-runs) runs))
                           (when fold-p
                             (setf (gethash index fold-items)
                                   (list :item fold-item :message message)))
                           (unless fold-p
                             (incf (gethash message offsets 0) (length chunk)))
                           (when message
                             (let ((span (gethash message message-spans)))
                               (if span
                                   (setf (getf span :min-x) (min (getf span :min-x) x1)
                                         (getf span :max-x) (max (getf span :max-x) x2)
                                         (getf span :min-y) (min (getf span :min-y) document-y)
                                         (getf span :max-y) (max (getf span :max-y)
                                                                 (+ document-y line-height)))
                                   (setf (gethash message message-spans)
                                         (list :min-x x1 :max-x x2
                                               :min-y document-y
                                               :max-y (+ document-y line-height)))))))))
                       (incf screen-y line-height)
                       (incf document-y line-height)))
          (setf boxes (nreverse boxes)
                text-boxes (nreverse text-boxes)
                (chat-transcript-document-fold-items pane) fold-items
                (chat-transcript-buffer-page-entry-boxes pane) boxes
                (chat-transcript-buffer-page-top pane)
                (if boxes (nth 4 (first boxes)) screen-y)
                (chat-transcript-document-content-height pane) content-height
                (chat-transcript-document-scroll pane) scroll
                (chat-transcript-document-text-boxes pane) text-boxes
                (chat-transcript-document-text-box-runs pane) text-box-runs
                (chat-transcript-document-boxes pane)
                (sort
                 (loop for message in messages
                       for index from 0
                       for span = (gethash message message-spans)
                       when span
                         collect (list index nil
                                       (getf span :min-x)
                                       (getf span :min-y)
                                       (- (getf span :max-x) (getf span :min-x))
                                       (- (getf span :max-y) (getf span :min-y))))
                 #'< :key #'first))
          (chat-transcript-draw-backgrounds pane boxes view)
          (chat-transcript-draw-selection pane boxes view)
          ;; document 的字符选区是**底色**，要画在文字下面：它现在是一整块浅蓝填充，
          ;; 画在文字之后会把选中的字盖住（用户报的「选取文字的框是个空心框」）。
          (let ((mark (chat-transcript-document-mark pane))
                (caret (chat-transcript-document-caret pane)))
            (when (and mark caret)
              (chat-document-draw-character-selection pane mark caret scroll)))
          ;; 只画**可见区**的屏幕行。盒子仍然全部建出来（光标上下移动、命中测试要
          ;; 用到屏幕外的行），但长会话里把上千行文字连同逐 run 量宽全部画一遍，是
          ;; 方向键「略卡顿」的主要来源。留一行余量，避免行高/下降部在边缘闪断。
          (let* ((visible-top (- (* 2 +chat-transcript-vertical-margin+)))
                 (visible-bottom (+ pane-height (* 2 +chat-transcript-vertical-margin+)))
                 (visible-boxes
                   (remove-if-not
                    (lambda (box)
                      (let ((top (nth 4 box))
                            (bottom (nth 5 box)))
                        (and (>= bottom visible-top)
                             (<= top visible-bottom))))
                    boxes)))
            (chat-transcript-draw-icons pane visible-boxes)
            (chat-transcript-buffer-draw-boxes pane visible-boxes view))
          ;; **光标不依赖 mark**：mark 只在选区里才有，普通点击/方向键移动之后它通常
          ;; 是 NIL —— 跟着它一起判就把字符光标也吞掉了（用户报的「聊天框不让光标
          ;; 进入」正是这个：点了/按了方向键，位置其实动了，屏幕上却一根光标都没有）。
          (let ((caret (chat-transcript-document-caret pane)))
            (when caret
              (chat-document-draw-caret pane caret scroll)))
          (eikonal.clim:stream-finish-output pane)))))

(defun display-chat-transcript-buffer-view (frame pane)
  "Draw the rich, folded view of CHAT-TRANSCRIPT-BUFFER-PANE, with caret and selection."
  (when (chat-transcript-document-mode-p pane)
    (return-from display-chat-transcript-buffer-view
      (display-chat-transcript-document frame pane)))
  (eikonal.clim:window-clear pane)
  (setf (chat-transcript-buffer-caret-record pane) nil
        (chat-transcript-buffer-caret-state pane) nil)
  (ignore-errors (eikonal.clim:stream-set-cursor-position pane 0 0))
  (ignore-errors
    (setf (eikonal.clim:window-viewport-position pane) (values 0 0)))
  (let* ((frame (or frame (eikonal.clim:pane-frame pane)))
         (session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (if (null session)
        (eikonal.clim:draw-text* pane
                                 "没有对话。"
                                 +chat-transcript-side-margin+
                                 +chat-transcript-vertical-margin+)
        (let* ((signature (chat-transcript-buffer-view-signature frame))
               (cached (chat-transcript-buffer-view pane))
               (view (if (and cached
                              (equal signature
                                     (chat-transcript-buffer-view-stamp pane)))
                         cached
                         (build-chat-transcript-buffer-view frame)))
               (x +chat-transcript-side-margin+)
               (width (max 80 (- (or (ignore-errors
                                       (eikonal.clim:stream-text-margin pane))
                                     (+ x 640))
                                 x)))
               (entries (chat-transcript-buffer-entries pane view width))
               (height *chat-scroll-height*)
               (pending (and (typep frame 'eikonal) (frame-user-question frame)))
               (choice (and pending
                            (ignore-errors (pending-question-choice pending))))
               (question-rows (if choice
                                  (or (ignore-errors
                                       (question-choice-row-count choice))
                                      3)
                                  0))
               (question-reserve
                 (if pending
                     (+ (round (* (max 1 question-rows)
                                  (or (ignore-errors
                                       (eikonal.clim:stream-line-height pane))
                                      (* 30 *ui-scale*))))
                        24)
                     0))
               (scroll (max 0 (min (chat-transcript-buffer-scroll pane)
                                   (length entries)))))
          (setf (chat-transcript-buffer-view pane) view
                (chat-transcript-buffer-view-stamp pane) signature
                (chat-transcript-buffer-scroll pane) scroll)
          ;; 光标越界就夹回来（折叠 / 新消息都会让行数变）。
          (let ((point-line (chat-transcript-buffer-point-line pane)))
            (when point-line
              (setf point-line (max 0 (min point-line
                                           (1- (length (chat-transcript-buffer-view-lines view))))
                    (chat-transcript-buffer-point-line pane) point-line
                    (chat-transcript-buffer-point-column pane)
                    (max 0 (min (chat-transcript-buffer-point-column pane)
                                (chat-transcript-buffer-line-length view point-line)))))))
          (multiple-value-bind (start end used)
              (chat-transcript-buffer-page-window pane entries scroll question-reserve)
            (let* ((y (if (zerop scroll)
                          (max +chat-transcript-vertical-margin+
                               (- height +chat-transcript-vertical-margin+
                                  question-reserve used))
                          +chat-transcript-vertical-margin+))
                   (boxes '()))
              (loop for entry in (subseq entries start end)
                    do (destructuring-bind (chunk line-index start-column runs meta indent)
                           entry
                         (let* ((line-height (chat-transcript-entry-height pane entry))
                                (line-ascent (chat-transcript-entry-ascent pane entry))
                                (text-width (chat-transcript-text-width pane chunk runs))
                                (right-p (eq (getf meta :align) :right))
                                (right-margin (or (getf meta :right-margin) 0))
                                (x1 (if right-p
                                        (max x (- (+ x width) right-margin text-width))
                                        (+ x indent)))
                                (x2 (+ x1 text-width)))
                           (push (list line-index start-column x1 x2 y (+ y line-height)
                                       chunk runs meta indent line-ascent)
                                 boxes)
                           (incf y line-height))))
              (setf boxes (nreverse boxes)
                    (chat-transcript-buffer-page-top pane) (if boxes (nth 4 (first boxes)) y)
                    (chat-transcript-buffer-page-entry-boxes pane) boxes)
              (chat-transcript-draw-backgrounds pane boxes view)
              (chat-transcript-draw-selection pane boxes view)
              (chat-transcript-draw-icons pane boxes)
              (chat-transcript-buffer-draw-boxes pane boxes view)
              ;; 光标最后画，盖在字上。
              (when (and (frame-chat-transcript-active frame)
                         (chat-transcript-buffer-point-line pane))
                (chat-transcript-buffer-draw-caret pane view boxes 0))
              ;; 模型正在问人：选项框接在正文下面（QUESTIONS.LISP）。它不进会话，
              ;; 任何一次重画都按 frame 上挂着的那一问重画；翻页时给框留出高度。
              (when pending
                (ignore-errors
                  (eikonal.clim:stream-set-cursor-position
                   pane x (- height +chat-transcript-vertical-margin+
                             question-reserve))
                  (chat-draw-question-choice pane pending)))
              (eikonal.clim:stream-finish-output pane)))))))

;;; ---------------------------------------------------------------------------
;;; 光标
;;; ---------------------------------------------------------------------------

(defclass chat-transcript-cursor-record (eikonal.clim:standard-sequence-output-record) ())

(defun chat-transcript-buffer-caret-geometry (pane view boxes line-height)
  "光标方块在这一页上的几何；point 不在本页时给 NIL。
返回 (LEFT TOP RIGHT BOTTOM CHARACTER BASELINE STYLE INK BACKGROUND-P)。"
  (declare (ignore line-height))
  (let ((point-line (chat-transcript-buffer-point-line pane))
        (point-column (chat-transcript-buffer-point-column pane)))
    (when point-line
      (let* ((line-boxes
               (remove-if-not (lambda (box) (= (first box) point-line)) boxes))
             (box (or
                   ;; 先找**严格落在 chunk 内部**的那一段；列正好落在折行边界时不要选
                   ;; 上一段的末尾，否则光标停在上一行行尾、下一行开头那几个字看起来像
                   ;; 「还在光标后面」（用户报的「测试套件 / 套件」就是这种边界）。
                   (find-if (lambda (box)
                              (and (<= (second box) point-column)
                                   (< point-column
                                      (+ (second box) (length (seventh box))))))
                            line-boxes)
                   ;; 空行 / 行尾：取从光标列开始的那一段；没有就给最后一段。
                   (find-if (lambda (box) (= (second box) point-column)) line-boxes)
                   (car (last line-boxes)))))
        (when box
          (destructuring-bind (line-index start-column x1 x2 y1 y2 chunk runs meta
                                           indent line-ascent)
              box
            (declare (ignore line-index x2 indent line-ascent))
            (let* ((line-text
                     (and view
                          (let ((lines (chat-transcript-buffer-view-lines view)))
                            (and point-line
                                 (< -1 point-line (length lines))
                                 (aref lines point-line)))))
                   (line-runs
                     (and view
                          (let ((runs (chat-transcript-buffer-view-line-runs view)))
                            (and point-line
                                 (< -1 point-line (length runs))
                                 (aref runs point-line)))))
                   ;; (START-COLUMN, CHUNK) 通常是一致的：CHUNK 就是从 START-COLUMN
                   ;; 开始的 LINE-TEXT。旧折行留下的 box 可能把一个 chunk 和另一个
                   ;; 起始列配在一起，于是方块下的字符和方块的 X 来自两个不同的地方
                   ;; —— 光标会停在**前两格**却显示当前这一格（用户报的「前两格」）。
                   ;; 以整行文本为准，别信过时的 pair，从整行里重新找 CHUNK 真正的起点。
                   (start-column
                     (if (and line-text chunk)
                         (or (let ((end (+ start-column (length chunk))))
                               (and (<= 0 start-column)
                                    (<= end (length line-text))
                                    (string= chunk (subseq line-text start-column end))
                                    start-column))
                             (search chunk line-text)
                             start-column)
                         start-column))
                   (offset (max 0 (min (- point-column start-column) (length chunk))))
                   ;; **从整行文本按绝对列取字符**，不要用 CHUNK 的局部 OFFSET。
                   ;; 折行缓存 / 局部重画时 box 的 START-COLUMN 可能和 CHUNK 不是同一份，
                   ;; 用局部 OFFSET 会稳定地取到前面几格的字（用户看到的「前两格」）。
                   (character
                     (if line-text
                         (and (< -1 point-column (length line-text))
                              (char line-text point-column))
                         ;; 无窗口审计 / 刚造出窗格时没有 VIEW：退回 CHUNK 局部。
                         (and (< offset (length chunk)) (char chunk offset))))
                   ;; 样式 / 墨色 / 宽度都从同一份**整行**数据取；没有 line-runs 的
                   ;; 审计视图退回局部 runs。
                   (text-runs (or line-runs runs))
                   (style (or (and line-text
                                   (chat-transcript-run-style-at text-runs point-column))
                              (chat-transcript-run-style-at runs offset)
                              (getf meta :style)
                              *info-pane-text-style*))
                   (ink (or (and line-text
                                 (chat-transcript-run-ink-at text-runs point-column))
                            (chat-transcript-run-ink-at runs offset)
                            (getf meta :ink)
                            eikonal.clim:+black+))
                   (left (if line-text
                             (+ x1 (chat-transcript-text-width
                                    pane line-text text-runs start-column
                                    (max start-column
                                         (min point-column (length line-text)))))
                             (chat-transcript-chunk-x-at-column
                              pane chunk runs start-column
                              (+ start-column offset) x1)))
                   (next (if line-text
                             (+ x1 (chat-transcript-text-width
                                    pane line-text text-runs start-column
                                    (max start-column
                                         (min (1+ point-column) (length line-text)))))
                             (chat-transcript-chunk-x-at-column
                              pane chunk runs start-column
                              (+ start-column offset 1) x1)))
                   ;; 行尾没有「下一个字符」可量：用空格宽度画一个完整方块，否则只剩
                   ;; 1 像素的竖线，看着像光标没走到字后面。
                   (width (let ((measured (round (- next left))))
                            (if (and character (> measured 1))
                                measured
                                (max 1 (round
                                        (chat-transcript-char-width
                                         pane #\Space style))))))
                   (top (+ y1 (round (* (- y2 y1) 0.10))))
                   (bottom (- y2 (round (* (- y2 y1) 0.05))))
                   (pane-width (or (ignore-errors
                                     (round (eikonal.clim:bounding-rectangle-width pane)))
                                  10000))
                   (left (max 0 (min (round left) (max 0 (- pane-width width)))))
                   (baseline (+ y1 (or (ignore-errors
                                        (eikonal.clim:text-style-ascent style pane))
                                       (round (* 0.8 (- y2 y1)))))))
              (list left top (+ left width) bottom character baseline style ink
                    (getf meta :group)))))))))

(defun chat-transcript-buffer-draw-caret (pane view boxes line-height)
  "Draw the block caret as its own output record; return the record (or NIL)."
  (let* ((geometry (chat-transcript-buffer-caret-geometry pane view boxes line-height))
         (point-line (chat-transcript-buffer-point-line pane))
         ;; 行尾就是行尾：即使几何因为上一帧/夹紧拿来了一个字符，也不要把那个字
         ;; 画进方块（用户看到的「句号后面显示什」就是旧字符被画在行尾方块里）。
         (at-end (and point-line
                      (<= (chat-transcript-buffer-line-length view point-line)
                          (chat-transcript-buffer-point-column pane)))))
    (when geometry
      (destructuring-bind (left top right bottom character baseline style ink
                           background-p)
          geometry
        (declare (ignore ink background-p))
        (let ((record
                (eikonal.clim:with-output-to-output-record
                    (pane 'chat-transcript-cursor-record)
                  (eikonal.clim:draw-rectangle* pane left top right bottom
                                                :ink +chat-transcript-cursor-ink+
                                                :filled t)
                  (when (and character (not at-end))
                    (eikonal.clim:with-drawing-options
                        (pane :ink eikonal.clim:+white+ :text-style style)
                      (eikonal.clim:draw-text* pane (string character)
                                               left baseline))))))
          (eikonal.clim:stream-add-output-record pane record)
          (setf (chat-transcript-buffer-caret-record pane) record
                (chat-transcript-buffer-caret-state pane) geometry)
          record)))))

(defun chat-transcript-buffer-paint-caret (pane view)
  "把当前光标**直接**画到 medium 上（不记录），用于局部移动。

`CHAT-TRANSCRIPT-BUFFER-DRAW-CARET` 造的是输出记录，单把它 ADD 进历史并不会立刻显示；
整页重画时流会把记录画出来，局部移动则要在重放旧区域之后补这一次直接绘制。
"
  (let ((state (chat-transcript-buffer-caret-state pane))
        (point-line (chat-transcript-buffer-point-line pane)))
    (when (and state point-line)
      (destructuring-bind (left top right bottom character baseline style ink
                           background-p)
          state
        (declare (ignore ink background-p))
        (let ((at-end (<= (chat-transcript-buffer-line-length view point-line)
                          (chat-transcript-buffer-point-column pane))))
          (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
            (eikonal.clim:draw-rectangle* pane left top right bottom
                                          :ink +chat-transcript-cursor-ink+
                                          :filled t)
            (when (and character (not at-end))
              (eikonal.clim:with-drawing-options
                  (pane :ink eikonal.clim:+white+ :text-style style)
                (eikonal.clim:draw-text* pane (string character) left baseline)))))))))

;;; 不再在 HANDLE-REPAINT :after 里补画光标。
;;;
;;; 那条路径拿的是**上一次显示留下的 boxes / caret 几何**；局部重画（鼠标点击、菜单栏
;;; 出现、窗口暴露）时 boxes 可能已经和当前 point 不是同一帧，补画出来的方块会用一个
;;; 过时的字符（例如「什」）盖在句号后面。光标本体由 DISPLAY-CHAT-TRANSCRIPT-BUFFER-VIEW
;;; 每次整页重画时画成输出记录，暴露时 CLIM 重放记录就够了。

(defun chat-transcript-buffer-redraw-caret (frame)
  "只重画缓冲区窗格的光标：删旧记录、重放旧方块所在的正文、直接画新方块。

方向键每走一步整页 `DISPLAY-CHAT-TRANSCRIPT-BUFFER-VIEW` 实测要几十毫秒（要重排/重画
整页文本）。这里不动整页：`REPAINT-SHEET` 只重放**旧方块盖住的那一小块**，走的是原来
那几条 run 文本记录，字形 hinting / kerning 与整页重画完全一致；新方块再直接画上去。
选区变化不走这条路（那一行/那几行的底色要重铺），仍由调用方整页重画。
"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (view (and pane (chat-transcript-buffer-view pane)))
         (old (and pane (chat-transcript-buffer-caret-record pane)))
         (boxes (and pane (chat-transcript-buffer-page-entry-boxes pane))))
    (when (and pane old view boxes
               (frame-chat-transcript-active frame)
               (eikonal.clim:sheet-grafted-p pane))
      (let ((old-state (chat-transcript-buffer-caret-state pane))
            (old-box (multiple-value-list
                      (eikonal.clim:bounding-rectangle* old))))
        (eikonal.clim:delete-output-record
         old (eikonal.clim:stream-output-history pane) nil)
        (setf (chat-transcript-buffer-caret-record pane) nil)
        (if (and old-state (null (ninth old-state)))
            ;; 普通正文行：直接把旧方块底下**那一个字符**补画回去。
            ;; REPAINT-SHEET 会重放与方块相交的整条文本记录 —— 长折叠摘要一行一百多个字，
            ;; 方向键每走一步都重画整行，就显得发顿。
            (destructuring-bind (left top right bottom character baseline style ink
                                 background-p)
                old-state
              (declare (ignore background-p))
              (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
                (eikonal.clim:draw-rectangle*
                 pane left top right bottom
                 :ink (or (ignore-errors (eikonal.clim:medium-background pane))
                          eikonal.clim:+white+)
                 :filled t)
                (when character
                  (eikonal.clim:with-drawing-options
                      (pane :ink ink :text-style style)
                    (eikonal.clim:draw-text* pane (string character) left baseline)))))
            ;; 用户气泡 / 代码卡这些有底色，还是整块重放。
            (eikonal.clim:repaint-sheet
             pane
             (eikonal.clim:make-rectangle*
              (first old-box) (second old-box)
              (third old-box) (fourth old-box))))
        (let ((new (chat-transcript-buffer-draw-caret pane view boxes 0)))
          (when new
            (chat-transcript-buffer-paint-caret pane view))
          (not (null new)))))))

;;; ---------------------------------------------------------------------------
;;; 点击落点 / 光标可见
;;; ---------------------------------------------------------------------------

(defun chat-transcript-buffer-position-at-pane (pane px py)
  "窗格坐标 (PX, PY) 落在视图的哪一行哪一列，返回 (VALUES LINE COLUMN)。"
  (let ((boxes (chat-transcript-buffer-page-entry-boxes pane)))
    (when boxes
      (let* ((box (or (find-if (lambda (box)
                                 (and (<= (fifth box) py) (< py (sixth box))))
                               boxes)
                      (let ((nearest (first boxes))
                            (distance most-positive-fixnum))
                        (dolist (candidate boxes)
                          (let ((d (min (abs (- py (fifth candidate)))
                                        (abs (- py (sixth candidate))))))
                            (when (< d distance)
                              (setf distance d nearest candidate))))
                        nearest))))
        (when box
          (destructuring-bind (line-index start-column x1 x2 y1 y2 chunk runs meta
                                           indent line-ascent)
              box
            (declare (ignore y1 y2 meta indent line-ascent))
            (values line-index
                    (max start-column
                         (min (+ start-column (length chunk))
                              (if (< px x1)
                                  start-column
                                  (if (>= px x2)
                                      (+ start-column (length chunk))
                                      (chat-transcript-buffer-chunk-column-at-x
                                       pane chunk runs start-column x1 px))))))))))))

(defun chat-transcript-buffer-reveal-point (frame)
  "把页偏移挪到能看见 point 的位置（按折行后的屏幕段算，字号不同的行也算对）。"
  (let* ((pane (and (typep frame 'eikonal) (frame-chat-buffer-pane frame)))
         (view (and pane (chat-transcript-buffer-view pane)))
         (point-line (and pane (chat-transcript-buffer-point-line pane))))
    (when (and pane view point-line (eikonal.clim:sheet-grafted-p pane))
      ;; 光标所在行已经在当前页里：不用再排一遍取全部 entries、也不用扫出 index
      ;; （大对话里那一趟是 O(整个视图)，方向键每走一步都做就卡）。直接说没滚动。
      (let ((boxes (chat-transcript-buffer-page-entry-boxes pane)))
        (when (and boxes (find point-line boxes :key #'first))
          (return-from chat-transcript-buffer-reveal-point nil)))
      (let* ((scroll-before (chat-transcript-buffer-scroll pane))
             (width (max 80 (- (or (ignore-errors
                                     (eikonal.clim:stream-text-margin pane))
                                   (+ +chat-transcript-side-margin+ 640))
                               +chat-transcript-side-margin+)))
             (entries (chat-transcript-buffer-entries pane view width))
             (point-column (chat-transcript-buffer-point-column pane))
             (index (or (loop for entry in entries
                              for i from 0
                              when (and (= (second entry) point-line)
                                        (<= (third entry) point-column)
                                        (<= point-column
                                            (+ (third entry)
                                               (length (first entry)))))
                                return i)
                        (loop for entry in entries
                              for i from 0
                              when (= (second entry) point-line)
                                return i)))
             (total (length entries)))
        (when index
          (let ((scroll (max 0 (min (chat-transcript-buffer-scroll pane) total))))
            (dotimes (ignored 4)
              (declare (ignore ignored))
              (multiple-value-bind (start end)
                  (chat-transcript-buffer-page-window pane entries scroll)
                (cond ((< index start)
                       (incf scroll (- start index)))
                      ((>= index end)
                       (setf scroll (max 0 (- total index 1))))
                      (t (return)))))
            (setf (chat-transcript-buffer-scroll pane)
                  (max 0 (min scroll total)))
            (/= scroll-before (chat-transcript-buffer-scroll pane))))))))
