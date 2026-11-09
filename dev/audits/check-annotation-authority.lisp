;;; 审计：annotation 是内容属性的唯一权威（目标 A / P2）。
;;;
;;;   sbcl --non-interactive --load check-annotation-authority.lisp
;;;
;;; buffer 后端的 decorations 是 annotation 的**存储实现**，不是第二份真相：
;;;   * decoration 投影成 annotation，属性原样；
;;;   * 投影出的 text-run 节点不重复存属性（属性只在 annotation 里）；
;;;   * document-add-annotation 写回 decoration，clear 同时清掉；
;;;   * simple-document 加 annotation 不改节点 attrs。
;;;
;;; Markdown 的行级 decoration 是**从文本派生的 view cache**（清空后可重建），
;;; 不在本审计里加载包；它不构成第二份用户内容。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

(defun make-buffer (&optional (text "abc\ndef"))
  (let ((buffer (eikonal.base:make-text-buffer-from-string "")))
    (with-input-from-string (stream text)
      (eikonal.base:fill-buffer-from-stream
       (eikonal.text.editing:point buffer) stream))
    buffer))

(defun pos (buffer line column)
  (eikonal.base:document-line-column-position buffer line column))

;;; ---------------------------------------------------------------------------
;;; buffer：decoration 是 annotation 的存储
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer))
       (attributes '(:text-style (:bold t) :ink :red)))
  (eikonal.base:add-decoration buffer 0 0 1 2 attributes)
  (let ((annotations (eikonal.document:document-annotations buffer)))
    (check "decoration 投影成一条 annotation"
           (= (length annotations) 1))
    (check "annotation 属性原样"
           (equal (eikonal.document:annotation-attributes (first annotations))
                  attributes))
    (check "annotation 起点换算正确"
           (eikonal.document:position= (eikonal.document:annotation-start
                                        (first annotations))
                                       (pos buffer 0 0)))
    (check "annotation 终点换算正确"
           (eikonal.document:position= (eikonal.document:annotation-end
                                        (first annotations))
                                       (pos buffer 1 2)))))

(let ((buffer (make-buffer)))
  (eikonal.base:add-decoration buffer 0 0 0 3 '(:ink :red))
  (check "投影出的 text-run 不重复存属性"
         (every (lambda (node)
                  (null (eikonal.document:node-attributes node)))
                (eikonal.document:document-nodes buffer))))

(let ((buffer (make-buffer)))
  (eikonal.document:document-add-annotation
   buffer
   (eikonal.document:make-annotation (pos buffer 0 0) (pos buffer 0 2)
                                     '(:ink :blue)))
  (check "document-add-annotation 写进 decoration"
         (= (length (eikonal.base:buffer-decorations buffer)) 1))
  (check "写进去的 annotation 能读回"
         (equal (eikonal.document:annotation-attributes
                 (first (eikonal.document:document-annotations buffer)))
                '(:ink :blue)))
  (eikonal.document:document-clear-annotations buffer)
  (check "clear-annotations 同时清 decoration"
         (and (null (eikonal.base:buffer-decorations buffer))
              (null (eikonal.document:document-annotations buffer)))))

;;; ---------------------------------------------------------------------------
;;; simple-document：annotation 与节点 attrs 不互相写
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:document-from-elements
                  (list "ab" :line "cd")))
       (before (mapcar #'eikonal.document:node-attributes
                       (eikonal.document:document-nodes document))))
  (eikonal.document:document-add-annotation
   document
   (eikonal.document:make-annotation
    (eikonal.document:make-document-position 0 0)
    (eikonal.document:make-document-position 1 1)
    '(:text-style (:italic t))))
  (check "simple-document 加 annotation 不改节点 attrs"
         (equal before
                (mapcar #'eikonal.document:node-attributes
                        (eikonal.document:document-nodes document))))
  (check "simple-document 的 annotation 独立存在"
         (= (length (eikonal.document:document-annotations document)) 1)))

;;; ---------------------------------------------------------------------------
;;; annotation-only 事务也要能撤销/重做（没有节点编辑，只有属性变化）
;;; ---------------------------------------------------------------------------

(let ((document (eikonal.document:document-from-elements (list "ab"))))
  (eikonal.document:call-with-document-transaction
   document
   (lambda ()
     (eikonal.document:document-add-annotation
      document
      (eikonal.document:make-annotation
       (eikonal.document:make-document-position 0 0)
       (eikonal.document:document-end-position document)
       '(:text-style (:bold t))))))
  (check "annotation-only 事务有撤销条目"
         (eikonal.document:document-undoable-p document))
  (check "撤销清掉 annotation"
         (and (eikonal.document:document-undo document)
              (null (eikonal.document:document-annotations document))))
  (check "重做恢复 annotation"
         (and (eikonal.document:document-redo document)
              (= (length (eikonal.document:document-annotations document)) 1))))

(unless (report-audit :label "annotation 权威检查")
  (sb-ext:exit :code 1))
(format t "~&@@@ ANNOTATION-AUTHORITY-OK~%")
(finish-output)
