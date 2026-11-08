;;; 审计：DS1 P3 第一步——TEXT-BUFFER（正文存 text-document 的 buffer）。
;;;
;;;   sbcl --non-interactive --load check-text-buffer.lisp
;;;
;;; 验的是「document 作为存储」时 buffer 层的语义，不碰界面：
;;;
;;;   * 建/填/写：从字符串建、FILL-TEXT-BUFFER-FROM-STREAM 整体替换、
;;;     BUFFER-TEXT / WRITE-BUFFER-TO-STREAM 与 Cluffer buffer 逐字节一致；
;;;   * 改动标记：NOTE-BUFFER-SAVED 后 MODIFIED=NIL，编辑后又变 T；
;;;   * session：make-buffer-document-session（:BUFFER backend）走 session-edit
;;;     插入、session-undo/redo，文本与 cluffer 路径一致；
;;;   * 只读：buffer-read-only-p 让 session-edit 在开事务前拒绝；
;;;   * 元数据：file-format / lazy-layout / properties 在 buffer 上可用；
;;;   * 文档形式：DOCUMENT-OF-BUFFER 与 Cluffer backend 的规范形式相同；
;;;   * 纯文本写出遇到对象节点会报错（不静默丢内容）；
;;;   * 100k 行：建、中间编辑、写回文本仍逐字节一致。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

(defun make-cluffer-buffer (text)
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (with-input-from-string (stream text)
      (eikonal.base:fill-buffer-from-stream
       (eikonal.text.editing:point buffer) stream))
    buffer))

(defun written-text (buffer)
  (let ((stream (make-string-output-stream)))
    (eikonal.base:write-buffer-to-stream buffer stream)
    (get-output-stream-string stream)))

(defun line-column-position (document line column)
  (etypecase document
    (eikonal.base:standard-buffer
     (eikonal.base:buffer-document-position document line column))
    (eikonal.base:text-document
     (eikonal.base:text-document-position document line column))))

(defun empty-range (document line column)
  (let ((position (line-column-position document line column)))
    (eikonal.document:make-document-range position position)))

(defun insert-text! (session document line column text)
  (eikonal.base:session-edit
   session :insert-text
   :range (empty-range document line column)
   :nodes (list (eikonal.document:make-text-run text))))

;;; ---------------------------------------------------------------------------
;;; 1. 建 / 填 / 写
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "alpha~%beta~%"))
       (buffer (eikonal.base:make-text-buffer-from-string text))
       (cluffer (make-cluffer-buffer text)))
  (check "plain text 与输入一致"
         (string= (eikonal.document:document-plain-text buffer) text) "")
  (check "BUFFER-TEXT 与 Cluffer 逐字节一致"
         (string= (eikonal.base:buffer-text buffer)
                  (eikonal.base:buffer-text cluffer))
         "")
  (check "WRITE-BUFFER-TO-STREAM 与输入一致"
         (string= (written-text buffer) text) "")
  (check "行数一致"
         (= (eikonal.base:text-document-line-count buffer)
            (eikonal.cluffer:line-count cluffer))
         "")
  (check "文档形式与 Cluffer backend 一致"
         (equal (eikonal.base:document-form (eikonal.base:document-of-buffer buffer))
                (eikonal.base:document-form (eikonal.base:document-of-buffer cluffer)))
         "")
  (check "从没落过盘的缓冲区算 modified"
         (eikonal.base:buffer-modified-p buffer) ""))

(let ((buffer (eikonal.base:make-empty-text-buffer)))
  (with-input-from-string (stream (format nil "one~%two~%three"))
    (eikonal.base:fill-text-buffer-from-stream buffer stream))
  (check "FILL-TEXT-BUFFER-FROM-STREAM 填入"
         (string= (eikonal.base:buffer-text buffer)
                  (format nil "one~%two~%three"))
         "")
  (with-input-from-string (stream "replaced")
    (eikonal.base:fill-text-buffer-from-stream buffer stream))
  (check "FILL-TEXT-BUFFER-FROM-STREAM 是整体替换"
         (string= (eikonal.base:buffer-text buffer) "replaced")
         "")
  (check "填入后撤销历史清空"
         (not (eikonal.document:document-undoable-p buffer)) ""))

(let ((buffer (eikonal.base:make-text-buffer-from-string "x")))
  (with-input-from-string (stream "from stream")
    (check "TEXT-BUFFER-FROM-STREAM"
           (string= (eikonal.base:buffer-text
                     (eikonal.base:text-buffer-from-stream stream))
                    "from stream")
           "")))

;;; ---------------------------------------------------------------------------
;;; 2. 改动标记
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-text-buffer-from-string "abc"))
       (session (eikonal.base:make-buffer-document-session buffer)))
  (eikonal.base:note-buffer-saved buffer)
  (check "NOTE-BUFFER-SAVED 后 modified=NIL"
         (not (eikonal.base:buffer-modified-p buffer)) "")
  (insert-text! session buffer 0 0 "X")
  (check "编辑后 modified=T"
         (eikonal.base:buffer-modified-p buffer) "")
  (eikonal.base:note-buffer-saved buffer)
  (check "再次 NOTE-BUFFER-SAVED 后 modified=NIL"
         (not (eikonal.base:buffer-modified-p buffer)) ""))

