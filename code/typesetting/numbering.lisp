;;;; numbering.lisp --- 文档编号的单一来源（XR1 X1）。
;;;;
;;;; 节号与 display 公式号都在排版时派生，不写进文档。以前 layout 的
;;;; %SECTION-NUMBER-TABLE、TOC（code/eikon/generated.lisp）和引用索引各算一套；
;;;; 这里只做一份纯函数，layout 负责加装饰（"1 "、"(1)"），TOC/索引用原始数字。
;;;; 编号是文档图的函数：插入/移动节点后重新算，不落盘。
(cl:in-package #:eikonal.typesetting)

(defstruct (document-numbering (:constructor %make-document-numbering))
  "一次文档遍历得到的派生编号。

HEADINGS / EQUATIONS 的 key 是编号生效的节点（heading block / display formula
的 inline-object 节点），值是**原始数字串**（\"2\"、\"2.1\"、\"3\"），不带
装饰、不带尾随空格。HEADING-ORDER / EQUATION-ORDER 按文档顺序保存同样信息，
给索引与导出遍历用。HEADING-LEVELS 给需要章边界的消费者（图/表计数器）。"
  (headings (make-hash-table :test #'eq) :read-only t)
  (heading-levels (make-hash-table :test #'eq) :read-only t)
  ;; DE2.3: raw integer counters and appendix state for display slots.  HEADINGS
  ;; above keeps the legacy derived string for old consumers.
  (heading-counters (make-hash-table :test #'eq) :read-only t)
  (heading-appendix-levels (make-hash-table :test #'eq) :read-only t)
  (heading-order '() :read-only t)
  (equations (make-hash-table :test #'eq) :read-only t)
  (equation-order '() :read-only t)
  ;; Loaded includes are walked as part of the document order.  Their children can
  ;; change in place without changing the top-level node list, so the numbering
  ;; cache must not reuse them.
  (includes-p nil :read-only t))

(defun %heading-level (node)
  "Top-level heading block's level as 1–6, defaulting to 1."
  (let ((raw (or (getf (doc:node-attributes node) :level)
                 ;; Older .eikon pages and make-block-page write :heading-level;
                 ;; the layout's text style already accepts both.
                 (getf (doc:node-attributes node) :heading-level))))
    (if (and (integerp raw) (<= 1 raw 6)) raw 1)))

(defun %appendix-heading-p (node)
  "Whether NODE carries the appendix switch, `:appendix t`.

The switch is a heading attribute: the first heading carrying it begins
appendix numbering (A, A.1, B, …).  Later markers are harmless; only the first
switch changes the mode.  The rule itself lives in the document model
(DOC:HEADING-APPENDIX-P)."
  (doc:heading-appendix-p node))

(defun %appendix-letter (number)
  "The appendix letter for NUMBER ≥ 1: A, B, …, Z, AA, AB, …"
  (let ((letters '()))
    (loop while (plusp number)
          do (push (code-char (+ (char-code #\A) (mod (1- number) 26)))
                   letters)
             (setf number (floor (1- number) 26)))
    (coerce letters 'string)))

(defun %numbering-from-nodes (nodes &key (sections t) (equations t))
  "Compute a DOCUMENT-NUMBERING over NODES, descending into loaded includes.

Only headings and display equations are numbered, and only at document level:
a formula nested in a normal block keeps its block position and is not counted.
An :INCLUDE block is structural, though: its children are the included page's
top-level nodes, so they are walked in document order exactly as if they were
spliced in.  That is what makes TOC / layout / reference numbers agree for
multi-chapter books (XR1 X1).

The first heading carrying `:appendix t` switches the mode (LaTeX's \\appendix):
its level is reset and its counter becomes a letter, deeper levels keep numeric
parts (`A.1`).  Levels above the switch retain their counters, so a marker on a
subsection still shows the enclosing chapter number."
  (let ((headings (make-hash-table :test #'eq))
        (levels (make-hash-table :test #'eq))
        (heading-counters (make-hash-table :test #'eq))
        (heading-appendix-levels (make-hash-table :test #'eq))
        (heading-order '())
        (equation-table (make-hash-table :test #'eq))
        (equation-order '())
        (counters (make-array 6 :initial-element 0))
        (equation-counter 0)
        (appendix-level nil)
        (includes-p nil))
    (labels ((visit (node)
               (cond
                 ;; 文档标题块（带 `:title t' 的 :heading，页面页头 `:title' 在树里的
                 ;; 节点）是标题本身，不是第 1 节：不计数、不给编号、不进 TOC。
                 ((and sections
                       (eq (doc:node-kind node) :block)
                       (eq (doc:node-block-kind node) :heading)
                       (not (getf (doc:node-attributes node) :title)))
                  (let ((level (%heading-level node)))
                    (when (and (null appendix-level)
                               (%appendix-heading-p node))
                      (setf appendix-level level)
                      (loop for index from (1- level) below 6
                            do (setf (aref counters index) 0)))
                    (incf (aref counters (1- level)))
                    (loop for index from level below 6
                          do (setf (aref counters index) 0))
                    (let ((number (format nil "~{~a~^.~}"
                                          (loop for index below level
                                                for value = (max 1 (aref counters index))
                                                collect (if (and appendix-level
                                                                 (= (1+ index) appendix-level))
                                                            (%appendix-letter value)
                                                            value)))))
                      (setf (gethash node headings) number
                            (gethash node levels) level
                            (gethash node heading-counters)
                            (loop for index below level
                                  collect (max 1 (aref counters index)))
                            (gethash node heading-appendix-levels)
                            appendix-level)
                      (push (cons node number) heading-order))))
                 ((and equations
                       (eq (doc:node-kind node) :inline-object)
                       (typeset-numbered-equation-p (doc:node-object node)))
                  (let ((number (princ-to-string (incf equation-counter))))
                    (setf (gethash node equation-table) number)
                    (push (cons node number) equation-order)))
                 ((and (eq (doc:node-kind node) :block)
                       (eq (doc:node-block-kind node) :include))
                  ;; Loaded include children are the chapter's top level.
                  (setf includes-p t)
                  (walk (doc:node-children node)))))
             (walk (nodes)
               (loop for node across (coerce nodes 'vector)
                     do (visit node))))
      (walk nodes))
    (%make-document-numbering
     :headings headings
     :heading-levels levels
     :heading-counters heading-counters
     :heading-appendix-levels heading-appendix-levels
     :heading-order (nreverse heading-order)
     :equations equation-table
     :equation-order (nreverse equation-order)
     :includes-p includes-p)))

(defvar *document-numbering-cache*
  (make-hash-table :test #'eq :weakness :key :synchronized t)
  "DOCUMENT -> hash table (SECTIONS EQUATIONS) -> (EPOCH NUMBERING INCLUDES-P).

Kept weak on the document so a closed page's numbering (and the node keys it
holds) can be collected.  The inner table is synchronized because layout and
display-slot lookups can come from different threads; a miss may compute twice,
which is harmless because the published numbering is immutable.")

(defun document-numbering (document &key (sections t) (equations t))
  "The derived numbering of DOCUMENT: raw heading and display-equation numbers.

This is the single source XR1 uses for layout, TOC and the reference index.  The
result is cached per document and per flag combination, keyed by
DOCUMENT-STRUCTURE-EPOCH: pure text edits keep the same block/inline-object
structure and reuse the numbering; inserted/deleted/replaced or include-edited
documents recompute.  Callers must treat the returned object as read-only.

Return a DOCUMENT-NUMBERING; DOCUMENT-NUMBERING-HEADINGS maps a heading node to
\"2.1\", while the layout decorates it as \"2.1 \".  Equation numbers are \"3\";
the layout decorates them as \"(3)\"."
  (let* ((epoch (getf (doc:document-change-fingerprint document) :structure))
         (cache (or (gethash document *document-numbering-cache*)
                    (setf (gethash document *document-numbering-cache*)
                          (make-hash-table :test #'equal :synchronized t))))
         (key (list sections equations))
         (entry (gethash key cache)))
    (if (and entry
             (eql epoch (first entry))
             (not (third entry)))
        (second entry)
        (let ((numbering (%numbering-from-nodes
                          (doc:document-nodes document)
                          :sections sections :equations equations)))
          (setf (gethash key cache)
                (list epoch numbering (document-numbering-includes-p numbering)))
          numbering))))

;;; ---------------------------------------------------------------------------
;;; Layout compatibility wrappers
;;; ---------------------------------------------------------------------------
;;;
;;; The layout still wants the decorated strings it used before, and the
;;; paragraph cache still keys on the same switches.  These two wrappers keep the
;;; old internal entry points working while the numbers themselves come from
;;; %NUMBERING-FROM-NODES.

(defun %section-number-table (nodes)
  "Map each top-level heading block to its displayed number (1, 1.1, ...)."
  (let* ((numbering (%numbering-from-nodes nodes :sections t :equations nil))
         (table (make-hash-table :test #'eq)))
    (dolist (entry (document-numbering-heading-order numbering))
      (setf (gethash (car entry) table) (concatenate 'string (cdr entry) " ")))
    table))

(defun %equation-number-table (nodes)
  "Map each top-level display formula NODE to its rendered number, \"(1)\", \"(2)\", …."
  (let* ((numbering (%numbering-from-nodes nodes :sections nil :equations t))
         (table (make-hash-table :test #'eq)))
    (dolist (entry (document-numbering-equation-order numbering))
      (setf (gethash (car entry) table) (format nil "(~a)" (cdr entry))))
    table))
