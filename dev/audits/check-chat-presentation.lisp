;;; 审计：主题化的聊天外观（EIKONAL-CHAT-DSH）。
;;;
;;; 验的是「主题数据 → 绘制」这条链路，不是具体像素级像素对齐：
;;;   * 用户消息按主题的 82% 宽右对齐，气泡/代码卡/表格框真的画进画布；
;;;   * 过程行带图标对象，标题/摘要不再是裸角色行；
;;;   * 代码卡的复制按钮有命中区（表格的复制按钮已去掉）；
;;;   * 滚到底时气泡仍在、两块代码不并成一张卡、CJK 表格竖线对齐；
;;;   * document 模型（typeset）真的按 Markdown 属性量/画标题、粗体、等宽代码。
;;;   * 不加载主题时保持纯文本（不画这些）。
;;;
;;;   sbcl --non-interactive --load check-chat-presentation.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defun presentation-session ()
  (let ((session (eikonal.chat:make-chat-session)))
    (eikonal.chat:chat-append-message session :user "看看这张表和代码。")
    (eikonal.chat:chat-append-message
     session :assistant
     (format nil "表格~%~%| 名称 | 数量 |~%| --- | --- |~%| foo | 12 |~%~%```lisp~%(defun foo (x)~%  (+ x 1))~%```~%改好了。"))
    (eikonal.chat:chat-append-message
     session :assistant "先读一下文件。" :kind :reasoning :duration 1.2)
    session))

