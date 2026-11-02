;;; 审计：主题化的聊天外观（EIKONAL-CHAT-DSH）。
;;;
;;; 验的是「主题数据 → 绘制」这条链路，不是具体像素级像素对齐：
;;;   * 用户消息按主题的 82% 宽右对齐，气泡/代码卡/表格框真的画进画布；
;;;   * 过程行带图标对象，标题/摘要不再是裸角色行；
;;;   * 代码卡/表格的复制按钮有命中区；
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
                (eikonal.editor.base:paint-typeset-layout layout stream :x 12 :y draw-y)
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
  (multiple-value-bind (pattern layout)
      (render-presentation document 760 760)
    (check "用户气泡底色出现"
           (plusp (count-color pattern 237 244 255))
           (format nil "~d" (count-color pattern 237 244 255)))
    (check "代码卡标题底色出现"
           (> (count-color pattern 235 235 235) 1000)
           (format nil "~d" (count-color pattern 235 235 235)))
    (check "表格边框色出现"
           (plusp (count-color pattern 199 199 199))
           (format nil "~d" (count-color pattern 199 199 199)))
    ;; 用户消息的行盒应该被推到右边（组内统一右对齐），不是从 x=0 起。
    (let ((user-line (find :user (coerce (eikonal.typesetting:layout-lines layout)
                                         'list)
                           :key (lambda (line) (line-role document line)))))
      (check "用户消息行右对齐"
             (and user-line
                  (> (eikonal.typesetting:box-x user-line) 0))
             (and user-line (format nil "x=~a" (eikonal.typesetting:box-x user-line)))))))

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
                          (find-if (lambda (box)
                                     (and (eikonal.typesetting:text-box-p box)
                                          (search "defun" (eikonal.typesetting:text-box-string box))))
                                   (eikonal.typesetting:line-box-boxes code)))))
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
                           (lambda (line) (line-attribute document line :table-row))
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

;;; ---------------------------------------------------------------------------
;;; 2. 代码卡/表格的复制命中区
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
                         (eikonal.chat:chat-presentation-value :code-card)))
           (table-region (eikonal.editor.base::chat-presentation-table-action-region
                          stream document
                          (first (eikonal.editor.base::chat-presentation-table-groups
                                  document layout))
                          12 0 760
                          (eikonal.chat:chat-presentation-value :table))))
      (check "代码卡有复制命中区"
             (and code-region (stringp (getf code-region :copy))
                  (plusp (length (getf code-region :copy)))))
      (check "代码卡复制内容含 defun"
             (and code-region (search "defun" (getf code-region :copy))))
      (check "表格有复制命中区"
             (and table-region (stringp (getf table-region :copy))
                  (plusp (length (getf table-region :copy))))))))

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

(unless (report-audit :label "聊天主题化外观")
  (uiop:quit 1))
(format t "~&@@@ CHAT-PRESENTATION-OK~%")
(finish-output)
