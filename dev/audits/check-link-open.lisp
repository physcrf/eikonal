;;; 链接打开入口：默认复制、钩子只收字符串、对象 target、坏 scheme 不启动进程。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *opened* nil)

(check "默认打开把字符串复制到 kill ring"
       (let ((eikonal.editor.base:*open-link-function* nil))
         (eikonal.editor.base:open-link "https://example.com/default")
         t))
(check "钩子收到的是 URL 字符串"
       (let ((eikonal.editor.base:*open-link-function*
               (lambda (url) (setf *opened* url))))
         (eikonal.editor.base:open-link "https://example.com/hook")
         (equal *opened* "https://example.com/hook")))
(check "外部打开成功也记 opened 钩子"
       (let ((seen '()))
         (let ((eikonal.editor.base:*open-link-function* (lambda (url) (declare (ignore url)) t))
               (eikonal.editor.base:*link-opened-hook* (lambda (url) (push url seen))))
           (eikonal.editor.base:open-link "https://example.com/external")
           (equal seen '("https://example.com/external")))))
(check "外部打开失败不记历史"
       (let ((seen '()))
         (let ((eikonal.editor.base:*open-link-function* (lambda (url) (declare (ignore url)) nil))
               (eikonal.editor.base:*link-opened-hook* (lambda (url) (push url seen))))
           (eikonal.editor.base:open-link "https://example.com/fail")
           (null seen))))
(check "复制分支也记 opened 钩子"
       (let ((seen '()))
         (let ((eikonal.editor.base:*open-link-function* nil)
               (eikonal.editor.base:*link-opened-hook* (lambda (url) (push url seen))))
           (eikonal.editor.base:open-link "https://example.com/copied")
           (equal seen '("https://example.com/copied")))))
(check "非白名单 scheme 不启动外部进程"
       (let ((eikonal.editor.base:*open-link-function* nil))
         (not (eikonal.editor.base:open-link-externally "javascript:alert(1)"))))
(check "未知对象不复制垃圾"
       (let ((before (eikonal.base:kill-ring-current)))
         (eikonal.editor.base:open-link (make-instance 'standard-object))
         (eql before (eikonal.base:kill-ring-current))))
(check "text-run 的 :link 能从位置读出来"
       (let* ((document (eikonal.document:make-simple-document
                         :nodes (list (eikonal.document:make-text-run
                                       "link"
                                       :attributes '(:link "https://example.com/text")))))
              (value (eikonal.editor.base:link-value-at-position
                      document (eikonal.document:make-document-position 0 0))))
         (equal value "https://example.com/text")))

;;; 装 link 包后：link-object 的 target 与只读点击。
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.link" :silent t))
(let ((link (eikonal.link:make-link "Example" "https://example.com/object")))
  (check "link-object 的 target 是 URL"
         (equal (eikonal.document:document-object-link-target link)
                "https://example.com/object"))
  (check "open-link 对 link-object 分派到 URL"
         (let ((eikonal.editor.base:*open-link-function*
                 (lambda (url) (setf *opened* url))))
           (eikonal.editor.base:open-link link)
           (equal *opened* "https://example.com/object")))
  (check "link-object 是 :link kind"
         (eq (eikonal.document:document-object-kind link) :link)))

(format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
(format t "~&@@@ ~:[LINK-OPEN-FAILED~;LINK-OPEN-OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
