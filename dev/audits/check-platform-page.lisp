;;; 产物观察：PDF 页 → PNG 的审计。
;;;
;;;   sbcl --non-interactive --load check-platform-page.lisp
;;;
;;; 用 eikonal.pdf 自带写出的一页 PDF，验证 platform-render-page：
;;; 路径存在、是有效 PNG、页号越界报错。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t)
  (ql:quickload "eikonal.pdf" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

(defun png-p (path)
  (when (probe-file path)
    (handler-case
        (with-open-file (in path :direction :input :element-type '(unsigned-byte 8))
          (let ((head (make-array 8 :element-type '(unsigned-byte 8) :initial-element 0)))
            (read-sequence head in)
            (equalp head #(137 80 78 71 13 10 26 10))))
      (error () nil))))

(let* ((pdf-path (merge-pathnames "eikonal-platform-page-audit.pdf"
                                  (uiop:temporary-directory)))
       (pdf:*pdf-cache-directory*
         (merge-pathnames "eikonal-platform-page-audit-cache/"
                          (uiop:temporary-directory)))
       (document (eikonal.document:make-text-document "Hello platform page."))
       (pages (pdf:write-text-pdf pdf-path document)))
  (check "写出一页 PDF" (>= pages 1) (format nil "~d" pages))
  (let ((page (eikonal.api:platform-render-page pdf-path 1)))
    (check "platform-render-page 返回存在的 PNG"
           (and page (probe-file (getf page :path)))
           (and page (getf page :path)))
    (check "渲染结果有 PNG 签名"
           (and page (png-p (getf page :path)))
           (and page (getf page :path)))
    (check "页号在结果里回传" (and page (= 1 (getf page :page)))))
  (check "PDF 在项目目录下可渲染"
         (handler-case
             (progn (eikonal.api:platform-render-page pdf-path 1
                                                      :root (uiop:temporary-directory))
                    t)
           (error () nil)))
  (check "PDF 不在项目目录下被拒"
         (handler-case
             (progn (eikonal.api:platform-render-page pdf-path 1
                                                      :root "/tmp/not-the-project/")
                    nil)
           (error () t)))
  (check "页号越界报错"
         (handler-case
             (progn (eikonal.api:platform-render-page pdf-path 99) nil)
           (error () t)))
  (check "DPI 非正报错"
         (handler-case
             (progn (eikonal.api:platform-render-page pdf-path 1 :dpi 0) nil)
           (error () t)))
  (check "页号 0 / 非整数在 core 就被拒（provider 之前）"
         (and (handler-case
                  (progn (eikonal.api:platform-render-page pdf-path 0) nil)
                (error () t))
              (handler-case
                  (progn (eikonal.api:platform-render-page pdf-path "1") nil)
                (error () t))))
  ;; 未保存缓冲区（没有文件路径）时，模型调用不能拿到 NIL root 让围栏 fail-open。
  (check "没有页面文件时围栏根回退到 cwd"
         (let ((root (eikonal.editor.base::platform-page-root nil)))
           (and root (uiop:absolute-pathname-p root)))
         (format nil "~s" (eikonal.editor.base::platform-page-root nil)))
  (ignore-errors (delete-file pdf-path)))

(unless (report-audit :label "产物页面")
  (uiop:quit 1))
(format t "~&@@@ PLATFORM-PAGE-OK~%")
(finish-output)
