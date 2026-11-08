;;; 审计：DS1 P1 conformance——cluffer buffer 与 text-document 跑同一组操作，逐项比较。
;;;
;;;   sbcl --non-interactive --load check-document-conformance.lisp
;;;
;;; 两个 backend 的「可观察结果」必须一致：
;;;
;;;   * 节点序列（kind + text）与纯文本；
;;;   * 行数、每行文本；
;;;   * (行, 列) ↔ document position 双向换算（同一个 (行,列) 得到相同 position）；
;;;   * 插入/删除/替换（行首、行尾、行中、跨行、拆行、合行）后的上述各项；
;;;   * 一次编辑一条撤销、undo/redo 回到逐字节相同的状态；
;;;   * 注解 span 在编辑后的平移（起点的文字留在 span 外、内部增长、删除折叠）。
;;;
;;; **不在 P1 范围**（矩阵里属于 P2/P3，本审计不假装覆盖）：
;;;   * isearch / 补全（P2 才把 document cursor 接进 text backend）；
;;;   * 表格/列表/代码块的嵌套光标（tree，P3）；
;;;   * 只读 / modified / file-format / 懒布局等 buffer 语义（P3）。
;;;
;;; 100k 行只比较节点数、纯文本和抽样位置：逐节点比较两个 backend 的 20 万节点
;;; 会让审计从秒级变成分钟级，收益很低。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

;;; ---------------------------------------------------------------------------
;;; 两个 backend 的统一入口
;;; ---------------------------------------------------------------------------

(defun make-buffer (text)
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (with-input-from-string (stream text)
      (eikonal.base:fill-buffer-from-stream
       (eikonal.text.editing:point buffer) stream))
    buffer))

(defun make-pair (text)
  (list (make-buffer text)
        (eikonal.base:make-text-document-from-string text)))

(defun pos-of (document line column)
  (etypecase document
    (eikonal.base:standard-buffer
     (eikonal.base:buffer-document-position document line column))
    (eikonal.base:text-document
     (eikonal.base:text-document-position document line column))))

(defun loc-of (document position)
  (etypecase document
    (eikonal.base:standard-buffer
     (eikonal.base:document-position-buffer-location document position))
    (eikonal.base:text-document
     (eikonal.base:text-document-line-column document position))))

(defun node-shape (document)
  (mapcar (lambda (node)
            (list (eikonal.document:node-kind node)
                  (eikonal.document:node-text node)))
          (eikonal.document:document-nodes document)))

(defun plain (document)
  (eikonal.document:document-plain-text document))

(defun line-count (document)
  (etypecase document
    (eikonal.base:standard-buffer (eikonal.cluffer:line-count document))
    (eikonal.base:text-document
     (eikonal.base:text-document-line-count document))))

