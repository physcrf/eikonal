(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

(defun bsr (document position)
  (eikonal.editor.surface:document-surface-backspace-range document position))

(defun rstart (range) (eikonal.document:document-range-start range))
(defun rend (range) (eikonal.document:document-range-end range))

;; 顶层：text "ab" / break / text "cd"
(let* ((document (eikonal.base:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "ab")
                               (eikonal.document:make-line-break)
                               (eikonal.document:make-text-run "cd"))))
       (case (eikonal.document:make-document-position 1 0)))
  (check "顶层文档开头 -> NIL"
         (null (bsr document (eikonal.document:make-document-position 0 0))))
  (check "文本内退格删前一个字符"
         (let ((range (bsr document (eikonal.document:make-document-position 0 1))))
           (and range
                (= 0 (eikonal.document:document-position-offset (rstart range)))
                (= 1 (eikonal.document:document-position-offset (rend range))))))
  (check "行首断点 -> 删断点节点（端点在文字上）"
         (let ((range (bsr document case)))
           (and range
                (= 2 (eikonal.document:document-position-offset (rstart range)))
                (= 2 (eikonal.document:document-position-index (rend range))))))
  (check "断点后的文本起点 -> 删断点"
         (let ((range (bsr document (eikonal.document:make-document-position 2 0))))
           (and range
                (= 2 (eikonal.document:document-position-offset (rstart range)))
                (= 2 (eikonal.document:document-position-index (rend range)))))))

;; 顶层末尾断点：删到文档末尾
(let* ((document (eikonal.base:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "a")
                               (eikonal.document:make-line-break))))
       (position (eikonal.document:make-document-position 1 0))
       (range (bsr document position)))
  (check "末尾断点 -> 删到文档末尾（起点在文字末尾）"
         (and range
              (= 1 (eikonal.document:document-position-offset (rstart range)))
              (eikonal.document:position=
               (rend range) (eikonal.document:document-end-position document)))))

