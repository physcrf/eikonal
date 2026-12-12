;;; DOCUMENT-UNIT-MOTION：句 / 段 / 整缓冲区单位的光标移动（document cursor）。
;;;
;;; text.editing 的 prose 单位原先只对 Cluffer cursor 有方法（后端已删）；这里用整篇纯文本上的
;;; 简单扫描补同一组语义，M-e/M-a/M-d/M-BS/C-up/C-down 与删句删段共用。
;;; 段落：空行分界；句子：`. ! ?`（含中文标点）后接空白或末尾，跳过收尾引号/括号。
;;; 这是「够用」的边界，不是自然语言分句器；中文分词仍由 WB1 provider 负责。
(cl:in-package #:eikonal.editor.surface)

(defun %sentence-end-after (text index)
  "从 INDEX 起第一个句子结束标点之后的位置（跳过收尾引号/括号）；没有给 NIL。"
  (let ((length (length text))
        (terminators '(#\. #\! #\? #\。 #\！ #\？))
        (closers '(#\" #\' #\) #\] #\} #\） #\】 #\」 #\』)))
    (loop for i from index below length
          when (member (char text i) terminators)
            do (let ((j (1+ i)))
                 (loop while (and (< j length)
                                  (member (char text j) closers))
                       do (incf j))
                 (return j)))))

(defun %sentence-forward-offset (text offset)
  (or (%sentence-end-after text offset)
      (length text)))

(defun %sentence-backward-offset (text offset)
  "上一个句子的开头：找 OFFSET 之前最后一个句末标点，再跳过其后的空白。"
  (let ((length (length text))
        (terminators '(#\. #\! #\? #\。 #\！ #\？))
        (best nil))
    (loop for i below (min offset length)
          when (member (char text i) terminators)
            do (setf best i))
    (if (null best)
        0
        (let ((target (1+ best)))
          (loop while (and (< target (min offset length))
                           (member (char text target)
                                   '(#\Space #\Tab #\Newline #\Return)))
                do (incf target))
          target))))

(defun %paragraph-forward-offset (text offset)
  "当前/下一个段落的末尾（空行之前）；没有下一段就给末尾。"
  (let* ((length (length text))
         (start (max 0 (min offset length))))
    ;; 已经在段间空白里：先跳到下一段正文。
    (loop while (and (< start length)
                     (member (char text start)
                             '(#\Space #\Tab #\Newline #\Return)))
          do (incf start))
    (let ((boundary (search (format nil "~%~%") text :start2 start)))
      (or boundary length))))

(defun %paragraph-backward-offset (text offset)
  "当前段落的开头；没有上一段就给 0。"
  (let ((end (max 0 (min offset (length text)))))
    ;; 跳过光标前的空白，让「在空行上 C-up」落到上一段。
    (loop while (and (plusp end)
                     (member (char text (1- end))
                             '(#\Space #\Tab #\Newline #\Return)))
          do (decf end))
    (let ((boundary (search (format nil "~%~%") text
                            :end2 end :from-end t)))
      (if boundary
          (let ((start (+ boundary 2)))
            (loop while (and (< start end)
                             (member (char text start)
                                     '(#\Space #\Tab #\Newline #\Return)))
                  do (incf start))
            start)
          0))))

(defun %document-unit-move (cursor unit direction)
  (let* ((buffer (edit:cursor-buffer cursor))
         (text (base:buffer-text buffer))
         (offset (eikonal.editor.surface:%buffer-point-offset buffer))
         (forward-p (eq direction :forward))
         (target (cond
                   ((typep unit 'edit:sentence)
                    (if forward-p
                        (%sentence-forward-offset text offset)
                        (%sentence-backward-offset text offset)))
                   ((typep unit 'edit:paragraph)
                    (if forward-p
                        (%paragraph-forward-offset text offset)
                        (%paragraph-backward-offset text offset)))
                   (t (if forward-p (length text) 0)))))
    (multiple-value-bind (line column) (eikonal.editor.surface:%buffer-offset-position buffer target)
      (edit:move-cursor-to-line cursor line column))))

(defmethod edit:move ((cursor base::document-cursor)
                     (unit edit:sentence) (direction t))
  (%document-unit-move cursor unit direction))

(defmethod edit:move ((cursor base::document-cursor)
                     (unit edit:paragraph) (direction t))
  (%document-unit-move cursor unit direction))

(defmethod edit:move ((cursor base::document-cursor)
                     (unit edit:buffer) (direction t))
  (%document-unit-move cursor unit direction))

(defmethod edit:move ((cursor base::document-cursor)
                     (unit edit:semi-buffer) (direction t))
  (%document-unit-move cursor unit direction))

;;; ---------------------------------------------------------------------------
;;; point 投影写入（CM2.1）
;;; ---------------------------------------------------------------------------
;;;
;;; 位置真相是 session 的 `VIEW-STATE-CARET`，buffer 的 `EDIT:POINT` 只是投影。
;;; 命令要把点放到某行某列时走这里：BUFFER 正显示在 document surface 上就写
;;; session caret（point 由 session 同步），否则才写 point。直接写 point 的
;;; 回退只发生在后台 buffer / line view，不是第二份投影。

(defun %buffer-shown-in-surface-p (buffer)
  "BUFFER 是否显示在当前焦点的 document surface 上；是则返回该 pane。"
  (let ((pane (with-noted-errors ()
                (eikonal.editor.surface:document-surface-current-pane))))
    (and pane
         (typep pane 'eikonal.editor.surface:document-surface-pane)
         (eq (buffer-of-pane pane) buffer)
         pane)))

(defun goto-buffer-line-column (buffer line column)
  "Set BUFFER's point to LINE/COLUMN, through the session caret when it is shown.

Returns (values line column)."
  (let* ((pane (%buffer-shown-in-surface-p buffer))
         (session (and pane
                       (eikonal.editor.surface:document-surface-session pane))))
    (if session
        (eikonal.base:session-set-caret
         session (document-line-column-position buffer line column))
        ;; CM2-ALLOW: BUFFER 没有显示中的 surface（后台/line view 回退），只有 point 投影。
        (edit:move-cursor-to-line (edit:point buffer) line column))
    (values line column)))
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
