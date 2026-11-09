;;; 审计：聊天 transcript 缓冲区的批量替换、尾部替换与 analyzer 一致性。
;;;
;;;   sbcl --non-interactive --load check-transcript-buffer.lisp
;;;
;;; 这些路径原来按字符 EDIT:PERFORM 删除（2 万行要几秒），并且直接改 cluffer 不会推进
;;; 行时间戳；这里钉住「替换后文本正确」「行数/项数正确」「analyzer 会按 generation 重建」。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))
(defun make-text (marker count)
  (with-output-to-string (out)
    (dotimes (i count)
      (format out "~a line ~d~%" marker i))))

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (a (make-text "A" 4))
       (b (make-text "B" 7)))
  (eikonal.editor.base::replace-buffer-text buffer a :record-undo-p nil)
  (check "第一次替换：文本正确" (string= (eikonal.base:buffer-text buffer) a))
  (check "第一次替换：4 行文本 + 末尾空行" (= (eikonal.cluffer:line-count buffer) 5)
         (format nil "~d" (eikonal.cluffer:line-count buffer)))
  (let ((generation (eikonal.base:buffer-change-generation buffer)))
    (eikonal.editor.base::replace-buffer-text buffer b :record-undo-p nil)
    (check "第二次替换：文本正确" (string= (eikonal.base:buffer-text buffer) b))
    (check "第二次替换：7 行文本 + 末尾空行" (= (eikonal.cluffer:line-count buffer) 8))
    (check "第二次替换：generation 前进"
           (> (eikonal.base:buffer-change-generation buffer) generation)))
  (check "替换后 point 在末尾"
         (eikonal.cluffer:end-of-buffer-p (eikonal.text.editing:point buffer)))
  ;; T8d-2：行缓存渲染器已删除，这一段改成直接验缓冲区本身的行数与内容。
  (check "缓冲区行数与文本一致"
         (= (eikonal.cluffer:line-count buffer) 8))
  (check "第一行内容正确"
         (string= (coerce (eikonal.cluffer:items
                           (eikonal.cluffer:find-line buffer 0))
                          'string)
                  "B line 0")))

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (text "one\ntwo\nthree\n"))
  (eikonal.editor.base::replace-buffer-text buffer text)
  (eikonal.editor.base::replace-buffer-tail buffer 4 "TWO\nthree\n")
  (check "尾部替换：文本正确"
         (string= (eikonal.base:buffer-text buffer) "one\nTWO\nthree\n")
         (format nil "~s" (eikonal.base:buffer-text buffer))))

(let* ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.editor.base::replace-buffer-text buffer (make-text "X" 5))
  (eikonal.base:clear-buffer-text buffer)
  (check "清空后仍有一行" (= (eikonal.cluffer:line-count buffer) 1))
  (check "清空后文本为空" (string= (eikonal.base:buffer-text buffer) ""))
  (check "清空后项数为 0" (zerop (eikonal.cluffer:item-count buffer))))

;;; ---------------------------------------------------------------------------
;;; document 存储的 transcript 缓冲区（DS1 P3：make-new-buffer 现在是 text-buffer）
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-text-buffer-from-string ""))
       (a (make-text "A" 4))
       (b (make-text "B" 7)))
  (eikonal.editor.base::replace-buffer-text buffer a :record-undo-p nil)
  (check "text-buffer 替换：文本正确"
         (string= (eikonal.base:buffer-text buffer) a)
         (format nil "~s" (eikonal.base:buffer-text buffer)))
  (check "text-buffer 替换：行数正确"
         (= (eikonal.base:text-document-line-count buffer) 5)
         (format nil "~d" (eikonal.base:text-document-line-count buffer)))
  (check "text-buffer 替换：point 在末尾"
         (eikonal.text.editing:cursor-at-end-of-buffer-p
          (eikonal.text.editing:point buffer)))
  (check "text-buffer 派生刷新不记撤销"
         (null (eikonal.document:document-undoable-p buffer)))
  (eikonal.editor.base::replace-buffer-text buffer b :record-undo-p nil)
  (check "text-buffer 第二次替换：文本正确"
         (string= (eikonal.base:buffer-text buffer) b))
  (check "text-buffer 第二次替换：行数正确"
         (= (eikonal.base:text-document-line-count buffer) 8))
  (eikonal.base:clear-buffer-text buffer)
  (check "text-buffer 清空后仍有一行"
         (= (eikonal.base:text-document-line-count buffer) 1))
  (check "text-buffer 清空后文本为空"
         (string= (eikonal.base:buffer-text buffer) "")))

(let* ((buffer (eikonal.base:make-text-buffer-from-string ""))
       (text "one\ntwo\nthree\n"))
  (eikonal.editor.base::replace-buffer-text buffer text)
  (eikonal.editor.base::replace-buffer-tail buffer 4 "TWO\nthree\n")
  (check "text-buffer 尾部替换：文本正确"
         (string= (eikonal.base:buffer-text buffer) "one\nTWO\nthree\n")
         (format nil "~s" (eikonal.base:buffer-text buffer))))

(format t "~&@@@ ~d 项，失败 ~d 项~%" *checks* *failures*)
(format t "~&@@@ ~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