;; 块内：children = text "x" / break / text "y"
(let* ((block (eikonal.document:make-block
               :paragraph
               (list (eikonal.document:make-text-run "x")
                     (eikonal.document:make-line-break)
                     (eikonal.document:make-text-run "y"))))
       (document (eikonal.base:make-tree-document :nodes (list block)))
       (break (eikonal.document:make-document-position-path #(0 1) 0))
       (y-end (eikonal.document:make-document-position-path #(0 2) 1)))
  (check "块首 text 起点 -> NIL"
         (null (bsr document (eikonal.document:make-document-position-path #(0 0) 0))))
  (check "块内行首断点 -> 删断点（端点在文字上）"
         (let ((range (bsr document break)))
           (and range
                (equalp #(0 0)
                        (eikonal.document:document-position-path (rstart range)))
                (= 1 (eikonal.document:document-position-offset (rstart range)))
                (eikonal.document:position=
                 (rend range) (eikonal.document:make-document-position-path #(0 2) 0)))))
  (check "块内第二行末尾 -> 删前一个字符"
         (let ((range (bsr document y-end)))
           (and range
                (equalp #(0 2)
                        (eikonal.document:document-position-path (rstart range)))
                (equalp #(0 2)
                        (eikonal.document:document-position-path (rend range)))
                (zerop (eikonal.document:document-position-offset (rstart range)))
                (= 1 (eikonal.document:document-position-offset (rend range))))))
  (check "块内第二行起点 -> 删断点（端点在文字上）"
         (let ((range (bsr document (eikonal.document:make-document-position-path #(0 2) 0))))
           (and range
                (equalp #(0 0)
                        (eikonal.document:document-position-path (rstart range)))
                (= 1 (eikonal.document:document-position-offset (rstart range)))
                (eikonal.document:position=
                 (rend range) (eikonal.document:make-document-position-path #(0 2) 0))))))

;;; 范围真的交给后端删：断点节点被删掉，两行拼起来。
(let* ((document (eikonal.base:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "ab")
                               (eikonal.document:make-line-break)
                               (eikonal.document:make-text-run "cd"))))
       (range (bsr document (eikonal.document:make-document-position 1 0))))
  (eikonal.base::%tree-document-delete document range)
  (check "顶层删断点后两行拼接"
         (string= "abcd" (eikonal.document:document-plain-text document))))

(let* ((block (eikonal.document:make-block
               :paragraph
               (list (eikonal.document:make-text-run "x")
                     (eikonal.document:make-line-break)
                     (eikonal.document:make-text-run "y"))))
       (document (eikonal.base:make-tree-document :nodes (list block)))
       (range (bsr document (eikonal.document:make-document-position-path #(0 1) 0))))
  (eikonal.base::%tree-document-delete document range)
  (check "块内删断点后两行拼接"
         (string= "xy" (eikonal.document:document-plain-text document))))

;;; Delete 的对称 range
(defun dsr (document position)
  (eikonal.editor.surface:document-surface-delete-range-after document position))

(let* ((document (eikonal.base:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "ab")
                               (eikonal.document:make-line-break)
                               (eikonal.document:make-text-run "cd")))))
  (check "Delete 文本内删下一个字符"
         (let ((range (dsr document (eikonal.document:make-document-position 0 0))))
           (and range
                (= 0 (eikonal.document:document-position-offset (rstart range)))
                (= 1 (eikonal.document:document-position-offset (rend range))))))
  (check "Delete 行末删断点"
         (let ((range (dsr document (eikonal.document:make-document-position 0 2))))
           (and range
                (= 2 (eikonal.document:document-position-offset (rstart range)))
                (= 2 (eikonal.document:document-position-index (rend range))))))
  (check "Delete 断点处删断点"
         (let ((range (dsr document (eikonal.document:make-document-position 1 0))))
           (and range
                (= 2 (eikonal.document:document-position-offset (rstart range)))
                (= 2 (eikonal.document:document-position-index (rend range))))))
  (check "Delete 文档末尾 -> NIL"
         (null (dsr document (eikonal.document:make-document-position 2 2)))))

;; 块内 Delete 断点
(let* ((block (eikonal.document:make-block
               :paragraph
               (list (eikonal.document:make-text-run "x")
                     (eikonal.document:make-line-break)
                     (eikonal.document:make-text-run "y"))))
       (document (eikonal.base:make-tree-document :nodes (list block)))
       (range (dsr document (eikonal.document:make-document-position-path #(0 0) 1))))
  (check "块内 Delete 行末删断点"
         (and range
              (equalp #(0 0) (eikonal.document:document-position-path (rstart range)))
              (equalp #(0 2) (eikonal.document:document-position-path (rend range)))))
  (eikonal.base::%tree-document-delete document range)
  (check "块内 Delete 断点后两行拼接"
         (string= "xy" (eikonal.document:document-plain-text document))))

;;; 空行：两个 LINE-BREAK 挨着，两端都没有 TEXT-RUN 可落（2026-12-08 用户在
;;; *scratch* 的空行行首按退格，minibuffer 报「光标已在文档或块开头」）。空行
;;; 必须能删：按节点删光标那个断点，Delete 也只吃紧挨着的一个换行。
(defun blank-line-document ()
  (eikonal.base:make-tree-document
   :nodes (list (eikonal.document:make-text-run "fff")
                (eikonal.document:make-line-break)
                (eikonal.document:make-text-run "ffff")
                (eikonal.document:make-line-break)
                (eikonal.document:make-line-break))))

(let* ((document (blank-line-document))
       (range (bsr document (eikonal.document:make-document-position 4 0))))
  (check "空行行首退格 -> 删掉光标所在的断点"
         (and range
              (= 4 (eikonal.document:document-position-index (rstart range)))
              (eikonal.document:position=
               (rend range) (eikonal.document:document-end-position document))))
  (eikonal.base::%tree-document-delete document range)
  (check "空行删掉之后只剩两行"
         (string= (format nil "fff~%ffff~%")
                  (eikonal.document:document-plain-text document))))

(let* ((document (eikonal.base:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "a")
                               (eikonal.document:make-line-break)
                               (eikonal.document:make-line-break)
                               (eikonal.document:make-text-run "b"))))
       (range (bsr document (eikonal.document:make-document-position 2 0))))
  (check "中间空行退格 -> 空行消失"
         (and range
              (progn (eikonal.base::%tree-document-delete document range) t)
              (string= (format nil "a~%b")
                       (eikonal.document:document-plain-text document)))))

(let* ((document (blank-line-document))
       (range (dsr document (eikonal.document:make-document-position 2 4))))
  (check "行末 Delete 后面是空行 -> 只删一个断点"
         (and range
              (progn (eikonal.base::%tree-document-delete document range) t)
              (string= (format nil "fff~%ffff~%")
                       (eikonal.document:document-plain-text document)))))

(let* ((document (blank-line-document))
       (range (dsr document (eikonal.document:make-document-position 3 0))))
  (check "空行断点处 Delete -> 删一个断点"
         (and range
              (progn (eikonal.base::%tree-document-delete document range) t)
              (string= (format nil "fff~%ffff~%")
                       (eikonal.document:document-plain-text document)))))

(report-audit :label "退格/Delete range")
