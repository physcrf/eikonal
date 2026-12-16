;;; 检查：PF1.0 页面命名空间与数据表自求值。
;;;
;;;   sbcl --non-interactive --load dev/checks/check-page-namespace.lisp
;;;
;;; 钉住四件事：
;;;   1. `:attributes (:level 1)` 这条活 bug 不再以 `The function :LEVEL is
;;;      undefined.` 失败；`(:level 1)` / `("eikonal.image")` 是数据；
;;;   2. 无前缀读：核心词汇（document/block/…）与 requires 声明 provider
;;;      的登记操作符，都能不写包前缀；
;;;   3. 限定名读仍然工作；
;;;   4. 两个 provider 登记同名不同符号 -> PAGE-OPERATOR-CONFLICT。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun load-page-text (text)
  (eikonal.file-io:load-document-from-stream
   (make-string-input-stream text)))

(defun page-header (requires)
  (format nil "(preamble :version 1 :requires (~{~s~^ ~}))~%"
          (if (zerop (length requires))
              '()
              (uiop:split-string requires :separator '(#\Space #\Tab)))))

;;; ---------------------------------------------------------------------------
;;; 1. 数据表自求值（PF1.0 的前置）
;;; ---------------------------------------------------------------------------

(check "(:level 1) 是数据，不是调用 :LEVEL"
       (equal '(:level 1) (eikonal.page:eval-page-form '(:level 1)))
       (format nil "~s" (eikonal.page:eval-page-form '(:level 1))))
(check "(\"eikonal.image\") 是数据，不是调用字符串"
       (equal '("eikonal.image") (eikonal.page:eval-page-form '("eikonal.image")))
       (format nil "~s" (eikonal.page:eval-page-form '("eikonal.image"))))
(check "未知符号开头的表仍然是占位，不会被当成数据"
       (typep (eikonal.page:eval-page-form '(sprctum 1))
              'eikonal.document:placeholder-object))

;;; ---------------------------------------------------------------------------
;;; 2. `:attributes (:level 1)` 页面能载入
;;; ---------------------------------------------------------------------------

(let* ((text (concatenate 'string
                          (page-header "")
                          "(document (block :heading (list \"T\") :attributes (:level 1)))"))
       (page (load-page-text text))
       (block (first (eikonal.page:document-elements page))))
  (check "带 :attributes (:level 1) 的页面载入成 document"
         (typep page 'eikonal.page:document)
         (format nil "~s" page))
  (check "页面不是只读占位"
         (not (eikonal.page:document-read-only-p page)))
  (check "块属性原样保留 (:level 1)"
         (equal '(:level 1) (getf (rest block) :attributes))
         (format nil "~s" (getf (rest block) :attributes))))

;;; ---------------------------------------------------------------------------
;;; 3. 无前缀读：核心词汇 + provider 操作符
;;; ---------------------------------------------------------------------------

(let* ((text (concatenate 'string
                          (page-header "eikonal.hyperlink")
                          "(document (make-inline-object (link \"label\" \"https://example.com\")))"))
       (page (load-page-text text)))
  (check "无前缀核心词汇 + requires provider 操作符读成页面"
         (and (typep page 'eikonal.page:document)
              (not (eikonal.page:document-read-only-p page)))
         (format nil "~s ~s" page
                 (and (typep page 'eikonal.page:document)
                      (eikonal.page:document-read-only-p page))))

;;; 4. 限定名读仍然工作（旧 .eikon 写法）
(let* ((text (concatenate 'string
                          (page-header "eikonal.hyperlink")
                          "(eikonal.page:document (eikonal.document:make-inline-object (link \"label\" \"https://example.com\")))"))
       (page (load-page-text text)))
  (check "限定名页面仍然打开且不是只读"
         (and (typep page 'eikonal.page:document)
              (not (eikonal.page:document-read-only-p page)))
         (format nil "~s" page)))

;;; ---------------------------------------------------------------------------
;;; 5. 两个 provider 登记同名不同符号
;;; ---------------------------------------------------------------------------

(defun make-fake-provider (package-name provider function-name)
  (let* ((package (make-package package-name :use '()))
         (symbol (intern function-name package)))
    (export symbol package)
    (setf (symbol-function symbol) (lambda (&rest arguments)
                                     (declare (ignore arguments))
                                     nil))
    (eikonal.page:define-page-operator
     symbol :provider provider
     :documentation "check-page-namespace fixture")
    (values package symbol)))

(let ((a-package nil) (b-package nil)
      (a-symbol nil) (b-symbol nil))
  (unwind-protect
       (progn
         (multiple-value-setq (a-package a-symbol)
           (make-fake-provider "EIKONAL.PAGE.NS.CHECK.A"
                               "eikonal.page.ns.check.a" "SAME-NAME"))
         (multiple-value-setq (b-package b-symbol)
           (make-fake-provider "EIKONAL.PAGE.NS.CHECK.B"
                               "eikonal.page.ns.check.b" "SAME-NAME"))
         (check "两个 provider 的同名操作符 -> page-operator-conflict"
                (handler-case
                    (progn
                      (eikonal.page:make-page-namespace
                       '("eikonal.page.ns.check.a" "eikonal.page.ns.check.b"))
                      nil)
                  (eikonal.page:page-operator-conflict (condition)
                    (let ((providers
                            (eikonal.page:page-operator-conflict-providers
                             condition)))
                      (and (member "eikonal.page.ns.check.a" providers
                                   :test #'string-equal)
                           (member "eikonal.page.ns.check.b" providers
                                   :test #'string-equal))))
                  (error () nil)))))
    (when a-symbol (remhash a-symbol eikonal.page::*page-operators*))
    (when b-symbol (remhash b-symbol eikonal.page::*page-operators*))
    (when a-package (ignore-errors (delete-package a-package)))
    (when b-package (ignore-errors (delete-package b-package)))))

;;; ---------------------------------------------------------------------------
;;; 6. 未加载 provider 的无前缀操作符不会提供 :load-provider
;;; ---------------------------------------------------------------------------

;; 正文里的无前缀符号会 intern 到页面包，解释器不知道它属于哪个 provider。
;; 此时 :load-provider 无法加载任何东西，若自动恢复选中它就会无限重试
;; （crash-4006378065：控制栈耗尽）。
(let* ((text (concatenate 'string
                          (page-header "eikonal.nosuch")
                          "(document (nosuch-operator 1))"))
       (restart-names '())
       (page nil))
  (handler-bind ((error
                   (lambda (condition)
                     (setf restart-names
                           (loop for restart in (compute-restarts condition)
                                 for name = (restart-name restart)
                                 when (member name '(:load-provider :open-with-foreign))
                                   collect name)))))
    (setf page (load-page-text text)))
  (check "未加载 provider 的无前缀操作符不提供 :load-provider"
         (and (member :open-with-foreign restart-names)
              (not (member :load-provider restart-names)))
         (format nil "~s" restart-names))
  (check "无前缀未登记操作符落占位、页面只读"
         (and (eikonal.page:document-read-only-p page)
              (typep (first (eikonal.page:document-elements page))
                     'eikonal.document:placeholder-object))
         (format nil "~s" (eikonal.page:document-elements page))))

(report-audit :label "页面命名空间")
(unless *check-runner-active*
  (uiop:quit (if (zerop *failures*) 0 1)))