(defun line-text (document line)
  (etypecase document
    (eikonal.base:standard-buffer
     ;; CLUFFER 没有导出 line-text；items 是字符或行内对象（对象占一列）。
     (with-output-to-string (out)
       (loop for item across (eikonal.cluffer:items
                              (eikonal.cluffer:find-line document line))
             do (write-char (if (characterp item) item #\Space) out))))
    (eikonal.base:text-document
     (eikonal.base:text-document-line-text document line))))

(defun annotation-shape (document)
  (mapcar (lambda (annotation)
            (multiple-value-bind (start-line start-column)
                (loc-of document (eikonal.document:annotation-start annotation))
              (multiple-value-bind (end-line end-column)
                  (loc-of document (eikonal.document:annotation-end annotation))
                (list start-line start-column end-line end-column
                      (eikonal.document:annotation-attributes annotation)))))
          (eikonal.document:document-annotations document)))

(defun undo-depth (document)
  (etypecase document
    (eikonal.base:standard-buffer
     (length (eikonal.base::buffer-document-undo-stack document)))
    (eikonal.base:text-document
     (length (eikonal.document::%simple-undo-stack document)))))

(defun do-insert (document line column text)
  (eikonal.document:document-insert
   document (pos-of document line column)
   (list (eikonal.document:make-text-run text))))

(defun do-delete (document start-line start-column end-line end-column)
  (eikonal.document:document-delete
   document
   (eikonal.document:make-document-range
    (pos-of document start-line start-column)
    (pos-of document end-line end-column))))

(defun do-replace (document start-line start-column end-line end-column text)
  (eikonal.document:document-replace
   document
   (eikonal.document:make-document-range
    (pos-of document start-line start-column)
    (pos-of document end-line end-column))
   (list (eikonal.document:make-text-run text))))

(defun do-undo (document)
  (eikonal.document:document-undo document))

(defun do-redo (document)
  (eikonal.document:document-redo document))

(defun do-annotate (document start-line start-column end-line end-column)
  (eikonal.document:document-add-annotation
   document
   (eikonal.document:make-annotation
    (pos-of document start-line start-column)
    (pos-of document end-line end-column)
    '(:ink :red))))

;;; ---------------------------------------------------------------------------
;;; 比较
;;; ---------------------------------------------------------------------------

(defun check-state (label pair &optional expected-plain)
  "两个 backend 的节点形状 / 纯文本 / 行文本必须一致；给了 EXPECTED-PLAIN 时也核对。"
  (destructuring-bind (buffer document) pair
    (check (format nil "~a：节点序列一致" label)
           (equal (node-shape buffer) (node-shape document))
           (format nil "buffer=~s text=~s"
                   (node-shape buffer) (node-shape document)))
    (check (format nil "~a：纯文本一致" label)
           (string= (plain buffer) (plain document))
           (format nil "buffer=~s text=~s" (plain buffer) (plain document)))
    (when expected-plain
      (check (format nil "~a：纯文本等于预期" label)
             (string= (plain document) expected-plain)
             (format nil "got=~s want=~s" (plain document) expected-plain)))
    (let ((lines (line-count document)))
      (check (format nil "~a：行数一致" label)
             (= lines (line-count buffer))
             (format nil "buffer=~d text=~d" (line-count buffer) lines))
      (check (format nil "~a：每一行文本一致" label)
             (loop for line below lines
                   always (string= (line-text buffer line)
                                   (line-text document line)))
             "")
      ;; 位置换算：每个 (行, 列) 在两个 backend 上是同一个 position，反向也一致。
      (check (format nil "~a：(行,列) ↔ position 一致" label)
             (loop for line below lines
                   always (loop for column from 0 to (length (line-text document line))
                                always (let ((buffer-position (pos-of buffer line column))
                                             (text-position (pos-of document line column)))
                                         (and (eikonal.document:position=
                                               buffer-position text-position)
                                              (multiple-value-bind (bl bc)
                                                  (loc-of buffer text-position)
                                                (multiple-value-bind (tl tc)
                                                    (loc-of document text-position)
                                                  (and (= bl tl) (= bc tc))))))))
             ""))))

(defun check-annotation-state (label pair)
  (destructuring-bind (buffer document) pair
    (check (format nil "~a：注解 span 一致" label)
           (equal (annotation-shape buffer) (annotation-shape document))
           (format nil "buffer=~s text=~s"
                   (annotation-shape buffer) (annotation-shape document)))))

;;; ---------------------------------------------------------------------------
;;; 1. 文件形状
;;; ---------------------------------------------------------------------------

(dolist (text (list ""
                     "a"
                     (format nil "a~%")
                     (format nil "a~%b")
                     (format nil "a~%~%b")
                     (format nil "a~%~%b~%")
                     (format nil "a~c~%b~c~%" #\Return #\Return)))
  (check-state (format nil "文件形状 ~s" (substitute #\| #\Newline text))
               (make-pair text)
               text))

;;; ---------------------------------------------------------------------------
;;; 2. 编辑：插入 / 删除 / 替换 + undo/redo
;;; ---------------------------------------------------------------------------

(defun check-edit (label text operation expected)
  "对两个 backend 施加 OPERATION，比较结果与撤销/重做；EXPECTED 是期望纯文本。"
  (let ((pair (make-pair text)))
    (funcall operation (first pair))
    (funcall operation (second pair))
    (check-state label pair expected)
    (check (format nil "~a：一次编辑只多一条撤销" label)
           (= (undo-depth (first pair)) (undo-depth (second pair)))
           (format nil "buffer=~d text=~d"
                   (undo-depth (first pair)) (undo-depth (second pair))))
    (do-undo (first pair))
    (do-undo (second pair))
    (check-state (format nil "~a（撤销后）" label) pair text)
    (do-redo (first pair))
    (do-redo (second pair))
    (check-state (format nil "~a（重做后）" label) pair expected)))

(defparameter *text* (format nil "alpha~%beta~%gamma~%delta~%"))

(check-edit "行首插入" *text*
            (lambda (document) (do-insert document 0 0 "X"))
            (format nil "Xalpha~%beta~%gamma~%delta~%"))
(check-edit "行尾插入" *text*
            (lambda (document) (do-insert document 1 4 "X"))
            (format nil "alpha~%betaX~%gamma~%delta~%"))
(check-edit "行中插入" *text*
            (lambda (document) (do-insert document 2 2 "X"))
            (format nil "alpha~%beta~%gaXmma~%delta~%"))
(check-edit "末行末尾插入" *text*
            (lambda (document) (do-insert document 4 0 "X"))
            (format nil "alpha~%beta~%gamma~%delta~%X"))
(check-edit "行中插换行（拆行）" *text*
            (lambda (document) (do-insert document 1 2 (format nil "~%")))
            (format nil "alpha~%be~%ta~%gamma~%delta~%"))
(check-edit "插多行文本" *text*
            (lambda (document) (do-insert document 1 2 (format nil "~%XY~%")))
            (format nil "alpha~%be~%XY~%ta~%gamma~%delta~%"))
(check-edit "删一个字符" *text*
            (lambda (document) (do-delete document 2 1 2 2))
            (format nil "alpha~%beta~%gmma~%delta~%"))
(check-edit "删行中一段" *text*
            (lambda (document) (do-delete document 1 1 1 3))
            (format nil "alpha~%ba~%gamma~%delta~%"))
(check-edit "删整行（含换行）" *text*
            (lambda (document) (do-delete document 1 0 2 0))
            (format nil "alpha~%gamma~%delta~%"))
(check-edit "删跨行区间（合行）" *text*
            (lambda (document) (do-delete document 0 2 2 3))
            (format nil "alma~%delta~%"))
(check-edit "删到文档末尾" *text*
            (lambda (document) (do-delete document 3 2 4 0))
            (format nil "alpha~%beta~%gamma~%de"))
(check-edit "空末行插入" (format nil "a~%")
            (lambda (document) (do-insert document 1 0 "X"))
            (format nil "a~%X"))
(check-edit "删末尾换行" (format nil "a~%")
            (lambda (document) (do-delete document 0 1 1 0))
            "a")
(check-edit "空文档插入" ""
            (lambda (document) (do-insert document 0 0 "X"))
            "X")
(check-edit "整篇删除" *text*
            (lambda (document) (do-delete document 0 0 4 0))
            "")
(check-edit "行内替换" *text*
            (lambda (document) (do-replace document 1 1 1 3 "XY"))
            (format nil "alpha~%bXYa~%gamma~%delta~%"))
(check-edit "跨行替换" *text*
            (lambda (document) (do-replace document 1 1 2 3 "XY"))
            (format nil "alpha~%bXYma~%delta~%"))
(check-edit "替换成多行" *text*
            (lambda (document) (do-replace document 1 1 1 3 (format nil "X~%Y")))
            (format nil "alpha~%bX~%Ya~%gamma~%delta~%"))

;;; ---------------------------------------------------------------------------
;;; 3. 注解：插入/删除/替换后的 span
;;; ---------------------------------------------------------------------------

(defun check-annotated-edit (label text span operation)
  (let ((pair (make-pair text)))
    (destructuring-bind (start-line start-column end-line end-column) span
      (do-annotate (first pair) start-line start-column end-line end-column)
      (do-annotate (second pair) start-line start-column end-line end-column))
    (check-annotation-state (format nil "~a（编辑前）" label) pair)
    (funcall operation (first pair))
    (funcall operation (second pair))
    (check-annotation-state label pair)
    (do-undo (first pair))
    (do-undo (second pair))
    (check-annotation-state (format nil "~a（撤销后）" label) pair)))

(check-annotated-edit "注解：span 起点插入" "abcdef" '(0 1 0 4)
                      (lambda (document) (do-insert document 0 1 "X")))
(check-annotated-edit "注解：span 终点插入" "abcdef" '(0 1 0 4)
                      (lambda (document) (do-insert document 0 4 "X")))
(check-annotated-edit "注解：span 内部插入" "abcdef" '(0 1 0 4)
                      (lambda (document) (do-insert document 0 2 "X")))
(check-annotated-edit "注解：span 内部删除" "abcdef" '(0 1 0 4)
                      (lambda (document) (do-delete document 0 2 0 3)))
(check-annotated-edit "注解：删掉整个 span" "abcdef" '(0 1 0 4)
                      (lambda (document) (do-delete document 0 1 0 4)))
(check-annotated-edit "注解：替换 span 内部" "abcdef" '(0 1 0 4)
                      (lambda (document) (do-replace document 0 2 0 3 "XY")))
(check-annotated-edit "注解：跨行 span 拆行"
                      (format nil "aaa~%bbb~%ccc~%") '(1 1 2 2)
                      (lambda (document) (do-insert document 1 1 (format nil "~%"))))

;;; ---------------------------------------------------------------------------
;;; 4. 100k 行：规模只比节点数/纯文本/抽样位置
;;; ---------------------------------------------------------------------------

(let* ((count 100000)
       (text (with-output-to-string (out)
               (loop for index below count
                     do (format out "line ~d with some words for the benchmark~%"
                                index))))
       (pair (make-pair text)))
  (destructuring-bind (buffer document) pair
    (check "100k 行：节点数一致"
           (= (eikonal.document:document-node-count buffer)
              (eikonal.document:document-node-count document))
           (format nil "buffer=~d text=~d"
                   (eikonal.document:document-node-count buffer)
                   (eikonal.document:document-node-count document)))
    (check "100k 行：纯文本一致"
           (string= (plain buffer) (plain document))
           "")
    (check "100k 行：抽样位置一致"
           (loop for line in (list 0 1 (floor count 2) (1- count))
                 always (loop for column in (list 0 1 20 40)
                              always (eikonal.document:position=
                                      (pos-of buffer line column)
                                      (pos-of document line column))))
           "")
    (do-insert buffer (floor count 2) 5 "X")
    (do-insert document (floor count 2) 5 "X")
    (check "100k 行：中间插入后纯文本仍一致"
           (string= (plain buffer) (plain document))
           "")
    (do-undo buffer)
    (do-undo document)
    (check "100k 行：撤销后回到原文"
           (and (string= (plain document) text)
                (string= (plain buffer) text))
           "")))

;;; ---------------------------------------------------------------------------
;;; 5. 事务边界：一次编辑一条撤销；undo/redo 深度
;;; ---------------------------------------------------------------------------

(let ((pair (make-pair (format nil "one~%two~%"))))
  (do-insert (first pair) 1 1 "X")
  (do-insert (second pair) 1 1 "X")
  (check "一次插入 = 一条撤销（buffer）" (= 1 (undo-depth (first pair)))
         (format nil "~d" (undo-depth (first pair))))
  (check "一次插入 = 一条撤销（text-document）" (= 1 (undo-depth (second pair)))
         (format nil "~d" (undo-depth (second pair))))
  (do-undo (first pair))
  (do-undo (second pair))
  (check "撤销后 redo 可用"
         (and (eikonal.document:document-redoable-p (first pair))
              (eikonal.document:document-redoable-p (second pair)))
         ""))

(unless (report-audit :label "document conformance（cluffer ↔ text-document）")
  (sb-ext:exit :code 1))
(format t "~&@@@ CONFORMANCE-OK~%")
(finish-output)
