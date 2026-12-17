;;; BK1 P1：style 注册表/契约、页头字段持久化、generic style、未知 style 只读。
;;;
;;;   sbcl --non-interactive --load check-eikon-style.lisp
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.eikon.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.image")
  (asdf:load-system "eikonal.eikon.generic"))

(load (merge-pathnames "test-support.lisp" *tests-directory*))
(load (merge-pathnames "page-test-support.lisp" *tests-directory*))

(defparameter *dir* (merge-pathnames "eikonal-eikon-style/"
                                     (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun write-file (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
    (write-string text out))
  path)

(defun page-text (&rest lines)
  (format nil "~{~a~%~}" lines))

;;; ---------------------------------------------------------------------------
;;; 1. 注册表与契约
;;; ---------------------------------------------------------------------------

(check "generic 已登记"
       (not (null (eikonal.eikon:find-eikon-style "generic"))))
(check "内核 plain 回退已登记"
       (not (null (eikonal.eikon:find-eikon-style "plain"))))
(check "generic 契约自检通过"
       (null (eikonal.eikon:check-style-conformance "generic"))
       (format nil "~s" (eikonal.eikon:check-style-conformance "generic")))
(check "plain 契约自检通过"
       (null (eikonal.eikon:check-style-conformance "plain")))
(check "generic 有 6 个层级"
       (= 6 (length (eikonal.eikon:eikon-style-levels
                     (eikonal.eikon:find-eikon-style "generic")))))
(check "generic 编号 3 级是 ~d.~d.~d"
       (string= "~d.~d.~d"
                (second (assoc 3 (eikonal.eikon:eikon-style-numbering
                                  (eikonal.eikon:find-eikon-style "generic"))))))
(check "numeric style 段首缩进为 2 字号"
       (= 2 (getf (eikonal.eikon:eikon-style-page
                   (eikonal.eikon:find-eikon-style "numeric"))
                  :paragraph-first-indent)))
(check "generic style 默认不缩进"
       (null (getf (eikonal.eikon:eikon-style-page
                    (eikonal.eikon:find-eikon-style "generic"))
                   :paragraph-first-indent)))

(let ((bad (eikonal.eikon:define-eikon-style
               "bad-page-indent-test"
             :extends "generic"
             :page '(:paragraph-first-indent -1))))
  (check "负的段首缩进被契约自检抓出来"
         (let ((issues (eikonal.eikon:check-style-conformance bad)))
           (and issues (plusp (length issues)))))
  (eikonal.eikon:unregister-eikon-style "bad-page-indent-test"))

(let ((bad (eikonal.eikon:define-eikon-style
               "bad-numbering-test"
             :numbering '((1 "~d.~d"))
             :toc '(:depth 2))))
  (check "错误编号被契约自检抓出来"
         (let ((issues (eikonal.eikon:check-style-conformance bad)))
           (and issues (plusp (length issues)))))
  (eikonal.eikon:unregister-eikon-style "bad-numbering-test"))

(handler-case
    (progn (eikonal.eikon:define-eikon-style "bad-contract-test" :contract 99)
           (check "不支持的契约版本报错" nil))
  (error () (check "不支持的契约版本报错" t)))

;;; 继承：只写差异，其余从 generic 拿。
(let ((style (eikonal.eikon:define-eikon-style
                 "test-thesis"
               :extends "generic"
               :toc '(:depth 2))))
  (check "继承拿到父 style 的层级"
         (= 6 (length (eikonal.eikon:eikon-style-levels style))))
  (check "继承可覆盖 TOC 深度"
         (= 2 (getf (eikonal.eikon:eikon-style-toc style) :depth)))
  (check "继承后契约自检通过"
         (null (eikonal.eikon:check-style-conformance style)))
  (eikonal.eikon:unregister-eikon-style "test-thesis"))

;;; ---------------------------------------------------------------------------
;;; 2. 页头字段 round-trip（已知 + 未知）
;;; ---------------------------------------------------------------------------

(defun count-substring (needle haystack)
  (loop with start = 0
        for position = (search needle haystack :start2 start)
        while position
        count 1
        do (setf start (+ position (length needle)))))

(defparameter *fields-path*
  (write-file (merge-pathnames "fields.eikon" *dir*)
              (page-text
               "(preamble :version 1 :requires () :style :generic"
               "          :title \"The Book\" :author \"Ada\" :future \"keep-me\")"
               "(document \"body\")")))

(let* ((document (eikonal.eikon:eikon-document-load *fields-path*))
       (text (write-document-text document)))
  (check "页头 style 进 document"
         (string= "generic" (eikonal.eikon:eikon-document-style-name document)))
  (check "已知字段可读"
         (and (string= "The Book"
                       (eikonal.eikon:eikon-document-field document "eikonal-title"))
              (string= "Ada"
                       (eikonal.eikon:eikon-document-field document "eikonal-author"))))
  (check "未知字段原样保留在 document"
         (string= "keep-me"
                  (eikonal.eikon:eikon-document-field document "eikonal-future")))
  (check "保存把 style/title/author/未知字段写进导言（PF1.4）"
         (and (search ":style :generic" text)
              (search ":title \"The Book\"" text)
              (search ":author \"Ada\"" text)
              (search ":future \"keep-me\"" text)))
  (check "style 只写一次"
         (= 1 (count-substring ":style " text))))

;; 改字段后再存：新值写回，旧值不残留。
(let* ((document (eikonal.eikon:eikon-document-load *fields-path*))
       (text (progn
               (setf (eikonal.eikon:eikon-document-field document "eikonal-title")
                     "Second Edition")
               (write-document-text document))))
  (check "改过的字段写新值"
         (and (search ":title \"Second Edition\"" text)
              (not (search ":title \"The Book\"" text)))))

;;; 没有 style 的页：按 generic 解释，保存规范写入。
(let* ((path (write-file (merge-pathnames "no-style.eikon" *dir*)
                         (page-text "(preamble :version 1 :requires ())"
                                    "(document \"old\")")))
       (document (eikonal.eikon:eikon-document-load path))
       (text (write-document-text document)))
  (check "无 style 页按 generic 解释"
         (string= "generic" (eikonal.eikon:eikon-document-style-name document)))
  (check "无 style 页保存写入 :style :generic"
         (search ":style :generic" text)))

;;; ---------------------------------------------------------------------------
;;; 3. 未知 style：只读打开、头不变
;;; ---------------------------------------------------------------------------

(defparameter *unknown-path*
  (write-file (merge-pathnames "unknown-style.eikon" *dir*)
              (page-text
               "(preamble :version 1 :requires () :style :book-not-loaded :title \"Future\")"
               "(document \"future\")")))

(let ((document (eikonal.eikon:eikon-document-load *unknown-path*)))
  (check "未知 style 只读打开"
         (eikonal.base:tree-document-read-only-p document))
  (check "记录 style 缺失"
         (eikonal.eikon:eikon-document-style-missing-p document))
  (check "style 名仍是页面声明的"
         (string= "book-not-loaded"
                  (eikonal.eikon:eikon-document-style-name document)))
  (check "未知 style 的字段不丢"
         (string= "Future"
                  (eikonal.eikon:eikon-document-field document "eikonal-title")))
  (let ((before (uiop:read-file-string *unknown-path*)))
    (handler-case
        (progn (eikonal.base:tree-document-save document) (check "未知 style 拒绝保存" nil))
      (error () (check "未知 style 拒绝保存" t)))
    (check "拒绝保存后文件逐字不变"
           (string= before (uiop:read-file-string *unknown-path*)))))

;;; ---------------------------------------------------------------------------
;;; 4. 命令登记
;;; ---------------------------------------------------------------------------

(check "eikon-load-style 在 M-x 里"
       (not (null (eikonal.editor.api:find-command-by-name
                   "eikon-load-style" 'eikonal.editor.api:global-table))))

(unless (report-audit :label "style 检查")
  (uiop:quit 1))
