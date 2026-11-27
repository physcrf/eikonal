;;; 审计：文档对象 identity 协议（XR1 X1）。
;;;
;;;   sbcl --non-interactive --load check-object-identity.lisp
;;;
;;; 引用指向对象 identity，不是字符串 label；identity 是会话内的（不落盘），
;;; 对象被删除后 present-p 为 NIL，undo 恢复同一个实例后仍解析。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defun node (kind &rest args)
  (apply (ecase kind
           (:text #'eikonal.document:make-text-run)
           (:block #'eikonal.document:make-block))
         args))

(defun formula (expression)
  (eikonal.math:make-math-formula expression))

(defun heading (text level)
  (eikonal.document:make-block
   :heading (list (eikonal.document:make-text-run text))
   :attributes (list :level level)))

(defparameter *formula*
  (formula (eikonal.math:seq (eikonal.math:var "a") #\= 1)))

(defparameter *nested-formula*
  (formula (eikonal.math:seq (eikonal.math:var "b") #\+ 2)))

(defparameter *document*
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "before ")
                 (heading "Chapter" 1)
                 (eikonal.document:make-block
                  :quote
                  (list (eikonal.document:make-text-run "quote ")
                        (eikonal.document:make-inline-object *formula*)
                        (eikonal.document:make-block
                         :list
                         (list (eikonal.document:make-text-run "item ")
                               (eikonal.document:make-inline-object *nested-formula*))))))))

;;; ---------------------------------------------------------------------------
;;; 1. 默认弱表 id：稳定、唯一、不落盘
;;; ---------------------------------------------------------------------------

(let* ((a (list :a))
       (b (list :b))
       (ia (eikonal.document:document-object-identity a))
       (ib (eikonal.document:document-object-identity b)))
  (check "identity 是正整数" (and (integerp ia) (plusp ia)) (format nil "~s" ia))
  (check "同一对象两次取到同一 id"
         (= ia (eikonal.document:document-object-identity a)))
  (check "不同对象 id 不同" (/= ia ib) (format nil "~s vs ~s" ia ib))
  (check "NIL 没有 identity"
         (null (eikonal.document:document-object-identity nil))))

;;; 公式覆盖为 FORMULA-IDENTITY（跨节点替换保持）。
(check "公式 identity = formula-identity"
       (= (eikonal.document:document-object-identity *formula*)
          (eikonal.math::formula-identity *formula*)))
(let* ((old (eikonal.math::formula-identity *formula*))
       (replacement (eikonal.math:make-formula-from-box
                     (eikonal.math:formula-box *formula*)
                     :source (eikonal.math:formula-node *formula*)
                     :identity old)))
  (check "替换出来的公式实例保持同一 identity"
         (= (eikonal.document:document-object-identity replacement) old)))

;;; ---------------------------------------------------------------------------
;;; 2. 文档图与路径
;;; ---------------------------------------------------------------------------

(check "document-objects 按文档顺序列出块与行内对象"
       (equal (eikonal.document:document-objects *document*)
              (list (eikonal.document:document-node-at *document* 1)
                    (eikonal.document:document-node-at *document* 2)
                    *formula*
                    (eikonal.document:document-node-at-path *document* #(2 2))
                    *nested-formula*))
       (format nil "~s" (eikonal.document:document-objects *document*)))
(check "document-objects :type 过滤"
       (equal (eikonal.document:document-objects *document*
                                                :type 'eikonal.math:formula)
              (list *formula* *nested-formula*)))
(check "顶层块路径是 (1)"
       (equalp (eikonal.document:document-object-path
               *document* (eikonal.document:document-node-at *document* 1))
              #(1))
       (format nil "~s" (eikonal.document:document-object-path
                         *document* (eikonal.document:document-node-at *document* 1))))
(check "块内公式路径是 (2 1)"
       (equalp (eikonal.document:document-object-path *document* *formula*)
              #(2 1))
       (format nil "~s" (eikonal.document:document-object-path *document* *formula*)))
(check "嵌套块路径是 (2 2)"
       (equalp (eikonal.document:document-object-path
               *document* (eikonal.document:document-node-at-path *document* #(2 2)))
              #(2 2))
       (format nil "~s" (eikonal.document:document-object-path
                         *document* (eikonal.document:document-node-at-path *document* #(2 2)))))
(check "嵌套公式路径是 (2 2 1)"
       (equalp (eikonal.document:document-object-path *document* *nested-formula*)
              #(2 2 1))
       (format nil "~s" (eikonal.document:document-object-path *document* *nested-formula*)))
(check "路径能回到同一对象"
       (eq (eikonal.document:document-node-at-path
            *document* (eikonal.document:document-object-path *document* *formula*))
           (eikonal.document:document-node-at-path *document* #(2 1))))

;;; ---------------------------------------------------------------------------
;;; 3. identity 查询、删除、undo
;;; ---------------------------------------------------------------------------

(let ((identity (eikonal.document:document-object-identity *formula*)))
  (check "by-identity 找回公式对象"
         (eq (eikonal.document:document-object-by-identity *document* identity)
             *formula*))
  (check "path-by-identity 找回路径"
         (equalp (eikonal.document:document-object-path-by-identity
                 *document* identity)
                #(2 1)))
  ;; 删除包含公式的引用块，再 undo 回同一个实例。
  (eikonal.document:document-delete
   *document*
   (eikonal.document:make-document-range
    (eikonal.document:make-document-position 2 0)
    (eikonal.document:make-document-position 3 0)))
  (check "删除后 present-p 为 NIL"
         (not (eikonal.document:document-object-present-p *document* *formula*)))
  (check "删除后 by-identity 为 NIL"
         (null (eikonal.document:document-object-by-identity *document* identity)))
  (eikonal.document:document-undo *document*)
  (check "undo 后 present-p 恢复"
         (eikonal.document:document-object-present-p *document* *formula*))
  (check "undo 后 by-identity 仍指向同一实例"
         (eq (eikonal.document:document-object-by-identity *document* identity)
             *formula*)))

;;; ---------------------------------------------------------------------------
;;; 4. GC 后 id 不复用
;;; ---------------------------------------------------------------------------

(let ((identity nil))
  (let ((temporary (list :temporary)))
    (setf identity (eikonal.document:document-object-identity temporary)))
  (sb-ext:gc :full t)
  (let ((fresh (list :fresh)))
    (check "GC 后新对象不复用旧 id"
           (> (eikonal.document:document-object-identity fresh) identity)
           (format nil "old=~s new=~s" identity
                   (eikonal.document:document-object-identity fresh)))
    (check "已回收对象的 id 解析不到"
           (null (eikonal.document:document-object-by-identity *document* identity)))))


;;; ---------------------------------------------------------------------------
;;; 5. 公式 identity 与普通对象 identity 共享命名空间（XR1 回归）
;;; ---------------------------------------------------------------------------

(let ((eikonal.document::*document-object-identity-counter* 0))
  ;; Fresh id space so an old, independent formula counter would collide at 1.
  (clrhash eikonal.document::*document-object-identities*)
  (let* ((formula (formula (eikonal.math:seq (eikonal.math:var "a") #\= 1)))
         (heading (heading "Chapter" 1))
         (cross-reference (eikonal.eikon:make-cross-reference heading))
         (document (eikonal.eikon:make-eikon-document
                    :nodes (list heading
                                 (eikonal.document:make-inline-object formula)
                                 (eikonal.document:make-inline-object cross-reference))))
         (index (eikonal.eikon:cross-reference-index document)))
    (check "公式/标题 identity 不碰撞"
           (/= (eikonal.document:document-object-identity formula)
               (eikonal.document:document-object-identity heading))
           (format nil "formula=~s heading=~s"
                   (eikonal.document:document-object-identity formula)
                   (eikonal.document:document-object-identity heading)))
    (check "引用标题解析到标题而不是公式"
           (eq (eikonal.eikon:cross-reference-entry-kind
                (eikonal.eikon:cross-reference-index-entry cross-reference :index index))
               :section))
    (check "引用标题显示节号"
           (equal (eikonal.eikon:cross-reference-display-text
                   cross-reference :document document)
                  "1"))))

(report-audit :label "对象 identity")
