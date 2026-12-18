;;; `generic` style：今天的默认行为抽成数据（BK1 P1）。
(cl:defpackage #:eikonal.eikon.generic
  (:use #:common-lisp)
  (:export #:register-generic-style))
(cl:in-package #:eikonal.eikon.generic)
;;;
;;; 层级就是 heading level 1–6：generic 直接显示为标题、编号 `1` / `1.1` / `1.1.1`……
;;; 不引入章/节叫法，也不限制 include 粒度。book/thesis 只在这个数据上继承。

(defun register-generic-style ()
  "登记 generic style；返回 style 对象（重复调用是覆盖）。"
  (eikonal.eikon:define-eikon-style
      "generic"
  :contract eikonal.eikon:+eikon-style-contract+
  :system "eikonal.eikon.generic"
  :levels '((1 :name "Heading 1" :label "~d" :toc t)
            (2 :name "Heading 2" :label "~d.~d" :toc t)
            (3 :name "Heading 3" :label "~d.~d.~d" :toc t)
            (4 :name "Heading 4" :label "~d.~d.~d.~d" :toc nil)
            (5 :name "Heading 5" :label "~d.~d.~d.~d.~d" :toc nil)
            (6 :name "Heading 6" :label "~d.~d.~d.~d.~d.~d" :toc nil))
  :numbering '((1 "~d")
               (2 "~d.~d")
               (3 "~d.~d.~d")
               (4 "~d.~d.~d.~d")
               (5 "~d.~d.~d.~d.~d")
               (6 "~d.~d.~d.~d.~d.~d"))
  :display-slots
  '((:heading-number . (lambda (ctx) (getf ctx :default-number)))
    (:heading-name . (lambda (ctx) (getf ctx :default-name)))
    (:heading-label . (lambda (ctx) (format "~a " (getf ctx :number))))
    (:footnote-marker . (lambda (ctx)
                          (if (eql (getf ctx :mode) :reference)
                              (format "~a" (getf ctx :number))
                              (format "[~a]" (getf ctx :number)))))
    (:list-marker . (lambda (ctx) (getf ctx :default-marker)))
    (:equation-number . (lambda (ctx) (getf ctx :default-number)))
    (:equation-label . (lambda (ctx) (format "(~a)" (getf ctx :number))))
    (:reference-label . (lambda (ctx) (getf ctx :default-label)))
    (:object-name . (lambda (ctx) (getf ctx :default-name)))
    (:object-number . (lambda (ctx) (getf ctx :default-number)))
    (:caption-prefix . (lambda (ctx) (getf ctx :default-prefix)))
    (:front-matter-label . (lambda (ctx) (getf ctx :default-label)))
    (:metadata-label . (lambda (ctx) (getf ctx :default-label)))
    (:toc-entry . (lambda (ctx) (getf ctx :default-entry)))
    (:list-of-entry . (lambda (ctx) (getf ctx :default-entry)))
    (:citation-label . (lambda (ctx) (getf ctx :default-label)))
    (:bibliography-entry . (lambda (ctx)
                             (list (make-block
                                    :paragraph
                                    (list (make-text-run
                                           (getf ctx :default-entry)))))))
    (:title-page-content . (lambda (ctx) (getf ctx :default-nodes)))
    (:generated-block-content . (lambda (ctx) (getf ctx :default-nodes)))
    (:bibliography-content . (lambda (ctx) (getf ctx :default-blocks))))
  :cross-references '((:figure :format "图 ~d" :scope :document)
                 (:table :format "表 ~d" :scope :document)
                 (:code :format "代码 ~d" :scope :document)
                 (:equation :format "~d" :scope :document))
  :citation '(:style :author-year :sort :alphabetical)
  :toc '(:depth 3)
  :includes '(:levels (1 2 3 4 5 6))
    :exports '((:latex :class "article")
               (:html :tag "article"))))

(register-generic-style)

;;; `numeric` style：generic 的编号/引用基础上，文献引用改成按首次出现编号（正文
;;; `[1]`，参考文献块 `[1] 作者 年 标题…`）；正文段落首行缩进两个字符（APS/PRB
;;; 的段落版式）。给 APS/PRB 这类用数字引用的论文页用。
;;; 图/表编号是裸值（正文自己写 "Fig. " / "Table "，与 \ref 一致）：图是阿拉伯
;;; 数字，表是罗马数字（REVTeX 的 TABLE I）；题注另用 APS 的 :CAPTION-FORMAT
;;; 前缀（~a 处填编号）："FIG. 1." / "TABLE I."。
(eikonal.eikon:define-eikon-style
    "numeric"
  :contract eikonal.eikon:+eikon-style-contract+
  :system "eikonal.eikon.generic"
  :extends "generic"
  ;; 页面 style 的显式属性：值是正文字号倍数。generic/plain 没写，默认不缩进；
  ;; 只有 numeric（以及以后显式继承/覆盖它的 style）才缩首行。
  :page '(:paragraph-first-indent 2)
  :citation '(:style :numeric :sort :alphabetical :format "[~d]")
  :cross-references '((:figure :format "~d" :caption-format "FIG. ~a." :scope :document)
                      (:table :format "~@r" :caption-format "TABLE ~a." :scope :document)
                      (:code :format "代码 ~d" :scope :document)
                      (:equation :format "~d" :scope :document)))

(eikonal.eikon:register-eikon-header-field
 "eikonal-style"
 :documentation "style 名（BK1：generic/book/…）。")
