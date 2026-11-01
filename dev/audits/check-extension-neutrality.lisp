;;; 审计：core 不认具体插件；kind 由插件加载时注册、卸载时撤登记。
;;;
;;;   sbcl --non-interactive --load check-extension-neutrality.lisp
;;;
;;; 这条审计不加载窗口，只验协议边界：
;;;   * core-only 镜像里没有 math/image/link/markdown/eikon 包；
;;;   * focus 的 kind 词汇只剩 :PLAIN-TEXT / :RICH-TEXT / :FOREIGN；
;;;   * 插件加载后自己的 kind 出现在注册表里，卸载后消失；
;;;   * DOCUMENT-OBJECT-DETAILS 有默认实现，core 不再探 math 包。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;;; ---------------------------------------------------------------------------
;;; 1. core-only
;;; ---------------------------------------------------------------------------

(dolist (name '("EIKONAL.MATH" "EIKONAL.IMAGE" "EIKONAL.LINK"
                "EIKONAL.MARKDOWN" "EIKONAL.EIKON"))
  (check (format nil "core-only 镜像里没有 ~a 包" name)
         (null (find-package name))))

(check "core 内置 kind 只有 text/rich-text/foreign"
       (equal (sort (copy-list eikonal.document:*builtin-document-object-kinds*)
                    #'string< :key #'symbol-name)
              '(:foreign :plain-text :rich-text)))

(dolist (kind '(:math-formula :image :link))
  (check (format nil "~a 在插件加载前未登记" kind)
         (not (eikonal.document:document-object-kind-registered-p kind))))

(dolist (kind '(:math :image :link))
  (check (format nil "~a resolver 在插件加载前未注册" kind)
         (null (eikonal.document:inline-resolver kind))))

(check "DOCUMENT-OBJECT-DETAILS 有默认实现"
       (fboundp 'eikonal.document:document-object-details))
(check "默认 details 是 NIL"
       (null (eikonal.document:document-object-details
              (make-instance 'standard-object) :offset 3)))

(check "core 自己定义 heading / strong face"
       (and (eikonal.theme:find-face :heading)
            (eikonal.theme:find-face :strong)))
(check "core-only 下没有 formula / markdown-* face"
       (and (null (eikonal.theme:find-face :formula))
            (null (eikonal.theme:find-face :markdown-heading))
            (null (eikonal.theme:find-face :markdown-body))))
(check "help-title 不依赖 markdown-heading"
       (not (null (eikonal.theme:face-text-style :help-title))))

(check "core-only 没有 :pdf-page 平台 provider"
       (and (null (eikonal.editor.base::find-platform-provider :pdf-page))
            ;; 不能只断言「报错」：那样重新加回一个 (find-package "PDF") 分支也能过。
            ;; 错误必须是「没有注册 :pdf-page provider」这一条。
            (let ((condition
                    (handler-case
                        (progn
                          (eikonal.editor.base::platform-render-page "missing.pdf" 1)
                          nil)
                      (error (c) c))))
              (and condition
                   (search "没有注册 :pdf-page"
                           (princ-to-string condition))))))

;; 源码扫描：core 里不应该再出现按包名找插件的 FIND-PACKAGE。允许列表只有两处
;; 已知的兼容/布局耦合（见 documentation/extension-protocol.md §5.2）。
(flet ((plugin-find-package-line-p (line)
         (and (search "find-package" line :test #'char-equal)
              (some (lambda (name)
                      (search name line :test #'char-equal))
                    '("EIKONAL.MATH" "EIKONAL.IMAGE" "EIKONAL.LINK"
                      "EIKONAL.MARKDOWN" "EIKONAL.PDF" "EIKONAL.EIKON"))))
       (allowed-source-p (path)
         (some (lambda (suffix)
                 (search suffix (namestring path) :test #'char-equal))
               '("typeset-paint.lisp" "document/objects.lisp"))))
  (let ((hits '()))
    (dolist (path (directory (merge-pathnames
                              "../code/**/*.lisp" *load-truename*)))
      (unless (allowed-source-p path)
        (loop for line in (uiop:read-file-lines path)
              for number from 1
              when (plugin-find-package-line-p line)
                do (push (format nil "~a:~d" (file-namestring path) number)
                         hits))))
    (check "core 源码里没有未登记的插件 FIND-PACKAGE"
           (null hits)
           (format nil "~{~a~^, ~}" (reverse hits)))))

;; kind → 能力的映射也归插件：core 不再硬编码 :LINK / :IMAGE。
(defclass audit-neutral-link () ())
(defmethod eikonal.document:document-object-kind ((object audit-neutral-link))
  (declare (ignore object))
  :link)
(check "core 没有 :LINK 的能力映射（由插件登记）"
       (null (eikonal.document:document-object-kind-capability :link)))
(check "未登记能力的 kind 落到 :INLINE.OBJECT"
       (eq (eikonal.base:document-node-capability
            (eikonal.document:make-inline-object
             (make-instance 'audit-neutral-link)))
           :inline.object))

;;; core 的 platform 节点摘要不再出现 math 专用字段；只有对象自己给才有。
(let* ((document (eikonal.document:make-text-document "abc"))
       (node (eikonal.editor.base::platform-node-at document 0 0)))
  (check "platform 节点摘要带通用的 :object-kind"
         (member :object-kind node))
  (check "没有 math 包时没有 :formula-path"
         (not (member :formula-path node))))

;;; ---------------------------------------------------------------------------
;;; 2. 插件加载/卸载
;;; ---------------------------------------------------------------------------

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.package" :silent t))

(load (merge-pathnames "../package-workspace.lisp" *load-truename*))
(setf eikonal.package:*runtime-package-state-file*
      (merge-pathnames "eikonal-audit-extension-state.sexp"
                       (uiop:temporary-directory)))

(handler-bind ((warning #'muffle-warning))
  (load-workspace-package "math"))

(check "math 加载后包存在" (not (null (find-package "EIKONAL.MATH"))))
(check "math 加载后 :math-formula 已登记"
       (eikonal.document:document-object-kind-registered-p :math-formula))
(check "math 加载后 :math resolver 已注册"
       (functionp (eikonal.document:inline-resolver :math)))
(check "math 加载后 formula face 存在"
       (not (null (eikonal.theme:find-face :formula))))
(let ((formula (make-instance 'eikonal.math:formula)))
  (check "formula 回答 :math-formula"
         (eq (eikonal.document:document-object-kind formula) :math-formula)))

(handler-bind ((warning #'muffle-warning))
  (eikonal.package:unload-package "math"))

(check "math 卸载后 :math-formula 撤登记"
       (not (eikonal.document:document-object-kind-registered-p :math-formula)))
(check "math 卸载后 :math resolver 撤登记"
       (null (eikonal.document:inline-resolver :math)))

(handler-bind ((warning #'muffle-warning))
  (load-workspace-package "markdown"))

(check "markdown 加载后 markdown-* face 存在"
       (and (eikonal.theme:find-face :markdown-heading)
            (eikonal.theme:find-face :markdown-strong)
            (eikonal.theme:find-face :markdown-link)))
(check "markdown 卸载后不再往 before-save-hook 里挂自己的函数"
       (handler-case
           (progn
             (eikonal.package:unload-package "markdown")
             (not (member (and (fboundp 'eikonal.markdown::markdown-before-save)
                               (symbol-function 'eikonal.markdown::markdown-before-save))
                          (eikonal.base:hook-functions 'eikonal.base::before-save-hook)
                          :test #'eq)))
         (error () nil)))

;; eikon 的 teardown 以前只撤格式不撤 kind：卸载后 :embedded-document 仍登记着。
(eikonal.package:enable-package "math")
(handler-bind ((warning #'muffle-warning))
  (load-workspace-package "eikon"))
(check "eikon 加载后 :embedded-document 已登记"
       (eikonal.document:document-object-kind-registered-p :embedded-document))
(handler-bind ((warning #'muffle-warning))
  (eikonal.package:unload-package "eikon"))
(check "eikon 卸载后 :embedded-document 撤登记"
       (not (eikonal.document:document-object-kind-registered-p
             :embedded-document)))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(report-audit :label "扩展协议检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ EXTENSION-NEUTRALITY-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ EXTENSION-NEUTRALITY-FAILED~%") (uiop:quit 1)))
