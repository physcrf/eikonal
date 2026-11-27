;;; 审计：引用索引（XR1 X1）。
;;;
;;;   sbcl --non-interactive --load check-cross-reference-index.lisp
;;;
;;; 一次树遍历产出：label→目标、identity→目标、顺序条目、重复 label、未加载
;;; include。编号来自 DOCUMENT-NUMBERING；索引不把编号写进文档。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defun text (string)
  (eikonal.document:make-text-run string))

(defun heading (string level &key label)
  (eikonal.document:make-block
   :heading (list (text string))
   :attributes (append (list :level level)
                       (and label (list :label label)))))

(defun labelled-block (kind label &key caption)
  (eikonal.document:make-block
   kind (list (text (or caption label)))
   :attributes (append (and label (list :label label))
                       (and caption (list :caption caption)))))

(defun formula (expression &key label)
  (eikonal.document:make-inline-object
   (eikonal.math:make-math-formula expression :label label)))

(defun nested-block (&rest children)
  (eikonal.document:make-block :quote children))

(defun document (&rest nodes)
  (eikonal.document:make-simple-document :nodes nodes))

;;; ---------------------------------------------------------------------------
;;; 1. 小样本：kind/号/label/路径
;;; ---------------------------------------------------------------------------

(defparameter *document*
  (document
   (heading "Chapter one" 1 :label "CH/One")
   (formula (eikonal.math:seq (eikonal.math:var "a") #\= 1) :label "eq/one")
   (heading "Section one one" 2 :label "sec/a")
   (formula (eikonal.math:seq (eikonal.math:var "b") #\= 2))
   (labelled-block :table "tab/x" :caption "Parameters")
   (labelled-block :code "code/x" :caption "(defun f ())")
   (nested-block
    (formula (eikonal.math:seq (eikonal.math:var "nested") #\= 3)
             :label "eq/nested"))
   (formula (eikonal.math:seq (eikonal.math:var "dup") #\= 4) :label "EQ/ONE")
   (eikonal.document:make-block
    :include '()
    :attributes '(:path "missing.eikon" :include-status :unloaded
                  :label "ch/two"))))

(defparameter *index* (eikonal.eikon:cross-reference-index *document*))

(check "entries 按文档顺序"
       (equal (mapcar #'eikonal.eikon:cross-reference-entry-kind
                      (eikonal.eikon:cross-reference-index-entries *index*))
              '(:section :equation :section :equation :table :code :equation
                :equation :include))
       (format nil "~s" (mapcar #'eikonal.eikon:cross-reference-entry-kind
                                (eikonal.eikon:cross-reference-index-entries *index*))))

(let ((section (eikonal.eikon:cross-reference-entry-by-label *index* "ch/one"))
      (equation (eikonal.eikon:cross-reference-entry-by-label *index* "eq/one"))
      (table (eikonal.eikon:cross-reference-entry-by-label *index* "tab/x")))
  (check "heading 的 kind/number/label"
         (and section
              (eq (eikonal.eikon:cross-reference-entry-kind section) :section)
              (equal (eikonal.eikon:cross-reference-entry-number section) "1")
              (equal (eikonal.eikon:cross-reference-entry-label section) "ch/one"))
         (format nil "~s" section))
  (check "公式的 kind/number/label"
         (and equation
              (eq (eikonal.eikon:cross-reference-entry-kind equation) :equation)
              (equal (eikonal.eikon:cross-reference-entry-number equation) "1")
              (equal (eikonal.eikon:cross-reference-entry-label equation) "eq/one"))
         (format nil "~s" equation))
  (check "公式 identity 进 by-identity"
         (eq (eikonal.eikon:cross-reference-entry-by-identity
              *index*
              (eikonal.document:document-object-identity
               (eikonal.document:node-object
                (eikonal.document:document-node-at-path *document* #(1)))))
             equation))
  (check "label 大小写归一化"
         (eq (eikonal.eikon:cross-reference-entry-by-label *index* "EQ/ONE")
             equation))
  (check "块级 label 可查（:table）"
         (and table
              (eq (eikonal.eikon:cross-reference-entry-kind table) :table)
              (null (eikonal.eikon:cross-reference-entry-number table))))
  (check "块题注进 entry"
         (equal (eikonal.eikon:cross-reference-entry-caption table) "Parameters")))

(let* ((formula-entry (eikonal.eikon:cross-reference-entry-by-label *index* "eq/one"))
       (nested-entry (eikonal.eikon:cross-reference-entry-by-label *index* "eq/nested")))
  (check "顶层公式路径是 #(1)"
         (equalp (eikonal.eikon:cross-reference-entry-path formula-entry) #(1))
         (format nil "~s" (eikonal.eikon:cross-reference-entry-path formula-entry)))
  (check "块内公式路径是 #(6 0)"
         (equalp (eikonal.eikon:cross-reference-entry-path nested-entry) #(6 0))
         (format nil "~s" (eikonal.eikon:cross-reference-entry-path nested-entry)))
  (check "块内公式无编号"
         (null (eikonal.eikon:cross-reference-entry-number nested-entry))))

(check "未加载 include 进 unloaded"
       (= (length (eikonal.eikon:cross-reference-index-unloaded *index*)) 1)
       (format nil "~s" (eikonal.eikon:cross-reference-index-unloaded *index*)))
(check "include 声明仍可作 label 目标"
       (let ((entry (eikonal.eikon:cross-reference-entry-by-label *index* "ch/two")))
         (and entry (eq (eikonal.eikon:cross-reference-entry-kind entry) :include))))

;;; ---------------------------------------------------------------------------
;;; 2. 重复 label：第一个生效，其余列出
;;; ---------------------------------------------------------------------------

(let ((duplicates (eikonal.eikon:cross-reference-index-duplicates *index*))
      (first (eikonal.eikon:cross-reference-entry-by-label *index* "eq/one")))
  (check "重复 label 只生效第一个"
         (equal (eikonal.eikon:cross-reference-entry-number first) "1"))
  (check "重复 label 报告 1 条"
         (= (length duplicates) 1)
         (format nil "~s" duplicates))
  (check "重复条目指向第二个公式"
         (equalp (eikonal.eikon:cross-reference-duplicate-path (first duplicates))
                 #(7))
         (format nil "~s" (first duplicates))))

;;; ---------------------------------------------------------------------------
;;; 3. 缓存：按 revision 失效；编辑后索引看到新目标
;;; ---------------------------------------------------------------------------

(let ((before (eikonal.document:document-revision *document*))
      (index-before (eikonal.eikon:cross-reference-index *document*)))
  (eikonal.document:document-insert
   *document*
   (eikonal.document:make-document-position 0 0)
   (list (heading "Preface" 1 :label "preface")))
  (check "插入目标后 revision 前进"
         (> (eikonal.document:document-revision *document*) before))
  (check "缓存失效后返回新索引对象"
         (not (eq (eikonal.eikon:cross-reference-index *document*)
                  index-before))
         "cache key must change with revision")
  (let ((after (eikonal.eikon:cross-reference-index *document*)))
    (check "新索引包含新 heading"
           (let ((entry (eikonal.eikon:cross-reference-entry-by-label after "preface")))
             (and entry (equal (eikonal.eikon:cross-reference-entry-number entry) "1"))))
    (check "新索引不含旧缓存"
           (not (eq after index-before)))))

;;; ---------------------------------------------------------------------------
;;; 4. 30 章：label 与号逐节点对账
;;; ---------------------------------------------------------------------------

(defparameter *book*
  (let ((nodes '()))
    (dotimes (chapter 30)
      (push (heading (format nil "Chapter ~d" (1+ chapter)) 1
                     :label (format nil "ch/~d" (1+ chapter)))
            nodes)
      (dotimes (section 3)
        (push (heading (format nil "Section ~d.~d" (1+ chapter) (1+ section)) 2
                       :label (format nil "sec/~d.~d" (1+ chapter) (1+ section)))
              nodes)
        (push (formula (eikonal.math:seq (eikonal.math:var "x") #\= section)
                       :label (format nil "eq/~d.~d" (1+ chapter) (1+ section)))
              nodes)))
    (apply #'document (nreverse nodes))))

(let* ((index (eikonal.eikon:cross-reference-index *book*))
       (entries (eikonal.eikon:cross-reference-index-entries index)))
  (check "30 章索引条目数 = 30 标题 + 90 节 + 90 公式"
         (= (length entries) 210)
         (format nil "~d" (length entries)))
  (check "最后一条公式 label/号都正确"
         (let ((entry (eikonal.eikon:cross-reference-entry-by-label index "eq/30.3")))
           (and entry
                (equal (eikonal.eikon:cross-reference-entry-number entry) "90")
                (equal (eikonal.eikon:cross-reference-entry-kind entry) :equation))
           (format nil "~s" entry)))
  (check "章号是原始数字（无装饰）"
         (equal (eikonal.eikon:cross-reference-entry-number
                 (eikonal.eikon:cross-reference-entry-by-label index "ch/30"))
                "30"))
  (check "节号是 30.3"
         (equal (eikonal.eikon:cross-reference-entry-number
                 (eikonal.eikon:cross-reference-entry-by-label index "sec/30.3"))
                "30.3"))
  (check "30 章无重复 label"
         (null (eikonal.eikon:cross-reference-index-duplicates index))))

;;; 性能：30 章 / 210 目标，清缓存后重建的平均值（XR1 §7 预算 ≤15ms）。
(let ((runs 20)
      (start (get-internal-real-time)))
  (dotimes (i runs)
    (eikonal.eikon:cross-reference-index-clear-cache *book*)
    (eikonal.eikon:cross-reference-index *book*))
  (let ((ms (/ (* 1000.0 (- (get-internal-real-time) start))
               internal-time-units-per-second runs)))
    (check "30 章引用索引重建平均 ≤ 15ms"
           (<= ms 15)
           (format nil "~,2fms/次" ms))))

;;; 编号不落盘：索引前后文档属性不变。
(check "索引不给节点写 :number"
       (loop for node in (coerce (eikonal.document:document-nodes *book*) 'list)
             always (null (getf (eikonal.document:node-attributes node) :number))))

(report-audit :label "引用索引检查")
