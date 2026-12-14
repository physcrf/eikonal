;;; 审计：Markdown 的 `$...$` / `$$...$$` 经 :math resolver 变成公式对象。
;;;
;;;   sbcl --non-interactive --load check-markdown-math-resolver.lisp
;;;
;;; 来路（2026-12-05）：用户发现聊天里的公式没走 EIKONAL.MATH——`$\hat{X}$` 原样露出
;;; 反斜杠命令，聊天里戴帽的字母只能靠正文的 Unicode 组合符（组合符在 text run 里叠不
;;; 上去，看起来像 `X^`）。2026-11-29 随 legacy 删掉的是「从文本读 quoted-list 表达式」
;;; 那条路，markdown 因此一直没有 :math resolver；LATEX-IMPORT 补上后这里按 LaTeX 恢复，
;;; 并给块级公式带上 :MODE :DISPLAY。
;;;
;;; 覆盖：resolver 注册、行内/块级两种 style、解析失败与空串退回 NIL（markdown 侧退回
;;; 原文）、以及走一遍 markdown 投影后落成 INLINE-OBJECT 而不是文本 run。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))

(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.markdown"))

(defun resolve-math (latex &optional mode)
  "按 markdown 的方式调 :math resolver；MODE 是 CONTEXT 的 :mode（缺省行内）。"
  (eikonal.document:call-inline-resolver
   :math latex
   (eikonal.document:make-inline-resolver-context :mode mode)))

(defun formula-object-p (object)
  (and object (eq (eikonal.document:document-object-kind object) :math-formula)))

(defun object-latex (object)
  "The rendered LaTeX of OBJECT (CM3 T5: display text, not content text)."
  (and object (eikonal.document:document-object-display-text object)))

(defun object-style (object)
  (and object (eikonal.math:formula-style object)))

;;; ---------------------------------------------------------------------------
;;; 1. resolver 注册与解析
;;; ---------------------------------------------------------------------------

(check "注册了 :math resolver"
       (functionp (eikonal.document:inline-resolver :math)))

(let ((object (resolve-math "\\hat{X}_{1}")))
  (check "行内公式解析成公式对象" (formula-object-p object)
         (format nil "~s" object))
  (check "帽子还在 LaTeX 里" (and (object-latex object)
                                  (search "\\hat{X}" (object-latex object)))
         (object-latex object))
  (check "行内公式是 :INLINE" (eq (object-style object) :inline)
         (format nil "~s" (object-style object))))

(let ((object (resolve-math "\\sum_{k}\\hat{a}_{k}" :display)))
  (check "块级公式（:mode :display）解析成公式对象" (formula-object-p object)
         (format nil "~s" object))
  (check "块级公式是 :DISPLAY" (eq (object-style object) :display)
         (format nil "~s" (object-style object))))

(check "不认识的命令退回 NIL（markdown 侧退回原文）"
       (null (resolve-math "\\nosuchcommand{x}")))
(check "空串/空白不造空公式"
       (and (null (resolve-math "")) (null (resolve-math "   "))))

;;; ---------------------------------------------------------------------------
;;; 2. 走一遍 markdown 投影：$...$ 与 $$...$$ 都落成 INLINE-OBJECT
;;; ---------------------------------------------------------------------------

(defun projected-objects (text)
  "TEXT 经 markdown 投影后的 inline-object 列表（按出现顺序）。"
  (loop for block in (eikonal.markdown:markdown-blocks text)
        append (loop for node in (eikonal.markdown:markdown-block-nodes block)
                     when (eq (eikonal.document:node-kind node) :inline-object)
                       collect (eikonal.document:node-object node))))

(let ((objects (projected-objects "行内 $\\hat{T}$ 与 $\\hat{X}$")))
  (check "行内 $...$ 落成两个公式对象" (= 2 (length objects))
         (format nil "~s" (mapcar #'object-latex objects)))
  (check "行内 $...$ 的公式带 \\hat"
         (and objects (search "\\hat{T}" (object-latex (first objects))))
         (and objects (object-latex (first objects))))
  (check "行内 $...$ 用 :INLINE" (every (lambda (o) (eq (object-style o) :inline))
                                        objects)))

(let ((objects (projected-objects "$$
\\sum_{k}\\hat{a}_{k}
$$")))
  (check "$$...$$ 落成一个公式对象" (= 1 (length objects))
         (format nil "~s" (mapcar #'object-latex objects)))
  (check "$$...$$ 用 :DISPLAY"
         (and objects (eq (object-style (first objects)) :display))
         (and objects (format nil "~s" (object-style (first objects))))))

;; 写错的公式不该吃掉整条消息：markdown 侧退回代码片文本。
(let ((nodes (loop for block in (eikonal.markdown:markdown-blocks "坏的 $\\nosuch{x}$")
                   append (eikonal.markdown:markdown-block-nodes block))))
  (check "解析不了的公式退回文本 run"
         (some (lambda (node) (eq (eikonal.document:node-kind node) :text)) nodes)
         (format nil "~s" (mapcar #'eikonal.document:node-kind nodes))))

(report-audit :label "Markdown 公式 resolver")
(if (zerop *failures*)
    (progn (format t "~&@@@ MARKDOWN-MATH-RESOLVER-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MARKDOWN-MATH-RESOLVER-FAILED~%") (uiop:quit 1)))
