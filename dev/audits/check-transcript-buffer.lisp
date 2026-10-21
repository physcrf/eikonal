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

(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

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
  (let ((view (eikonal.editor.base::make-view-for-buffer buffer)))
    (eikonal.base:update-view view)
    (let ((analyzer (eikonal.base:analyzer view)))
      (check "analyzer 行数与缓冲区一致"
             (= (eikonal.syntax.fundamental::analyzer-line-count analyzer)
                (eikonal.cluffer:line-count buffer)))
      (check "analyzer 第一行内容正确"
             (string= (coerce (eikonal.syntax.fundamental:contents
                               (car (last (eikonal.syntax.fundamental:prefix analyzer))))
                              'string)
                      "B line 0")))))

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (text "one\ntwo\nthree\n"))
  (eikonal.editor.base::replace-buffer-text buffer text)
  (eikonal.editor.base::replace-buffer-tail buffer 4 "TWO\nthree\n")
  (check "尾部替换：文本正确"
         (string= (eikonal.base:buffer-text buffer) "one\nTWO\nthree\n")
         (format nil "~s" (eikonal.base:buffer-text buffer))))

(let* ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.editor.base::replace-buffer-text buffer (make-text "X" 5))
  (eikonal.editor.base::clear-buffer-text buffer)
  (check "清空后仍有一行" (= (eikonal.cluffer:line-count buffer) 1))
  (check "清空后文本为空" (string= (eikonal.base:buffer-text buffer) ""))
  (check "清空后项数为 0" (zerop (eikonal.cluffer:item-count buffer))))

(format t "~&@@@ ~d 项，失败 ~d 项~%" *checks* *failures*)
(format t "~&@@@ ~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
