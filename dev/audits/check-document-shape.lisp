;;; 审计：UD2 存储对偶 —— 同一份页面在两种后端上投影出同一种 document 形状。
;;;
;;; 回答三个问题：
;;;
;;;   1. **同形状**：同一份**扁平** `.eikon` 页面，tree 后端（EIKON-DOCUMENT）与
;;;      buffer 后端（插入页面元素后的 TEXT-BUFFER）的 `DOCUMENT-SHAPE` 相等；
;;;      相邻 text-run 合并、空 run 丢弃都算在规范投影里，不算差异。
;;;   2. **块的边界**：页面里有块时，tree 后端合法并保留块；buffer 后端由页面 codec
;;;      明确拒绝（`DOCUMENT-PAGE-INCOMPATIBLE`），而不是在插入到一半时抛一个
;;;      没有恢复项的方法错误。拒绝后缓冲区一个节点都不多。
;;;   3. **codec 只有一套**：页面 → 节点 → 页面元素 → 节点，形状不变；eikon 包的
;;;      `EIKON-DOCUMENT-ELEMENTS` 与核心的 `DOCUMENT-PAGE-ELEMENTS` 是同一个答案。
;;;
;;;   sbcl --non-interactive --load check-document-shape.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

;;; ---------------------------------------------------------------------------
;;; 工具
;;; ---------------------------------------------------------------------------

(defun shape-of (document)
  (eikonal.document:document-shape document))

(defun tree-document-for (page)
  "页面 → tree 后端（真正的 `.eikon` document）。"
  (eikonal.eikon:eikon-document-from-page page))

