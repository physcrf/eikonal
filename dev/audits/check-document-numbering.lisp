;;; 审计：文档编号的单一来源（XR1 X1）。
;;;
;;;   sbcl --non-interactive --load check-document-numbering.lisp
;;;
;;; DOCUMENT-NUMBERING 在排版时派生节号/公式号，返回**原始数字**；layout 的
;;; "1 "、"(1)" 只是装饰。这里用一份独立的参考实现逐节点对账，防止 layout、
;;; TOC、引用索引以后各算一套。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defun heading-node (text level)
  (eikonal.document:make-block
   :heading (list (eikonal.document:make-text-run text))
   :attributes (list :level level)))

(defun formula-node (expression)
  (eikonal.document:make-inline-object
   (eikonal.math:make-math-formula expression)))

(defun document (&rest nodes)
  (eikonal.document:make-simple-document :nodes nodes))

;;; ---------------------------------------------------------------------------
;;; 独立参考实现：旧 layout 的两段算法（只看顶层节点）
;;; ---------------------------------------------------------------------------

(defun reference-numbering (nodes)
  "Return (values HEADINGS EQUATIONS) hash tables with decorated strings."
  (let ((headings (make-hash-table :test #'eq))
        (equations (make-hash-table :test #'eq))
        (counters (make-array 6 :initial-element 0))
        (counter 0))
    (loop for node across (coerce nodes 'vector)
          do (cond
               ((and (eq (eikonal.document:node-kind node) :block)
                     (eq (eikonal.document:node-block-kind node) :heading))
                (let ((raw (getf (eikonal.document:node-attributes node) :level)))
                  (let ((level (if (and (integerp raw) (<= 1 raw 6)) raw 1)))
                    (incf (aref counters (1- level)))
                    (loop for index from level below 6
                          do (setf (aref counters index) 0))
                    (setf (gethash node headings)
                          (format nil "~{~d~^.~} "
                                  (loop for index below level
                                        collect (max 1 (aref counters index))))))))
               ((and (eq (eikonal.document:node-kind node) :inline-object)
                     (eikonal.typesetting:typeset-display-object-p
                      (eikonal.document:node-object node)))
                (setf (gethash node equations)
                      (format nil "(~d)" (incf counter))))))
    (values headings equations)))

(defun same-table-p (actual expected)
  (and (= (hash-table-count actual) (hash-table-count expected))
       (loop for node being the hash-keys of expected using (hash-value value)
             always (equal (gethash node actual) value))))

;;; ---------------------------------------------------------------------------
;;; 1. 手工小样本
;;; ---------------------------------------------------------------------------

(defparameter *small*
  (document
   (eikonal.document:make-text-run "before")
   (heading-node "Chapter one" 1)
   (formula-node (eikonal.math:seq (eikonal.math:var "a") #\= 1))
   (heading-node "Section one one" 2)
   (eikonal.document:make-block
    :quote
    (list (formula-node (eikonal.math:seq (eikonal.math:var "nested") #\= 2))))
   (formula-node (eikonal.math:seq (eikonal.math:var "b") #\= 3))
   (heading-node "Chapter two" 1)
   (formula-node (eikonal.math:seq (eikonal.math:var "c") #\= 4))))

(let* ((numbering (eikonal.typesetting:document-numbering *small*))
       (nodes (eikonal.document:document-nodes *small*))
       (heading1 (nth 1 nodes))
       (heading2 (nth 3 nodes))
       (heading3 (nth 6 nodes))
       (formula1 (nth 2 nodes))
       (formula2 (nth 5 nodes))
       (formula3 (nth 7 nodes)))
  (check "一级标题原始编号是 1"
         (equal (gethash heading1
                         (eikonal.typesetting:document-numbering-headings numbering))
                "1"))
  (check "二级标题原始编号是 1.1"
         (equal (gethash heading2
                         (eikonal.typesetting:document-numbering-headings numbering))
                "1.1"))
  (check "第二章原始编号是 2"
         (equal (gethash heading3
                         (eikonal.typesetting:document-numbering-headings numbering))
                "2"))
  (check "display 公式原始编号是 1/2/3"
         (equal (list (gethash formula1
                               (eikonal.typesetting:document-numbering-equations numbering))
                      (gethash formula2
                               (eikonal.typesetting:document-numbering-equations numbering))
                      (gethash formula3
                               (eikonal.typesetting:document-numbering-equations numbering)))
                (list "1" "2" "3")))
  (check "块内 display 公式不编号"
         (null (gethash (eikonal.document:document-node-at-path *small* #(4 0))
                        (eikonal.typesetting:document-numbering-equations numbering))))
  (check "heading-levels 记住层级"
         (and (= (gethash heading1
                          (eikonal.typesetting:document-numbering-heading-levels numbering))
                 1)
              (= (gethash heading2
                          (eikonal.typesetting:document-numbering-heading-levels numbering))
                 2)))
  ;; 装饰 wrapper 与旧 layout 逐节点一致。
  (multiple-value-bind (ref-headings ref-equations)
      (reference-numbering nodes)
    (check "layout 节号表与参考实现逐节点一致"
           (same-table-p
            (eikonal.typesetting::%section-number-table nodes)
            ref-headings))
    (check "layout 公式号表与参考实现逐节点一致"
           (same-table-p
            (eikonal.typesetting::%equation-number-table nodes)
            ref-equations))))

;;; ---------------------------------------------------------------------------
;;; 2. 30 章样本：节号/公式号逐节点对账
;;; ---------------------------------------------------------------------------

(defparameter *book*
  (let ((nodes '()))
    (dotimes (chapter 30)
      (push (heading-node (format nil "Chapter ~d" (1+ chapter)) 1) nodes)
      (push (formula-node (eikonal.math:seq (eikonal.math:var "x")
                                            #\= (1+ chapter)))
            nodes)
      (dotimes (section 3)
        (push (heading-node (format nil "Section ~d.~d" (1+ chapter) (1+ section)) 2)
              nodes)
        (push (formula-node (eikonal.math:seq (eikonal.math:var "y")
                                              #\= (+ (* 10 chapter) section)))
              nodes)))
    (apply #'document (nreverse nodes))))

(let* ((nodes (eikonal.document:document-nodes *book*))
       (numbering (eikonal.typesetting:document-numbering *book*)))
  (multiple-value-bind (ref-headings ref-equations)
      (reference-numbering nodes)
    (check "30 章节号表逐节点一致"
           (same-table-p
            (eikonal.typesetting::%section-number-table nodes)
            ref-headings))
    (check "30 章公式号表逐节点一致"
           (same-table-p
            (eikonal.typesetting::%equation-number-table nodes)
            ref-equations)))
  (check "30 章标题编号全部是原始数字（无尾随空格）"
         (loop for node being the hash-keys
                 of (eikonal.typesetting:document-numbering-headings numbering)
               always (not (find #\Space
                                 (gethash node
                                          (eikonal.typesetting:document-numbering-headings
                                           numbering))))))
  (check "30 章公式数是 120"
         (= (length (eikonal.typesetting:document-numbering-equation-order numbering))
            120))
  (check "30 章节数是 120"
         (= (length (eikonal.typesetting:document-numbering-heading-order numbering))
            120))
  (check "最后一章的节号是 30"
         (equal (cdr (first (last (eikonal.typesetting:document-numbering-heading-order
                                   numbering))))
                "30.3"))
  ;; 公式编号顺序就是文档顺序。
  (let ((numbers (mapcar #'cdr
                         (eikonal.typesetting:document-numbering-equation-order numbering))))
    (check "公式编号 1..120 连续"
           (equal numbers (loop for index from 1 to 120
                                collect (princ-to-string index))))))

;;; ---------------------------------------------------------------------------
;;; 3. 缓存键：document-numbering 是纯函数，不落盘
;;; ---------------------------------------------------------------------------

(check "document-numbering 不写进节点属性"
       (loop for node in (coerce (eikonal.document:document-nodes *small*) 'list)
             always (null (getf (eikonal.document:node-attributes node) :number))))

(report-audit :label "文档编号检查")