(defun render-presentation (document width height &key (presentation t) scroll)
  "把 DOCUMENT 按当前主题渲染成 pattern；返回 (values pattern layout)。

SCROLL 是版面坐标的视口顶部；`:BOTTOM` 表示滚到底。绘制原点用 `INSET - SCROLL`
（与 DOCUMENT-SURFACE-DISPLAY 相同），而 chat-presentation 的可见性判断也按窗格
坐标做 —— 这条路径现在与真窗一致，所以「滚到底气泡还在」能被审计抓到。"
  (let ((pattern nil)
        (layout nil))
    (setf pattern
          (eikonal.clim.extensions:with-output-to-drawing-stream
              (stream :raster :pattern :width width :height height)
            (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
                   (eikonal.editor.base::*document-surface-style-stream* stream))
              (setf layout
                    (eikonal.typesetting:typeset-document
                     document metrics :width (- width 24)
                     :style-context #'eikonal.editor.base::document-surface-style-context
                     :paragraph-style (and presentation
                                           #'eikonal.editor.base::chat-paragraph-style)))
              (let* ((scroll (if (eq scroll :bottom)
                                 (max 0 (- (eikonal.typesetting:layout-height layout)
                                           (- height 24)))
                                 (or scroll 0)))
                     (draw-y (- 12 scroll)))
                (when presentation
                  (eikonal.editor.base::chat-presentation-draw-user-bubbles
                   stream document layout draw-y scroll height)
                  (eikonal.editor.base::chat-presentation-draw-code-cards
                   stream document layout draw-y scroll height)
                  (eikonal.editor.base::chat-presentation-draw-table-frames
                   stream document layout draw-y scroll height))
                ;; 代码卡仍由聊天自己画；表格框交给通用块框（表格是块节点）。
                (let ((eikonal.typesetting:*paint-block-frames* '(:table)))
                  (eikonal.editor.base:paint-typeset-layout
                   layout stream :x 12 :y draw-y))
                (when presentation
                  (eikonal.editor.base::chat-presentation-draw-times
                   stream document layout draw-y scroll height)
                  (eikonal.editor.base::chat-presentation-draw-actions
                   stream document layout draw-y scroll height))))))
    (values pattern layout)))

(defun count-color (pattern r g b)
  (let ((array (climi::pattern-array pattern))
        (width (climi::pattern-width pattern))
        (height (climi::pattern-height pattern))
        (count 0))
    (dotimes (y height)
      (dotimes (x width)
        (let ((pixel (aref array y x)))
          (when (and (= r (ldb (byte 8 16) pixel))
                     (= g (ldb (byte 8 8) pixel))
                     (= b (ldb (byte 8 0) pixel)))
            (incf count)))))
    count))

(defun ink-vertical-extent (pattern x0 x1)
  "PATTERN 里 X0..X1 这几列所有非白墨点的 (values top bottom)；没有墨给 NIL。"
  (let ((array (climi::pattern-array pattern))
        (width (climi::pattern-width pattern))
        (height (climi::pattern-height pattern))
        (top nil)
        (bottom nil))
    (dotimes (y height)
      (loop for x from (max 0 x0) below (min width x1)
            do (let ((pixel (aref array y x)))
                 (when (< (+ (ldb (byte 8 16) pixel)
                             (ldb (byte 8 8) pixel)
                             (ldb (byte 8 0) pixel))
                          600)
                   (setf top (if top (min top y) y)
                         bottom (if bottom (max bottom y) y))))))
    (values top bottom)))

(defun line-role (document line)
  (let ((index (eikonal.typesetting:line-box-node-first line)))
    (and (< index (eikonal.document:document-node-count document))
         (getf (eikonal.document:node-attributes
                (eikonal.document:document-node-at document index))
               :role))))

;;; ---------------------------------------------------------------------------
;;; 1. 主题加载与投影
;;; ---------------------------------------------------------------------------

(eikonal.theme:load-theme :eikonal-light)
(eikonal.theme:load-theme :eikonal-chat-dsh)
(check "dsh 主题设置了 presentation"
       (and eikonal.chat:*chat-presentation*
            (eikonal.chat:chat-presentation-right-time-p)))
(check "正文不画角色行，过程行保留"
       (and (null (eikonal.chat:chat-presentation-role-header-p :user :text))
            (null (eikonal.chat:chat-presentation-role-header-p :assistant :text))
            (eikonal.chat:chat-presentation-role-header-p :assistant :tool-call)))

(let* ((session (presentation-session))
       (document (eikonal.chat:chat-session-document session :flat t)))
  ;; 过程消息的头是图标对象 + 标题。
  (let* ((process (find :reasoning (eikonal.chat:chat-session-messages session)
                        :key #'eikonal.chat:chat-message-kind))
         (children (eikonal.chat::message-node-children process)))
    (check "过程行首是图标对象"
           (eq (eikonal.document:node-kind (first children)) :inline-object)
           (format nil "~s" (eikonal.document:node-kind (first children))))
    (check "过程行标题不是裸角色行"
           (let ((text (eikonal.document:node-text (second children))))
             (and (search "思考" text)
                  (null (search "Assistant" text))))))
  ;; 行首图标与标题的墨心要对齐：图标按方框贴行顶画，汉字的墨迹落在线盒偏下，
  ;; 不补这一档图标就比标题高半个字（用户 2026-11-04 报「折叠行图标都略微靠上」）。
  (let* ((document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.document:make-inline-object
                                  (eikonal.chat:make-chat-icon :think))
                                 (eikonal.document:make-text-run
                                  " 思考" :attributes '(:bold t)))))
         (pattern (render-presentation document 240 80 :presentation nil)))
    (multiple-value-bind (icon-top icon-bottom)
        (ink-vertical-extent pattern 12 30)
      (multiple-value-bind (text-top text-bottom)
          (ink-vertical-extent pattern 30 120)
        (check "折叠行图标与标题的墨心对齐（差 ≤ 1px）"
               (and icon-top text-top
                    (<= (abs (- (/ (+ icon-top icon-bottom) 2)
                                (/ (+ text-top text-bottom) 2)))
                        1))
               (format nil "图标 ~a..~a，文字 ~a..~a"
                       icon-top icon-bottom text-top text-bottom)))))
  (multiple-value-bind (pattern layout)
      (render-presentation document 760 760)
    (check "用户气泡底色出现"
           (plusp (count-color pattern 237 244 255))
           (format nil "~d" (count-color pattern 237 244 255)))
    (check "代码卡标题底色出现"
           (> (count-color pattern 235 235 235) 1000)
           (format nil "~d" (count-color pattern 235 235 235)))
    ;; 代码卡外沿不能贴面板边：正文在 inset=12，卡片在正文外再留 padding=8，只靠这一档
    ;; 离边只剩 4px（用户 2026-11-04 报「代码框左右两边离边界也应该有一点距离」）。
    (multiple-value-bind (card-x1 card-x2)
        (eikonal.editor.base::chat-presentation-code-card-x-range
         (eikonal.chat:chat-presentation-value :code-card) 736)
      (check "代码卡左右离面板边至少 6px"
             (and (>= card-x1 6)
                  (<= card-x2 (- (+ 736 24) 6)))
             (format nil "x ~s..~s（面板 760）" card-x1 card-x2)))
    (check "表格边框色出现"
           (plusp (count-color pattern 199 199 199))
           (format nil "~d" (count-color pattern 199 199 199)))
    ;; 表格外框的左右沿：和代码卡一样，宽表不能贴面板边。用户 2026-11-04 要求
    ;; 「表格设计 fancy 一点，左边也应该离边界有一点距离」。
    (let ((table (eikonal.chat:chat-presentation-value :table)))
      (multiple-value-bind (x1 x2)
          (eikonal.editor.base::chat-presentation-table-x-range table 736 760)
        (check "表格左右离面板边至少 6px"
               (and (>= x1 6) (<= x2 (- 760 6)))
               (format nil "x ~s..~s" x1 x2)))
      (check "表格左侧强调条出现"
             (plusp (count-color pattern 185 200 232))
             (format nil "~d" (count-color pattern 185 200 232))))
    ;; 用户消息的行盒应该被推到右边（组内统一右对齐），不是从 x=0 起。
    (let ((user-line (find-if
                      (lambda (line)
                        ;; 空行（消息末尾 / 段间）也可能带 :ROLE，但它没有盒；取第一条
                        ;; 真有文字的用户行。
                        (and (eikonal.typesetting:line-box-boxes line)
                             (eq :user (line-role document line))))
                      (coerce (eikonal.typesetting:layout-lines layout) 'list))))
      (check "用户消息行右对齐"
             (and user-line
                  (> (eikonal.typesetting:box-x user-line) 0))
             (and user-line (format nil "x=~a" (eikonal.typesetting:box-x user-line))))
      ;; 光标和命中都要跟着盒走：右对齐只挪了 BOX-X，按盒宽从 0 累加会把它留在行首 ——
      ;; 光标块画在气泡左边的空白里、方块里还带着正文那个字，就是用户 2026-11-03 报的
      ;; 「光标滑过那一行左边，会显露出同样的输入内容」。
      (let ((box (first (eikonal.typesetting:line-box-boxes user-line))))
        (multiple-value-bind (x y)
            (eikonal.typesetting:layout-caret
             layout (eikonal.document:make-document-position
                     (eikonal.typesetting:text-box-node-index box)
                     (eikonal.typesetting:text-box-start box)))
          (check "气泡行上的光标落在气泡里（不在行首空白）"
                 (and x y (>= x (eikonal.typesetting:box-x box)))
                 (format nil "caret x=~a，盒 x=~a" x (eikonal.typesetting:box-x box))))
        (check "点气泡左边空白不落进正文"
               (null (eikonal.typesetting:layout-position-at
                      layout 0 (eikonal.typesetting:line-box-y user-line))))
        (check "点在气泡上能定位到这条消息"
               (eql (eikonal.typesetting:text-box-node-index box)
                    (nth-value 0 (eikonal.typesetting:layout-position-at
                                  layout
                                  (+ (eikonal.typesetting:box-x box) 1)
                                  (eikonal.typesetting:line-box-y user-line)))))))))

;;; ---------------------------------------------------------------------------
;;; 1b. document 模型的样式 / 滚动 / 分组（2026-11-03 修的三处）
;;; ---------------------------------------------------------------------------

(defun markdown-style-session ()
  (let ((session (eikonal.chat:make-chat-session)))
    (eikonal.chat:chat-append-message
     session :assistant
     (format nil
             (concatenate 'string
                          "## 标题~%~%正文 **加粗** 和 `行内代码`。~%~%"
                          "```lisp~%(defun demo (x)~%  (+ x 1))~%```~%~%"
                          "中间一段。~%~%```~%(+ 1 2)~%```~%~%"
                          "| 名称 | 数量 | 备注 |~%| --- | --- | --- |~%"
                          "| 中文名 | 3 | 长一点 |~%| foo | 12 | 短 |~%")))
    session))

(defun line-text (line)
  (eikonal.editor.base::chat-presentation-line-text line))

(defun line-attribute (document line key)
  (let ((index (eikonal.typesetting:line-box-node-first line)))
    (and (< index (eikonal.document:document-node-count document))
         (getf (eikonal.document:node-attributes
                (eikonal.document:document-node-at document index))
               key))))

(let* ((session (markdown-style-session))
       (document (eikonal.chat:chat-session-document session :flat t)))
  (multiple-value-bind (pattern layout)
      (render-presentation document 760 900)
    (check "行内代码有 chip 底色（dsh web 的行内代码）"
           (plusp (count-color pattern 241 242 244))
           (format nil "~d 像素" (count-color pattern 241 242 244)))
    (let* ((lines (coerce (eikonal.typesetting:layout-lines layout) 'list))
           (heading (find-if (lambda (line) (search "标题" (line-text line))) lines))
           (body (find-if (lambda (line) (search "正文" (line-text line))) lines))
           (code (find-if (lambda (line) (search "defun" (line-text line))) lines))
           (heading-style (and heading
                               (eikonal.typesetting:text-box-style
                                (find-if #'eikonal.typesetting:text-box-p
                                         (eikonal.typesetting:line-box-boxes heading)))))
           (body-style (and body
                            (eikonal.typesetting:text-box-style
                             (find-if #'eikonal.typesetting:text-box-p
                                      (eikonal.typesetting:line-box-boxes body)))))
           (code-box (and code
                          ;; 代码块是块节点（UD1 3.3）：文字盒在块盒的子行里，递归找。
                          (labels ((find-text (box)
                                     (typecase box
                                       (eikonal.typesetting:text-box
                                        (and (search "defun"
                                                     (eikonal.typesetting:text-box-string box))
                                             box))
                                       (eikonal.typesetting:line-box
                                        (some #'find-text
                                              (eikonal.typesetting:line-box-boxes box)))
                                       (eikonal.typesetting:vbox
                                        (some #'find-text
                                              (eikonal.typesetting:vbox-children box)))
                                       (eikonal.typesetting:hbox
                                        (some #'find-text
                                              (eikonal.typesetting:hbox-children box)))
                                       (t nil))))
                            (some #'find-text
                                  (eikonal.typesetting:line-box-boxes code))))))
      (check "Markdown 标题真的比正文大（typeset 带了 style-context）"
             (and heading-style body-style
                  (> (eikonal.clim:text-style-size heading-style)
                     (eikonal.clim:text-style-size body-style)))
             (and heading-style body-style
                  (format nil "~a vs ~a"
                          (eikonal.clim:text-style-size heading-style)
                          (eikonal.clim:text-style-size body-style))))
      (check "代码块按等宽字体量/画"
             (and code-box
                  (eq :fix (eikonal.clim:text-style-family
                            (eikonal.typesetting:text-box-style code-box)))))
      ;; 行内代码：正文里的「行内代码」第一个字盒应走 :FIX。
      (let ((inline nil))
        (dolist (line lines)
          (dolist (box (eikonal.typesetting:line-box-boxes line))
            (when (and (eikonal.typesetting:text-box-p box)
                       (equal "行" (eikonal.typesetting:text-box-string box)))
              (setf inline box))))
        (check "行内代码走等宽族"
               (and inline
                    (eq :fix (eikonal.clim:text-style-family
                              (eikonal.typesetting:text-box-style inline))))))
      (check "两个代码块各成一组，不并成一张大卡"
             (= 2 (length (eikonal.editor.base::chat-presentation-code-groups
                           document layout)))
             (format nil "~d 组"
                     (length (eikonal.editor.base::chat-presentation-code-groups
                              document layout))))
      ;; 表格的竖线按显示列宽应落在同一列（汉字算 2 列）。最后一列的补白会被
      ;; 排版裁掉，所以看每条竖线**之前的列数**，不看整行总宽。
      (let* ((table-lines (remove-if-not
                           (lambda (line) (eq :table (line-attribute document line :block-kind)))
                           lines))
             (bar-columns
               (lambda (text)
                 (loop for position = (position #\│ text)
                         then (position #\│ text :start (1+ position))
                       while position
                       collect (eikonal.markdown::markdown-string-columns
                                (subseq text 0 position)))))
             (columns (mapcar (lambda (line) (funcall bar-columns (line-text line)))
                              table-lines)))
        (check "表格按显示列宽对齐（汉字 2 列）"
               (and table-lines
                    (loop for bar below (length (first columns))
                          always (= 1 (length (remove-duplicates
                                               (mapcar (lambda (row) (nth bar row))
                                                       columns))))))
               (format nil "~s" columns))))))

;; 代码卡复制文本：块节点上线后文字在块盒子行里，复制内容必须包含整块（含多行）。
(let* ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message
   session :assistant
   (format nil "```lisp~%(one)~%(two)~%```"))
  (let* ((document (eikonal.chat:chat-session-document session :flat t)))
    (multiple-value-bind (pattern layout)
        (render-presentation document 700 400)
      (declare (ignore pattern))
      (let* ((group (first (eikonal.editor.base::chat-presentation-code-groups
                            document layout)))
             (text (and group
                        (eikonal.editor.base::chat-presentation-group-text group))))
        (check "代码卡复制内容含整块两行"
               (and text (search "(one)" text) (search "(two)" text))
               (format nil "~s" text))))))

;; 块身份分组：两块**内容相同**的相邻代码必须各成一张卡（按 :BLOCK-ID 分组，
;; 不是按「连续且都是代码行」并成一张）。
(let* ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message
   session :assistant
   (format nil "```lisp~%(+ 1 2)~%```~%```lisp~%(+ 1 2)~%```"))
  (let* ((document (eikonal.chat:chat-session-document session :flat t)))
    (multiple-value-bind (pattern layout)
        (render-presentation document 700 400)
      (declare (ignore pattern))
      (check "两块内容相同的代码各成一组（按块身份，不按连续性）"
             (= 2 (length (eikonal.editor.base::chat-presentation-code-groups
                           document layout)))
             (format nil "~d 组"
                     (length (eikonal.editor.base::chat-presentation-code-groups
                              document layout)))))))

;; 两张相邻表格同理：各成一组。
(let* ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message
   session :assistant
   (format nil "| a |~%| --- |~%| 1 |~%~%| a |~%| --- |~%| 1 |"))
  (let* ((document (eikonal.chat:chat-session-document session :flat t)))
    (multiple-value-bind (pattern layout)
        (render-presentation document 700 400)
      (declare (ignore pattern))
      (check "两张相邻表格各成一组（按块身份）"
             (= 2 (length (eikonal.editor.base::chat-presentation-table-groups
                           document layout)))
             (format nil "~d 组"
                     (length (eikonal.editor.base::chat-presentation-table-groups
                              document layout)))))))

;; 表格下面要留一档：外框自己在下沿多画 PADDING（6px），正文紧贴着行盒起排就会
;; 压进框里（用户 2026-11-04 报「表格下面和文字挨上了」）。
(let* ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message
   session :assistant
   (format nil "表格~%~%| 名称 | 数量 |~%| --- | --- |~%| foo | 12 |~%~%改好了。"))
  (let* ((document (eikonal.chat:chat-session-document session :flat t)))
    (multiple-value-bind (pattern layout)
        (render-presentation document 700 600)
      (declare (ignore pattern))
      (let* ((lines (coerce (eikonal.typesetting:layout-lines layout) 'list))
             (last-table
               (car (last (remove-if-not
                           (lambda (line) (eq :table (line-attribute document line :block-kind)))
                           lines))))
             (after (second (member last-table lines :test #'eq)))
             (gap (and after
                       (- (eikonal.editor.base::chat-presentation-line-top after 0)
                          (eikonal.editor.base::chat-presentation-line-bottom
                           last-table 0)))))
        (check "表格最后一行与下面文字之间留出空隙（≥ 6px）"
               (and gap (>= gap 6))
               (format nil "间距 ~s" gap))))))

;; 滚动到底时，用户气泡仍要画（可见性判断不能拿版面 SCROLL 去比窗格坐标）。
(let* ((session (eikonal.chat:make-chat-session))
       (long (with-output-to-string (out)
               (dotimes (i 80) (format out "第 ~d 行正文。~%" i)))))
  (eikonal.chat:chat-append-message session :assistant long)
  (eikonal.chat:chat-append-message session :user "最后一条。")
  (let* ((document (eikonal.chat:chat-session-document session :flat t)))
    (multiple-value-bind (pattern layout)
        (render-presentation document 760 500 :scroll :bottom)
      (declare (ignore layout))
      (check "滚到底时用户气泡仍然可见"
             (plusp (count-color pattern 237 244 255))
             (format nil "~d 像素" (count-color pattern 237 244 255))))))

;; 流式刚开始时，消息末尾会挂一串空行：这些空行**不能算进**用户消息组 ——
;; 算进去的话气泡矩形拉到视口底部，整个界面糊成一片蓝（用户 2026-11-03 报
;; 「每次输入后蓝色气泡不停打换行、界面被蓝色填满」）。
(let* ((session (eikonal.chat:make-chat-session)))
  ;; 文本本身就以一串空行结尾，模拟刚发出去、流式回复还没到的样子。
  (eikonal.chat:chat-append-message session :user (format nil "问一句~%~%~%~%~%"))
  (let* ((document (eikonal.chat:chat-session-document session :flat t)))
    (eikonal.clim.extensions:with-output-to-drawing-stream
        (stream :raster :pattern :width 760 :height 700)
      (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
             (layout (eikonal.typesetting:typeset-document
                      document metrics :width 736
                      :paragraph-style #'eikonal.editor.base::chat-paragraph-style))
             (groups (eikonal.editor.base::chat-presentation-message-groups
                      document layout))
             (user (find-if (lambda (group) (eql (car group) 0)) groups)))
        (check "用户消息组只含它自己的行（不吃尾部空行）"
               (and user (= 1 (length (cdr user))))
               (format nil "行数 ~a" (and user (length (cdr user)))))))
    ;; 再看一眼像素：气泡底色只该盖住那一行，不能铺满整个视口。
    (multiple-value-bind (pattern layout)
        (render-presentation document 760 500 :scroll :bottom)
      (declare (ignore layout))
      (let ((blue (count-color pattern 237 244 255)))
        (check "尾部空行不再把用户气泡拉满屏"
               (< blue 60000)
               (format nil "蓝色 ~d 像素（视口 760×500）" blue))))))

;; 流式回复本身是一个**块节点**（live 块），在版面里占一行。这一行必须带自己的
;; 节点下标；不写时默认 0，而 0 在摊平投影里是第一条消息的换行 —— 这条块行被算进
;; 第一条消息，画出一个裹着流式回答的蓝气泡，底部还印着第一条消息的时间
;; （用户 2026-11-03 报「蓝色气泡依然撑起来了，里面有个时间戳 11:30」）。
(let* ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message session :user "你好")
  (eikonal.chat:chat-append-message session :assistant "我在。")
  (eikonal.chat:chat-session-note-live-answer
   session (format nil "流式第一行~%第二行~%第三行"))
  (let* ((document (eikonal.chat:chat-session-document session :flat t)))
    (eikonal.clim.extensions:with-output-to-drawing-stream
        (stream :raster :pattern :width 760 :height 700)
      (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
             (layout (eikonal.typesetting:typeset-document
                      document metrics :width 736
                      :paragraph-style #'eikonal.editor.base::chat-paragraph-style))
             (lines (coerce (eikonal.typesetting:layout-lines layout) 'list))
             (groups (eikonal.editor.base::chat-presentation-message-groups
                      document layout))
             (zero-groups (remove-if-not (lambda (group) (eql (car group) 0))
                                         groups))
             (user (first zero-groups))
             (block-line
               (find-if (lambda (line)
                          (let ((index (eikonal.typesetting:line-box-node-first line)))
                            (and (eikonal.typesetting:line-box-boxes line)
                                 (< index (eikonal.document:document-node-count document))
                                 (eq :block (eikonal.document:node-kind
                                             (eikonal.document:document-node-at
                                              document index))))))
                        lines)))
        (check "live 块行带自己的节点下标（不冒充第一条消息）"
               (and block-line
                    (plusp (eikonal.typesetting:line-box-node-first block-line)))
               (format nil "node-first=~a"
                       (and block-line
                            (eikonal.typesetting:line-box-node-first block-line))))
        ;; 分组是**按连续行**做的：块行冒充 msg=0 时不是在开头那一组里，而是在篇末
        ;; 另起一个 key=0 的组 —— 于是画出一个裹着流式回答的蓝气泡，时间戳落在它底部
        ;; （「里面有个时间戳 11:30」）。所以要数 key=0 的组数，不能只看第一组。
        (check "第一条消息只有一个气泡组、只含自己的行"
               (and (= 1 (length zero-groups))
                    (= 1 (length (cdr user))))
               (format nil "~d 组 / ~d 行"
                       (length zero-groups) (and user (length (cdr user)))))
        (multiple-value-bind (x1 y1 x2 y2)
            (eikonal.editor.base::chat-presentation-group-rect user 12 14 5 18)
          (declare (ignore x1 x2))
          (check "用户气泡高度正常（不撑满视口）"
                 (and y1 (< (- y2 y1) 100))
                 (format nil "~,1f px" (and y1 (- y2 y1)))))))
    ;; 像素那一层再看一眼：气泡只能盖住自己那一行。
    (multiple-value-bind (pattern layout)
        (render-presentation document 760 500 :scroll :bottom)
      (declare (ignore layout))
      (let ((blue (count-color pattern 237 244 255)))
        (check "live 块不再把气泡糊满屏"
               (< blue 6000)
               (format nil "蓝色 ~d 像素（视口 760×500）" blue))))))

;;; 气泡的下沿在**文字下沿之外**（padding-bottom，右下角的时间画在里面）。下一行只按
;;; 「文字下沿 + 消息间距」起排的话会落进这层 padding 里 —— 过程串总账那行和蓝框重合
;;; （用户 2026-11-04 报「已完成…用时 3014 秒和气泡有重合部分」）。排版要把气泡也当成
;;; 占高度的盒子：用户消息那组结束时交出 padding-bottom（chat-paragraph-style 的
;;; `:after`，由 typeset-document 在**组**落下去时计入 Y）。
(defun bubble-geometry (session)
  "返回 (values 气泡矩形 (x1 y1 x2 y2) 用户消息的行 气泡后面那一行)。"
  (let* ((document (eikonal.chat:chat-session-document session :flat t))
         (result nil))
    (eikonal.clim.extensions:with-output-to-drawing-stream
        (stream :raster :pattern :width 760 :height 620)
      (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
             (layout (eikonal.typesetting:typeset-document
                      document metrics :width 736
                      :paragraph-style #'eikonal.editor.base::chat-paragraph-style))
             (lines (coerce (eikonal.typesetting:layout-lines layout) 'list))
             (groups (eikonal.editor.base::chat-presentation-message-groups
                      document layout))
             (user (find-if (lambda (group)
                              (eq (eikonal.editor.base::chat-presentation-line-role
                                   document (first (cdr group)))
                                  :user))
                            groups))
             (bubble (eikonal.chat:chat-presentation-value :user-bubble)))
        (multiple-value-bind (x1 y1 x2 y2)
            (eikonal.editor.base::chat-presentation-group-rect
             user 0
             (or (getf bubble :padding-x) 14)
             (or (getf bubble :padding-y) 5)
             (or (getf bubble :padding-bottom) 18))
          (setf result
                (list (list x1 y1 x2 y2)
                      (cdr user)
                      (nth (1+ (position (car (last (cdr user))) lines)) lines))))))
    (values-list result)))

;; 用户发完一句、回复从过程串（思考 + 工具调用）开始：总账那行以前落在气泡下沿里。
(let* ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message session :user "帮我看下这个文件。")
  (eikonal.chat:chat-append-message session :assistant "先读一下。" :kind :reasoning
                                    :duration 1.2)
  (eikonal.chat:chat-append-message session :assistant "{}" :kind :tool-call
                                    :tool-name "bash" :duration 0.4)
  (eikonal.chat:chat-append-message session :assistant "a.txt" :kind :tool-result
                                    :tool-name "bash" :duration 2.0)
  (multiple-value-bind (rect user-lines next) (bubble-geometry session)
    (declare (ignore user-lines))
    (destructuring-bind (x1 y1 x2 y2) rect
      (declare (ignore x1 x2))
      (check "气泡下面的下一行从气泡外沿起排（不压在 padding 里）"
             (and next
                  (>= (eikonal.editor.base::chat-presentation-line-top next 0) y2))
             (format nil "气泡 [~,1f, ~,1f]，下一行 top ~,1f"
                     y1 y2
                     (and next (eikonal.editor.base::chat-presentation-line-top next 0)))))))

;; 短消息也要有时间：用户 2026-11-15 报「我输入的测试下面的时间戳没有显示」。
;; 两层原因：时间按小号字**画**，却拿正文默认字号去**量**宽度 —— 「测试」这种两个字
;; 的消息量出来永远「放不下」，绘制层于是整条跳过；再短一点（一个字母）连小号字都
;; 比文字宽，气泡得先长到容得下时间。现在量/画共用同一套字号，气泡内宽也至少抬到
;; 时间宽度（向左长，右沿不动，右对齐的版面不用重排）。
(defparameter *fixed-time-stamp* (encode-universal-time 0 30 11 5 11 2026)
  "固定 11:30：审计不能因为「现在几点」而变。")

(defun time-label-width (label)
  "按画时间的那套小号字量宽度（与绘制层同一份缓存，所以和气泡最小内宽同源）。"
  (let ((width nil))
    (eikonal.clim.extensions:with-output-to-drawing-stream
        (stream :raster :pattern :width 8 :height 8)
      (setf width (eikonal.editor.base::chat-presentation-time-width stream label)))
    width))

(defun dark-pixels-in-box (pattern x1 y1 x2 y2)
  (let ((array (climi::pattern-array pattern))
        (width (climi::pattern-width pattern))
        (height (climi::pattern-height pattern))
        (count 0))
    (loop for y from (max 0 (floor y1)) below (min height (ceiling y2))
          do (loop for x from (max 0 (floor x1)) below (min width (ceiling x2))
                   do (let ((pixel (aref array y x)))
                        (when (< (+ (ldb (byte 8 16) pixel)
                                    (ldb (byte 8 8) pixel)
                                    (ldb (byte 8 0) pixel))
                                 600)
                          (incf count)))))
    count))

(dolist (text '("测试" "a"))
  (let* ((session (eikonal.chat:make-chat-session)))
    (eikonal.chat:chat-append-message session :user text :timestamp *fixed-time-stamp*)
    (let ((document (eikonal.chat:chat-session-document session :flat t)))
      (multiple-value-bind (pattern layout)
          (render-presentation document 760 300)
        (let* ((groups (eikonal.editor.base::chat-presentation-message-groups
                        document layout))
               (user (find-if (lambda (group)
                                (eq (eikonal.editor.base::chat-presentation-line-role
                                     document (first (cdr group)))
                                    :user))
                              groups))
               (label (eikonal.editor.base::chat-presentation-group-time-label
                       document user))
               (label-width (time-label-width label))
               (bubble (eikonal.chat:chat-presentation-value :user-bubble))
               (pad-x (or (getf bubble :padding-x) 14))
               (pad-bottom (or (getf bubble :padding-bottom) 18)))
          (multiple-value-bind (x1 y1 x2 y2)
              (eikonal.editor.base::chat-presentation-group-rect
               user 12 pad-x (or (getf bubble :padding-y) 5) pad-bottom
               :min-inner-width label-width)
            (declare (ignore y1))
            (check (format nil "短消息「~a」的气泡内宽容得下右侧时间" text)
                   (and label (<= label-width (- x2 x1 pad-x pad-x)))
                   (format nil "时间 ~a（~,1f px），内宽 ~,1f px"
                           label label-width
                           (- x2 x1 (* 2 pad-x))))
            (let ((ink (dark-pixels-in-box pattern x1 (- y2 pad-bottom) x2 y2)))
              (check (format nil "短消息「~a」右下角画出了时间" text)
                     (and label (plusp ink))
                     (format nil "时间 ~a，padding 带里 ~d 个墨点" label ink)))))))))

;; 多行用户消息：padding 属于**整条消息**，不能把同一个气泡里的行距撑开
;; （把 `:after` 逐段加就会这样：18px 落进每一行之间）。
(let* ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message session :user (format nil "第一行~%第二行~%第三行"))
  (eikonal.chat:chat-append-message session :assistant "收到。")
  (multiple-value-bind (rect user-lines next) (bubble-geometry session)
    (destructuring-bind (x1 y1 x2 y2) rect
      (declare (ignore x1 y1 x2))
      (let* ((tops (mapcar (lambda (line)
                             (eikonal.editor.base::chat-presentation-line-top line 0))
                           user-lines))
             (pitches (mapcar #'- (cdr tops) tops))
             (heights (mapcar #'eikonal.typesetting:box-height
                              (butlast user-lines))))
        (check "多行用户消息：气泡里的行距跟着行高（padding 只加在整条消息之后）"
               (and (= (length user-lines) 3)
                    (every (lambda (pitch height) (< (abs (- pitch height)) 0.5))
                           pitches heights)
                    next
                    (>= (eikonal.editor.base::chat-presentation-line-top next 0) y2))
               (format nil "行距 ~s / 行高 ~s，气泡下沿 ~,1f，下一行 top ~,1f"
                       pitches heights y2
                       (and next
                            (eikonal.editor.base::chat-presentation-line-top next 0))))))))

;; 过程串总账行下面那条正文：只留过程间距（4），不再空出一整行（消息间距 24）。
;; 用户 2026-11-04 报「已完成那一行和下面内容之间的空行去掉」。
(let* ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message session :assistant "先看看。" :kind :reasoning
                                    :duration 1.0)
  (eikonal.chat:chat-append-message session :assistant "a.txt" :kind :tool-result
                                    :tool-name "bash" :duration 2.0)
  (eikonal.chat:chat-append-message session :assistant "改好了。")
  (let* ((document (eikonal.chat:chat-session-document session :flat t)))
    (eikonal.clim.extensions:with-output-to-drawing-stream
        (stream :raster :pattern :width 760 :height 620)
      (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
             (layout (eikonal.typesetting:typeset-document
                      document metrics :width 736
                      :paragraph-style #'eikonal.editor.base::chat-paragraph-style))
             (lines (coerce (eikonal.typesetting:layout-lines layout) 'list))
             (summary (find-if (lambda (line) (search "已完成" (line-text line)))
                               lines))
             (next (and summary (nth (1+ (position summary lines)) lines)))
             (gap (and next
                       (- (eikonal.editor.base::chat-presentation-line-top next 0)
                          (eikonal.editor.base::chat-presentation-line-bottom
                           summary 0))))
             (message-gap (eikonal.chat:chat-presentation-gap :message 16)))
        (check "总账行下面不再空一行（正文紧跟，只留过程间距）"
               (and gap (plusp gap) (< gap 8) (< gap message-gap))
               (format nil "间距 ~s（消息间距 ~s）" gap message-gap))))))

;; 展开的过程串：抬头在左沿，成员行缩进一档（它们是这个框里的行，不是新的顶层项）。
;; 用户 2026-11-04 要「总账行是一个总框包含其他折叠行」。
(let* ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message session :assistant "先看看。" :kind :reasoning
                                    :duration 1.0)
  (eikonal.chat:chat-append-message session :assistant "a.txt" :kind :tool-result
                                    :tool-name "bash" :duration 2.0)
  (let* ((messages (eikonal.chat:chat-session-messages session))
         (first-message (first messages))
         (eikonal.chat::*group-expanded-p*
           (lambda (key) (eq key first-message)))
         (document (eikonal.chat:chat-session-document session :flat t)))
    (eikonal.clim.extensions:with-output-to-drawing-stream
        (stream :raster :pattern :width 760 :height 620)
      (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
             (layout (eikonal.typesetting:typeset-document
                      document metrics :width 736
                      :paragraph-style #'eikonal.editor.base::chat-paragraph-style))
             (lines (coerce (eikonal.typesetting:layout-lines layout) 'list))
             (header (find-if (lambda (line) (search "已完成" (line-text line)))
                              lines))
             (member (find-if (lambda (line) (search "bash" (line-text line)))
                              lines))
             (indent (or (getf (eikonal.chat:chat-presentation-value :process)
                               :member-indent)
                         16)))
        (check "展开的过程串：成员行缩进在抬头里面"
               (and header member
                    (< (abs (eikonal.typesetting::line-box-x header)) 0.5)
                    (>= (eikonal.typesetting::line-box-x member) (1- indent)))
               (format nil "抬头 x=~s，成员 x=~s（缩进 ~s）"
                       (and header (eikonal.typesetting::line-box-x header))
                       (and member (eikonal.typesetting::line-box-x member))
                       indent))))))

;;; ---------------------------------------------------------------------------
;;; 2. 代码卡的复制命中区（表格右上角的复制按钮已经去掉）
;;; ---------------------------------------------------------------------------

(let* ((session (presentation-session))
       (document (eikonal.chat:chat-session-document session :flat t)))
  (eikonal.clim.extensions:with-output-to-drawing-stream
      (stream :raster :pattern :width 760 :height 760)
    (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
           (layout (eikonal.typesetting:typeset-document
                    document metrics :width 736
                    :paragraph-style #'eikonal.editor.base::chat-paragraph-style))
           (code-region (eikonal.editor.base::chat-presentation-code-action-region
                         stream document
                         (first (eikonal.editor.base::chat-presentation-code-groups
                                 document layout))
                         12 0 760
                         (eikonal.chat:chat-presentation-value :code-card))))
      (check "代码卡有复制命中区"
             (and code-region (stringp (getf code-region :copy))
                  (plusp (length (getf code-region :copy)))))
      (check "代码卡复制内容含 defun"
             (and code-region (search "defun" (getf code-region :copy)))))))

;;; ---------------------------------------------------------------------------
;;; 2b. 交互区的命中测试
;;; ---------------------------------------------------------------------------

(let ((pane (make-instance 'eikonal.editor.base::document-surface-pane)))
  (setf (eikonal.editor.base::document-surface-action-regions pane)
        (list (list 10 20 40 36 :copy "hello" :kind :code :key :probe)))
  (check "命中复制按钮"
         (eq :probe (getf (eikonal.editor.base::chat-presentation-region-at
                           pane 25 25)
                          :key)))
  (check "按钮外不命中"
         (null (eikonal.editor.base::chat-presentation-region-at pane 5 5)))
  (check "命中区带复制文本"
         (equal "hello"
                (getf (eikonal.editor.base::chat-presentation-region-at
                       pane 25 25)
                      :copy))))

;;; ---------------------------------------------------------------------------
;;; 3. 不加载主题 = 纯文本
;;; ---------------------------------------------------------------------------

(eikonal.theme:disable-theme :eikonal-chat-dsh)
(check "停用主题后 presentation 回到 NIL"
       (null eikonal.chat:*chat-presentation*))
(let* ((session (presentation-session))
       (document (eikonal.chat:chat-session-document session :flat t)))
  (multiple-value-bind (pattern layout)
      (render-presentation document 760 760 :presentation nil)
    (declare (ignore layout))
    (check "纯文本没有用户气泡底色"
           (zerop (count-color pattern 237 244 255)))
    (check "纯文本没有代码卡标题底色"
           (< (count-color pattern 235 235 235) 500)
           (format nil "~d" (count-color pattern 235 235 235)))))

;;; ---------------------------------------------------------------------------
;;; 4. 底边只画整行：转录区下沿贴着状态行，跨过下沿的半行只留下顶上几像素，
;;;    看上去就是「末行下面一条很细的残线」（用户 2026-10-26 报过一次，2026-11-04
;;;    又见）。聊天转录窗格打开了 WHOLE-LINES，跨线的行整行不画。
;;; ---------------------------------------------------------------------------

(eikonal.theme:load-theme :eikonal-chat-dsh)

(let* ((session (eikonal.chat:make-chat-session))
       (_ (eikonal.chat:chat-append-message session :user "看看这个文件"))
       (_ (eikonal.chat:chat-append-message session :assistant "好的，我看一下这一行。"))
       (document (eikonal.chat:chat-session-document session :flat t)))
  (declare (ignore _))
  (check "聊天转录窗格打开了「底边只画整行」"
         (eikonal.editor.base::document-surface-whole-lines-p
          (make-instance 'eikonal.editor.base::chat-transcript-surface-pane)))
  (flet ((render (whole)
           "把 DOCUMENT 画进 500x160 的画布，裁在第二行顶下 3px；返回 (values 裁线 裁线以下墨点)。"
           (let* ((pattern nil)
                  (cut 0))
             (setf pattern
                   (eikonal.clim.extensions:with-output-to-drawing-stream
                       (stream :raster :pattern :width 500 :height 160)
                     (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
                            (eikonal.editor.base::*document-surface-style-stream* stream)
                            (layout (eikonal.typesetting:typeset-document
                                     document metrics :width 460
                                     :style-context
                                     #'eikonal.editor.base::document-surface-style-context
                                     :paragraph-style
                                     #'eikonal.editor.base::chat-paragraph-style)))
                       (setf cut (round (+ 4 (eikonal.typesetting:line-box-y
                                              (aref (eikonal.typesetting:layout-lines layout) 1))
                                           3)))
                       (eikonal.editor.base:paint-typeset-layout
                        layout stream :x 12 :y 4 :clip-y0 0 :clip-y1 cut
                        :whole-lines whole))))
             (let* ((arr (climi::pattern-array pattern))
                    (width (climi::pattern-width pattern))
                    (height (climi::pattern-height pattern))
                    (count 0))
               (loop for y from cut below height do
                 (loop for x from 0 below width do
                   (when (< (ldb (byte 8 16) (aref arr y x)) 160)
                     (incf count))))
               (values cut count)))))
    (multiple-value-bind (cut plain-ink) (render nil)
      (multiple-value-bind (cut2 whole-ink) (render t)
        (check "不裁整行时下沿会留下半行的墨（残线的来源）"
               (plusp plain-ink)
               (format nil "裁线 ~d 以下 ~d 个墨点" cut plain-ink))
        (check "底边只画整行：裁线以下一个墨点都没有"
               (and (= cut cut2) (zerop whole-ink))
               (format nil "裁线 ~d 以下 ~d 个墨点" cut2 whole-ink))))))

(unless (report-audit :label "聊天主题化外观")
  (uiop:quit 1))
(format t "~&@@@ CHAT-PRESENTATION-OK~%")
(finish-output)