(defun buffer-for (page)
  "页面 → buffer 后端：与 READ-PATH-INTO-BUFFER 的 `:DOCUMENT` 分支同一条插入路径。"
  (let ((buffer (eikonal.base:make-scratch-buffer
                 :mode (eikonal.base:find-mode 'eikonal.eikon:eikon-mode))))
    (eikonal.editor.base:insert-document
     buffer (eikonal.base:document-elements page))
    buffer))

(defun page (&rest elements)
  (apply #'eikonal.base:document elements))

(defun formula (&rest form)
  (apply #'eikonal.math:make-math-formula form))

;;; ---------------------------------------------------------------------------
;;; 1. 扁平页面：两种后端同形状
;;; ---------------------------------------------------------------------------

(defmacro check-same-shape (label page-form)
  `(let* ((page ,page-form)
          (tree (tree-document-for page))
          (buffer (buffer-for page)))
     (check (format nil "~a：两种后端形状相等" ,label)
            (equal (shape-of tree) (shape-of buffer))
            (format nil "tree=~s buffer=~s" (shape-of tree) (shape-of buffer)))
     (let* ((elements (eikonal.base:document-page-elements tree))
            (roundtrip (eikonal.base:document-from-page
                        (apply #'eikonal.base:document elements))))
       (check (format nil "~a：页面元素往返后形状不变" ,label)
              (equal (shape-of tree) (shape-of roundtrip))
              (format nil "before=~s elements=~s after=~s"
                      (shape-of tree) elements (shape-of roundtrip))))))

(check-same-shape "空页面" (page))
(check-same-shape "单行文本" (page "hello"))
(check-same-shape "相邻字符串" (page "a" "b" :line "c"))
(check-same-shape "行首/行尾空行" (page :line "a" :line :line))
(check-same-shape "只有换行" (page :line :line))
(check-same-shape "行内公式" (page "a" :line (formula (eikonal.math:plus (eikonal.math:var "x") 1)) "b"))
(check-same-shape "公式夹文本" (page "before " (formula (eikonal.math:relation :equal (eikonal.math:var "x") 2)) " after"))
(check-same-shape "空字符串元素" (page "" "a" "" :line ""))
(check-same-shape "富文本对象" (page (eikonal.rich-text:make-rich-text "bold" :bold t)))

;; `DOCUMENT-SHAPE` 的规范规则本身也要断言：相邻 run 合并、空 run 不出现。
(let* ((document (tree-document-for (page "a" "b")))
       (nodes (eikonal.document:document-nodes document)))
  (check "相邻字符串在 tree 后端仍是两个 run（存储允许）"
         (= (length nodes) 2)
         (format nil "~d" (length nodes)))
  (check "形状把相邻 run 并成一段"
         (equal (shape-of document) '((:text "ab")))
         (format nil "~s" (shape-of document))))

;;; ---------------------------------------------------------------------------
;;; 2. 块页面：只有 tree 合法，buffer 由 codec 明确拒绝
;;; ---------------------------------------------------------------------------

(defparameter *block-page*
  (page (eikonal.base:make-block-page
         :paragraph (list "hello" :line "world"))
        :line "after"))

(defparameter *nested-block-page*
  (page (eikonal.base:make-block-page
         :quote (list "q"
                      (eikonal.base:make-block-page
                       :code (list "x" :line "y"))))))

(defun block-shape (page)
  (shape-of (tree-document-for page)))

(check "块页面在 tree 后端保留块"
       (equal (block-shape *block-page*)
              '((:block :paragraph ((:text "hello") :line-break (:text "world")))
                :line-break
                (:text "after")))
       (format nil "~s" (block-shape *block-page*)))
(check "嵌套块在 tree 后端递归保留"
       (equal (block-shape *nested-block-page*)
              '((:block :quote
                        ((:text "q")
                         (:block :code ((:text "x") :line-break (:text "y")))))))
       (format nil "~s" (block-shape *nested-block-page*)))

(let* ((elements (eikonal.base:document-page-elements
                  (tree-document-for *block-page*)))
       (roundtrip (eikonal.base:document-from-page
                   (apply #'eikonal.base:document elements))))
  (check "块页面的页面元素往返仍保留块"
         (equal (block-shape *block-page*) (shape-of roundtrip))
         (format nil "elements=~s after=~s" elements (shape-of roundtrip))))

(let ((buffer (eikonal.base:make-scratch-buffer)))
  (check "text-buffer 声明装不下块"
         (not (eikonal.base:document-block-capable-p buffer)))
  (check "tree 后端声明装得下块"
         (eikonal.base:document-block-capable-p
          (tree-document-for *block-page*)))
  (check "页面 codec 的接受谓词与能力一致"
         (and (not (eikonal.base:document-accepts-page-elements-p
                    buffer
                    (eikonal.base:document-elements *block-page*)))
              (eikonal.base:document-accepts-page-elements-p
               (tree-document-for *block-page*)
               (eikonal.base:document-elements *block-page*))))
  (let ((condition
          (handler-case
              (progn
                (eikonal.editor.base:insert-document
                 buffer (eikonal.base:document-elements *block-page*))
                nil)
            (eikonal.page:document-page-incompatible (condition) condition))))
    (check "把块页面插进 buffer 报 DOCUMENT-PAGE-INCOMPATIBLE"
           (typep condition 'eikonal.page:document-page-incompatible)
           (format nil "~a" condition))
    (check "拒绝之后缓冲区一个节点都不多"
           (zerop (eikonal.document:document-node-count buffer))
           (format nil "~d" (eikonal.document:document-node-count buffer)))))

;;; ---------------------------------------------------------------------------
;;; 3. codec 只有一套：两种投影对同一个 document 给出同一个答案
;;; ---------------------------------------------------------------------------

(dolist (case `((,*block-page* "块页面")
                (,(page "a" :line (formula (eikonal.math:var "x"))) "行内对象页面")))
  (destructuring-bind (page label) case
    (let ((document (tree-document-for page)))
      (check (format nil "~a：eikon 包与核心的页面投影一致" label)
             (equal (eikonal.eikon:eikon-document-elements document)
                    (eikonal.base:document-page-elements document)))
      (check (format nil "~a：页面形式与投影同源" label)
             (equal (eikonal.eikon:eikon-document-form document)
                    (eikonal.base:document-page-form document))))))

(report-audit :label "document 形状（UD2）")
(if (zerop *failures*)
    (progn (format t "~&@@@ DOCUMENT-SHAPE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DOCUMENT-SHAPE-FAILED~%") (uiop:quit 1)))
