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
     (eikonal.base:document-line-column-position document line column))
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
            (eikonal.base:text-document-line-count cluffer))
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
;;; 1b. text.editing 协议（point / insert / move / delete / mark）
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "abc~%def~%"))
       (buffer (eikonal.base:make-text-buffer-from-string text))
       (point (eikonal.text.editing:point buffer)))
  (check "point 初始在 0:0"
         (and (zerop (eikonal.text.editing:cursor-line-number point))
              (zerop (eikonal.text.editing:cursor-column point)))
         "")
  (eikonal.text.editing:insert-items point "XY")
  (check "INSERT-ITEMS 走 document 事务"
         (string= (eikonal.base:buffer-text buffer)
                  (format nil "XYabc~%def~%"))
         (format nil "got=~s" (eikonal.base:buffer-text buffer)))
  (eikonal.text.editing:move-cursor-to-line point 1 1)
  (eikonal.text.editing:insert-item point #\Q)
  (check "MOVE-CURSOR-TO-LINE + INSERT-ITEM"
         (string= (eikonal.base:buffer-text buffer)
                  (format nil "XYabc~%dQef~%"))
         "")
  (eikonal.text.editing:delete-item-backward point)
  (check "DELETE-ITEM-BACKWARD"
         (string= (eikonal.base:buffer-text buffer)
                  (format nil "XYabc~%def~%"))
         "")
  (check "一次 text.editing 编辑一条撤销"
         (eikonal.document:document-undo buffer) "")
  (check "undo 撤销的是最近一次删除（Q 回来）"
         (string= (eikonal.base:buffer-text buffer)
                  (format nil "XYabc~%dQef~%"))
         "")
  (let* ((site (eikonal.text.editing:site buffer))
         (mark (eikonal.text.editing:clone-cursor point)))
    (setf (eikonal.text.editing:mark site) mark)
    (setf (eikonal.text.editing:mark-active-p site) t)
    (eikonal.text.editing:move-cursor-to-line mark 0 1)
    (check "mark 可独立移动，point 不动"
           (and (= 0 (eikonal.text.editing:cursor-line-number mark))
                (= 1 (eikonal.text.editing:cursor-column mark))
                (= 1 (eikonal.text.editing:cursor-line-number point))
                (= 1 (eikonal.text.editing:cursor-column point)))
           "")
    (check "mark 在 point 之前"
           (eikonal.text.editing:cursor-before-p mark point) "")
    (check "mark-active-p"
           (eikonal.text.editing:mark-active-p site) ""))
  (eikonal.text.editing:detach point)
  (check "detach 后未挂载"
         (not (eikonal.text.editing:cursor-attached-p point)) ""))

;;; ---------------------------------------------------------------------------
;;; 1c. 应用层共用的 position -> (行,列)
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "a~%bb~%"))
       (buffer (eikonal.base:make-text-buffer-from-string text))
       (cluffer (make-cluffer-buffer text))
       (document (eikonal.document:make-text-document text)))
  (check "document-position-line-column：text-buffer 与 cluffer 一致"
         (loop for line below 3
               always (loop for column below 3
                            always (multiple-value-bind (tl tc)
                                       (eikonal.base:document-position-line-column
                                        buffer
                                        (eikonal.base:text-document-position
                                         buffer line column))
                                     (multiple-value-bind (cl cc)
                                         (eikonal.base:document-position-line-column
                                          cluffer
                                          (eikonal.base:document-line-column-position
                                           cluffer line column))
                                       (and (= tl cl) (= tc cc))))))
         "")
  (check "document-position-line-column：tree document 也走同一个入口"
         (multiple-value-bind (line column)
             (eikonal.base:document-position-line-column
              document
              (eikonal.document:make-document-position 2 1))
           (and (= line 1) (= column 1)))
         ""))

