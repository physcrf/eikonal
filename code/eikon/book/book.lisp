;;; `book` style：在 generic 之上把层级解释成章/节/小节（BK1 P3 第一片）。
;;;
;;; 只换解释，不重写树：level 1 = 章、2 = 节、3 = 小节；numbering 仍是 1 / 1.1 /
;;; 1.1.1（正文排版用现有编号表），TOC/标题页是生成块，内容不落盘。
(cl:defpackage #:eikonal.eikon.book
  (:use #:common-lisp)
  (:export #:register-book-style))
(cl:in-package #:eikonal.eikon.book)

(defun register-book-style ()
  "登记 book style（重复调用覆盖）；返回 style 对象。"
  (eikonal.eikon:define-eikon-style
      "book"
    :contract eikonal.eikon:+eikon-style-contract+
    :system "eikonal.eikon.book"
    :extends "generic"
    :levels '((1 :name "Chapter" :label "第 ~d 章" :toc t)
              (2 :name "Section" :label "~d.~d" :toc t)
              (3 :name "Subsection" :label "~d.~d.~d" :toc nil))
    :numbering '((1 "~d") (2 "~d.~d") (3 "~d.~d.~d"))
    :display-slots
    '((:heading-number . (lambda (ctx) (getf ctx :default-number)))
      (:heading-name . (lambda (ctx) (getf ctx :default-name)))
      (:heading-label . (lambda (ctx)
                          (if (= (getf ctx :level) 1)
                              (format "第 ~a 章 " (getf ctx :number))
                              (format "~a " (getf ctx :number))))))
    :cross-references '((:figure :format "图 ~d.~d" :scope :chapter :chapter-level 1)
                   (:table :format "表 ~d.~d" :scope :chapter :chapter-level 1)
                   (:code :format "代码 ~d" :scope :document)
                   (:equation :format "式 (~d)" :scope :document))
    :citation '(:style :author-year :sort :alphabetical)
    :toc '(:depth 2)
    :title-page '(:fields (:title :subtitle :author :date :edition))
    :includes '(:levels (1) :relative-to :document)
    :exports '((:latex :class "book" :include t)
               (:html :tag "book"))
    :capabilities '(:book.outline :book.include)
    :commands '(:insert-chapter :insert-section :insert-subsection
                :update-toc :insert-title-page)))

(register-book-style)