;;; ---------------------------------------------------------------------------
;;; 3. session 编辑 / undo / redo
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "alpha~%beta~%"))
       (buffer (eikonal.base:make-text-buffer-from-string text))
       (cluffer (make-cluffer-buffer text))
       (session (eikonal.base:make-buffer-document-session buffer))
       (cluffer-session (eikonal.base:make-buffer-document-session cluffer)))
  (insert-text! session buffer 1 2 "XY")
  (insert-text! cluffer-session cluffer 1 2 "XY")
  (check "session 行中插入后文本一致"
         (string= (eikonal.base:buffer-text buffer)
                  (eikonal.base:buffer-text cluffer))
         (format nil "text=~s cluffer=~s"
                 (eikonal.base:buffer-text buffer)
                 (eikonal.base:buffer-text cluffer)))
  (check "session 插入后 modified=T"
         (eikonal.base:buffer-modified-p buffer) "")
  (check "session-undo 生效" (eikonal.base:session-undo session) "")
  (eikonal.base:session-undo cluffer-session)
  (check "undo 后文本一致"
         (string= (eikonal.base:buffer-text buffer) text)
         "")
  (check "session-redo 生效" (eikonal.base:session-redo session) "")
  (eikonal.base:session-redo cluffer-session)
  (check "redo 后文本一致"
         (string= (eikonal.base:buffer-text buffer)
                  (eikonal.base:buffer-text cluffer))
         "")
  (eikonal.base:session-undo session)
  (eikonal.base:session-undo cluffer-session))

;;; ---------------------------------------------------------------------------
;;; 4. 只读
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-text-buffer-from-string "abc")))
  (setf (eikonal.base:buffer-read-only-p buffer) t)
  (let ((session (eikonal.base:make-buffer-document-session buffer)))
    (check "只读缓冲区 → session 只读"
           (eikonal.base:session-read-only-p session) "")
    (check "只读 session-edit 被拒绝"
           (handler-case
               (progn (insert-text! session buffer 0 0 "X") nil)
             (eikonal.base:document-operation-not-allowed () t))
           ""))
  (check "拒绝后文本不变"
         (string= (eikonal.base:buffer-text buffer) "abc") ""))

;;; ---------------------------------------------------------------------------
;;; 5. 元数据
;;; ---------------------------------------------------------------------------

(let ((buffer (eikonal.base:make-text-buffer-from-string "abc")))
  (setf (eikonal.base:buffer-file-format buffer) :text
        (eikonal.base:buffer-lazy-layout-p buffer) t)
  (setf (eikonal.base:buffer-local-value buffer :probe) 42)
  (check "file-format"
         (eq (eikonal.base:buffer-file-format buffer) :text) "")
  (check "lazy-layout"
         (eikonal.base:buffer-lazy-layout-p buffer) "")
  (check "properties"
         (= 42 (eikonal.base:buffer-local-value buffer :probe)) "")
  (check "buffer-mode 默认 NIL" (null (eikonal.base:buffer-mode buffer)) ""))

;;; ---------------------------------------------------------------------------
;;; 6. 对象节点：纯文本写出必须报错
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-text-buffer-from-string
                (format nil "a~%~%")))
       (object (eikonal.document:make-inline-object :object))
       (position (eikonal.base:text-document-position buffer 0 0)))
  (eikonal.document:document-insert buffer position (list object))
  (check "带对象的文档写出纯文本报错"
         (handler-case
             (progn (written-text buffer) nil)
           (error () t))
         "")
  (check "BUFFER-TEXT 对对象给退化纯文本（不报错）"
         (stringp (eikonal.base:buffer-text buffer)) ""))

;;; ---------------------------------------------------------------------------
;;; 7. 100k 行
;;; ---------------------------------------------------------------------------

(let* ((count 100000)
       (text (with-output-to-string (out)
               (loop for index below count
                     do (format out "line ~d with some words for the benchmark~%"
                                index))))
       (buffer (eikonal.base:make-text-buffer-from-string text))
       (session (eikonal.base:make-buffer-document-session buffer)))
  (check "100k 行：行数（尾换行多一个空行）"
         (= (1+ count) (eikonal.base:text-document-line-count buffer)) "")
  (insert-text! session buffer (floor count 2) 5 "X")
  (let* ((mid (floor count 2))
         (offset (loop for index below mid
                       sum (1+ (length (format nil
                                               "line ~d with some words for the benchmark"
                                               index))))))
    (check "100k 行：中间插入后写出逐字节正确"
           (string= (written-text buffer)
                    (concatenate 'string
                                 (subseq text 0 (+ offset 5))
                                 "X"
                                 (subseq text (+ offset 5))))
           ""))
  (check "100k 行：插入后长度 +1"
         (= (1+ (length text)) (length (written-text buffer))) "")
  (eikonal.base:session-undo session)
  (check "100k 行：撤销后回到原文"
         (string= (eikonal.base:buffer-text buffer) text) ""))

(unless (report-audit :label "text-buffer（document 存储的 buffer）")
  (sb-ext:exit :code 1))
(format t "~&@@@ TEXT-BUFFER-OK~%")
(finish-output)
