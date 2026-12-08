;;; DP1.0 基线：块内注解 / 跨块 fragment / 页面往返的**当前**行为。
;;;
;;;   sbcl --non-interactive --load dev/probes/dp1-baseline.lisp
;;;
;;; 这是决策复核的观测脚本，不是门禁、也不是断言：它只打印「现在会发生什么」。
;;; DP1.0（2026-12-08）用它记录了「注解/fragment 被拒绝」；DP1.1 落地后前两项
;;; 变成「接受」，脚本保留作对照。结论见
;;; documentation/archive/2026-12-archive-batch4.tar.gz（2026-12-DP1-document-path-edit.md）§7。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon"))

(defun observe (label value &optional (detail nil))
  (format t "~&@@@ DP1 ~a: ~a~@[  ~a~]~%" label value detail)
  (finish-output))

(defun text (string) (eikonal.document:make-text-run string))
(defun blk (kind &rest nodes)
  (eikonal.document:make-block kind (copy-list nodes)))
(defun pos-index (index offset)
  (eikonal.document:make-document-position index offset))
(defun pos-path (path offset)
  (eikonal.document:make-document-position-path path offset))
(defun try (thunk)
  (handler-case (funcall thunk)
    (error (condition)
      (list :error (type-of condition) (princ-to-string condition)))))
(defun errorp-of (value)
  (and (consp value) (eq (first value) :error)))

;;; ---------------------------------------------------------------------------
;;; 场景 1：一个 :quote 块里两个相邻 text-run，注解跨两个 run
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (blk :quote (text "ab") (text "cd")))))
       (start (pos-path #(0 0) 1))
       (end (pos-path #(0 1) 1))
       (annotation (eikonal.document:make-annotation
                    start end '(:text-style :strong)))
       (added (try (lambda ()
                     (eikonal.document:document-add-annotation document annotation))))
       (root-range (eikonal.document:make-document-range
                    (pos-index 0 0) (pos-index 1 0)))
       (root-annotation (eikonal.document:make-annotation
                         (pos-index 0 0) (pos-index 1 0)
                         '(:text-style :strong)))
       (root-added (try (lambda ()
                          (eikonal.document:document-add-annotation
                           document root-annotation)))))
  (observe "跨 run 嵌套注解" (if (errorp-of added) "拒绝" "接受")
           (if (errorp-of added) (second added) "ok"))
  (observe "根级注解（同一个 document）" (if (errorp-of root-added) "拒绝" "接受")
           (if (errorp-of root-added) (second root-added) "ok"))
  )

;;; ---------------------------------------------------------------------------
;;; 场景 2：块内范围 -> document-fragment -> 根层拼回
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (blk :table
                                      (blk :table-row
                                             (blk :table-cell
                                                    (text "cell-text")))))))
       (nested-range (eikonal.document:make-document-range
                      (pos-path #(0 0 0 0) 0) (pos-path #(0 0 0 0) 4)))
       (fragment (try (lambda ()
                        (eikonal.document:document-fragment
                         document nested-range))))
       (root-fragment (try (lambda ()
                             (eikonal.document:document-fragment
                              document (eikonal.document:make-document-range
                                        (pos-index 0 0) (pos-index 1 0))))))
       (combined (and (not (errorp-of fragment))
                      (not (errorp-of root-fragment))
                      (try (lambda ()
                             (eikonal.document:fragment-concatenate
                              root-fragment fragment))))))
  (observe "块内范围 document-fragment"
           (if (errorp-of fragment) "拒绝" "接受")
           (if (errorp-of fragment)
               (second fragment)
               (format nil "nodes=~d text=~s"
                       (length (eikonal.document:document-fragment-nodes fragment))
                       (eikonal.document:document-fragment-plain-text fragment))))
  (observe "根层 fragment" (if (errorp-of root-fragment) "拒绝" "接受")
           (if (errorp-of root-fragment) (second root-fragment) "ok"))
  (when combined
    (observe "concat 后的节点数"
             (length (eikonal.document:document-fragment-nodes combined)))))

;;; ---------------------------------------------------------------------------
;;; 场景 3：页面往返（跨 run 样式 + 根级注解）
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.eikon:make-eikon-document
                  :nodes (list (blk :quote
                                      (text "a")
                                      (eikonal.document:make-text-run
                                       "bc" :attributes '(:text-style :strong))
                                      (text "d")))))
       (written (try (lambda ()
                       (with-output-to-string (stream)
                         (eikonal.eikon:write-eikon-document-to-stream
                          document stream)))))
       (back (and (not (errorp-of written))
                  (try (lambda ()
                         (eikonal.eikon:eikon-document-from-page
                          (eikonal.file-io:load-document-from-stream
                           (make-string-input-stream written)))))))
       (attributes (and back
                        (loop for node in (eikonal.document:document-nodes back)
                              append (let ((node node))
                                       (when (eq (eikonal.document:node-kind node) :block)
                                         (loop for child in (eikonal.document:node-children node)
                                               when (eq (eikonal.document:node-kind child) :text)
                                                 collect (list (eikonal.document:node-text child)
                                                               (eikonal.document:node-attributes child)))))))))
  (observe "页面写盘" (if (errorp-of written) "拒绝" "接受")
           (if (errorp-of written) (second written) "ok"))
  (when (not (errorp-of written))
    (observe "页面写盘文本（run :text-style 是否出现）"
             (if (search ":text-style" written) "有" "没有")
             (subseq written 0 (min 200 (length written)))))
  (observe "页面读回 run attributes" (if back "有" "无")
           (format nil "~s" attributes)))

(format t "~&@@@ DP1-DONE~%")
(uiop:quit 0)
