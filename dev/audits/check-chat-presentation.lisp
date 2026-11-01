;;; 审计：主题化的聊天外观（EIKONAL-CHAT-DSH）。
;;;
;;; 验的是「主题数据 → 绘制」这条链路，不是具体像素级像素对齐：
;;;   * 用户消息按主题的 82% 宽右对齐，气泡/代码卡/表格框真的画进画布；
;;;   * 过程行带图标对象，标题/摘要不再是裸角色行；
;;;   * 代码卡/表格的复制按钮有命中区；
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

(defun render-presentation (document width height &key (presentation t))
  "把 DOCUMENT 按当前主题渲染成 pattern；返回 (values pattern layout)。"
  (let ((pattern nil)
        (layout nil))
    (setf pattern
          (eikonal.clim.extensions:with-output-to-drawing-stream
              (stream :raster :pattern :width width :height height)
            (let ((metrics (eikonal.editor.base:make-clim-metrics stream)))
              (setf layout
                    (eikonal.typesetting:typeset-document
                     document metrics :width (- width 24)
                     :paragraph-style (and presentation
                                           #'eikonal.editor.base::chat-paragraph-style)))
              (when presentation
                (eikonal.editor.base::chat-presentation-draw-user-bubbles
                 stream document layout 12 0 height)
                (eikonal.editor.base::chat-presentation-draw-code-cards
                 stream document layout 12 0 height)
                (eikonal.editor.base::chat-presentation-draw-table-frames
                 stream document layout 12 0 height))
              (eikonal.editor.base:paint-typeset-layout layout stream :x 12 :y 12)
              (when presentation
                (eikonal.editor.base::chat-presentation-draw-times
                 stream document layout 12 0 height)
                (eikonal.editor.base::chat-presentation-draw-actions
                 stream document layout 12 0 height)))))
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