;;; ---------------------------------------------------------------------------
;;; 1d. decorations ↔ annotations（decorations 是 truth）
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "abcdef~%ghi~%"))
       (buffer (eikonal.base:make-text-buffer-from-string text))
       (point (eikonal.text.editing:point buffer)))
  (eikonal.base:add-decoration buffer 0 1 0 4 '(:ink :red))
  (flet ((deco-span ()
           (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
             (when decoration
               (list (eikonal.base:decoration-start-line decoration)
                     (eikonal.base:decoration-start-column decoration)
                     (eikonal.base:decoration-end-line decoration)
                     (eikonal.base:decoration-end-column decoration))))))
    (check "add-decoration 后 buffer-decorations 有一条"
           (equal (deco-span) '(0 1 0 4))
           (format nil "~s" (deco-span)))
    (check "decorations 投影成 annotations"
           (let ((annotation (first (eikonal.document:document-annotations buffer))))
             (and annotation
                  (eikonal.document:position=
                   (eikonal.document:annotation-start annotation)
                   (eikonal.base:text-document-position buffer 0 1))
                  (eikonal.document:position=
                   (eikonal.document:annotation-end annotation)
                   (eikonal.base:text-document-position buffer 0 4))))
           "")
    (let ((seen (nth-value 1 (eikonal.base:consume-decoration-change buffer))))
      (check "consume-decoration-change 记录版本"
             (and seen (numberp seen)) "")
      (check "没有新变化时 consume 给 NIL"
             (null (eikonal.base:consume-decoration-change buffer seen)) ""))
    (eikonal.text.editing:insert-items point "X")
    (check "span 起点插入后 decoration 后移（新字在 span 外）"
           (equal (deco-span) '(0 2 0 5))
           (format nil "~s" (deco-span)))
    (check "编辑后 annotations 跟着 decoration 走"
           (eikonal.document:position=
            (eikonal.document:annotation-start
             (first (eikonal.document:document-annotations buffer)))
            (eikonal.base:text-document-position buffer 0 2))
           "")
    (eikonal.text.editing:move-cursor-to-line point 0 3)
    (eikonal.text.editing:delete-item-backward point)
    (check "删除后 decoration 收缩"
           (equal (deco-span) '(0 2 0 4))
           (format nil "~s" (deco-span)))
    (eikonal.document:document-undo buffer)
    (check "undo 恢复 decoration"
           (equal (deco-span) '(0 2 0 5))
           (format nil "~s" (deco-span)))
    (eikonal.document:document-undo buffer)
    (check "undo 两次回到初始 span"
           (equal (deco-span) '(0 1 0 4))
           (format nil "~s" (deco-span)))
    ;; 跨行 span 在拆行后跟着走
    (eikonal.text.editing:move-cursor-to-line point 0 3)
    (eikonal.text.editing:insert-newline point)
    (check "拆行后行内 decoration 的终点跟到拆出的下一行"
           (equal (deco-span) '(0 1 1 1))
           (format nil "~s" (deco-span)))))

(let* ((buffer (eikonal.base:make-text-buffer-from-string "abcdef")))
  (eikonal.document:document-add-annotation
   buffer
   (eikonal.document:make-annotation
    (eikonal.base:text-document-position buffer 0 0)
    (eikonal.base:text-document-position buffer 0 2)
    '(:background-ink :blue)))
  (check "document-add-annotation 落到 decorations"
         (equal (list (eikonal.base:decoration-start-column
                       (first (eikonal.base:buffer-decorations buffer)))
                      (eikonal.base:decoration-attributes
                       (first (eikonal.base:buffer-decorations buffer))))
                '(0 (:background-ink :blue)))
         "")
  (eikonal.base:clear-decorations buffer)
  (check "clear-decorations 后 annotations 为空"
         (null (eikonal.document:document-annotations buffer)) ""))

;;; ---------------------------------------------------------------------------
;;; 1e. 文本编辑原语（行注释 / item 移动）
;;; ---------------------------------------------------------------------------

(let ((buffer (eikonal.base:make-text-buffer-from-string "  abc")))
  (eikonal.text.editing:comment (eikonal.text.editing:point buffer)
                                eikonal.text.editing:line :forward
                                :comment-syntax ";; ")
  (check "comment 在行首缩进后插注释前缀"
         (string= (eikonal.base:buffer-text buffer) "  ;; abc")
         (format nil "~s" (eikonal.base:buffer-text buffer)))
  (eikonal.text.editing:uncomment (eikonal.text.editing:point buffer)
                                  eikonal.text.editing:line :forward
                                  :comment-syntax ";; ")
  (check "uncomment 去掉注释前缀"
         (string= (eikonal.base:buffer-text buffer) "  abc")
         (format nil "~s" (eikonal.base:buffer-text buffer))))

(let* ((buffer (eikonal.base:make-text-buffer-from-string (format nil "ab~%cd")))
       (cursor (eikonal.text.editing:point buffer)))
  (eikonal.text.editing:move-item-forward cursor)
  (check "move-item-forward 在行内前进一步"
         (= 1 (eikonal.text.editing:cursor-column cursor)))
  (eikonal.text.editing:move-item-forward cursor)
  (check "move-item-forward 行尾停在本行末列"
         (and (= 2 (eikonal.text.editing:cursor-column cursor))
              (= 0 (eikonal.text.editing:cursor-line-number cursor))))
  (eikonal.text.editing:move-item-forward cursor)
  (check "move-item-forward 跨到下一行行首"
         (and (= 0 (eikonal.text.editing:cursor-column cursor))
              (= 1 (eikonal.text.editing:cursor-line-number cursor)))
         (format nil "~d:~d" (eikonal.text.editing:cursor-line-number cursor)
                 (eikonal.text.editing:cursor-column cursor)))
  (eikonal.text.editing:move-item-backward cursor)
  (check "move-item-backward 回到上一行行尾"
         (and (= 2 (eikonal.text.editing:cursor-column cursor))
              (= 0 (eikonal.text.editing:cursor-line-number cursor)))))

(let* ((buffer (eikonal.base:make-text-buffer-from-string "abcdef"))
       (fragment (eikonal.base:buffer-fragment buffer 0 2 0 4)))
  (check "text-buffer 的 buffer-fragment 取到正文"
         (string= (eikonal.document:document-fragment-plain-text fragment) "cd")
         (format nil "~s" (eikonal.document:document-fragment-plain-text fragment)))
  (check "fragment 里是 text-run 节点"
         (equal (mapcar #'eikonal.document:node-kind
                        (eikonal.document:document-fragment-nodes fragment))
                '(:text))
         (format nil "~s" (eikonal.document:document-fragment-nodes fragment))))

(let* ((source (eikonal.base:make-text-buffer-from-string "hello"))
       (target (eikonal.base:make-text-buffer-from-string "abc")))
  (eikonal.base:add-decoration source 0 0 0 2 (list :ink :red :tag :frag))
  (let* ((fragment (eikonal.base:buffer-fragment source 0 0 0 5))
         (point (eikonal.text.editing:point target)))
    (eikonal.text.editing:move-cursor-to-line point 0 1)
    (multiple-value-bind (start end)
        (eikonal.base:insert-fragment target fragment)
      (check "text-buffer 的 yank 把正文插到 point"
             (string= (eikonal.base:buffer-text target) "ahellobc")
             (format nil "~s" (eikonal.base:buffer-text target)))
      (check "yank 返回插入区间"
             (equal (list start end) '((0 1) (0 6)))
             (format nil "~s" (list start end)))
      (check "yank 把 fragment 的注解变成 decoration"
             (let ((decoration (first (eikonal.base:buffer-decorations target))))
               (and decoration
                    (equal (list (eikonal.base:decoration-start-line decoration)
                                 (eikonal.base:decoration-start-column decoration)
                                 (eikonal.base:decoration-end-line decoration)
                                 (eikonal.base:decoration-end-column decoration))
                           '(0 1 0 3))))
             (format nil "~s" (eikonal.base:buffer-decorations target))))))

;;; ---------------------------------------------------------------------------
;;; 1f. 行内对象：混合节点编辑 / 对象 fragment
;;; ---------------------------------------------------------------------------

(defun mixed-doc ()
  (let ((document (eikonal.base:make-text-document-from-string "")))
    (eikonal.document:document-insert
     document (eikonal.document:make-document-position 0 0)
     (list (eikonal.document:make-text-run "ab")
           (eikonal.document:make-inline-object 42)
           (eikonal.document:make-text-run "cd")))
    document))

(let ((document (mixed-doc)))
  (eikonal.document:document-insert
   document (eikonal.base:text-document-position document 0 3)
   (list (eikonal.document:make-text-run "X")))
  (check "对象之后插入文本，对象节点还在"
         (equal (mapcar #'eikonal.document:node-kind
                        (eikonal.document:document-nodes document))
                '(:text :inline-object :text))
         (format nil "~s" (eikonal.document:document-nodes document)))
  (check "对象之后插入文本，正文是 abXcd"
         (string= (eikonal.base:text-document-line-text document 0) "abXcd")
         (format nil "~s" (eikonal.base:text-document-line-text document 0))))

(let ((document (mixed-doc)))
  (eikonal.document:document-delete
   document
   (eikonal.document:make-document-range
    (eikonal.base:text-document-position document 0 1)
    (eikonal.base:text-document-position document 0 4)))
  (check "删除区间跨过对象：对象被删、两侧文本合并"
         (and (string= (eikonal.base:text-document-line-text document 0) "ad")
              (equal (mapcar #'eikonal.document:node-kind
                             (eikonal.document:document-nodes document))
                     '(:text)))
         (format nil "~s / ~s"
                 (eikonal.base:text-document-line-text document 0)
                 (eikonal.document:document-nodes document))))

(let ((document (mixed-doc)))
  (eikonal.document:document-insert
   document (eikonal.base:text-document-position document 0 4)
   (list (eikonal.document:make-line-break)))
  (check "混合行里插入换行：对象留在第一行"
         (and (= 2 (eikonal.base:text-document-line-count document))
              (string= (eikonal.base:text-document-line-text document 0) "abc")
              (string= (eikonal.base:text-document-line-text document 1) "d")
              (some (lambda (node)
                      (eq (eikonal.document:node-kind node) :inline-object))
                    (eikonal.document:document-nodes document)))
         (format nil "~s / ~s"
                 (eikonal.base:text-document-line-text document 0)
                 (eikonal.base:text-document-line-text document 1))))

(let* ((source (mixed-doc))
       (fragment (eikonal.base:buffer-fragment source 0 0 0 4))
       (target (eikonal.base:make-text-buffer-from-string "XY")))
  (eikonal.base:insert-fragment target fragment)
  (check "带对象的 fragment 插进 text-buffer：对象节点还在"
         (some (lambda (node)
                 (eq (eikonal.document:node-kind node) :inline-object))
               (eikonal.document:document-nodes target))
         (format nil "~s" (eikonal.document:document-nodes target)))
  (check "带对象 fragment 的正文"
         (string= (eikonal.base:buffer-text target) "abcXY")
         (format nil "~s" (eikonal.base:buffer-text target))))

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
