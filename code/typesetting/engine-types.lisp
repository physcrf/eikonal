;;; 段落类型：ENGINE 与 ENGINE-DOCUMENT 共用的空段落标记。
;;;
;;; 从 ENGINE-DOCUMENT.LISP 提上来：ENGINE.LISP 在段落循环里用
;;; EMPTY-PARAGRAPH / EMPTY-PARAGRAPH-INDEX，若定义在后面的文件，SBCL 的
;;; inlining 依赖会失败（INLINING-DEPENDENCY-FAILURE），每次重编译都留一条 warning。
(cl:in-package #:eikonal.typesetting)

(defstruct (empty-paragraph (:constructor make-empty-paragraph (index)))
  "A blank source line.  INDEX is the line-break node that starts it (or the
document end for a trailing blank line)."
  (index 0 :type integer :read-only t))
