;;;; 页面往返 helper：只在已经加载 eikonal.base/page/eikon 的测试里加载。
;;;; （test-support.lisp 本身在系统加载前就会读，不能引用这些包。）

(defun load-text (text)
  (with-input-from-string (in (modern-page-text text))
    (eikonal.base:load-document-from-stream in)))

(defun write-document-text (document)
  (let ((document (if (typep document 'eikonal.page:document)
                      (eikonal.eikon:eikon-document-from-page document)
                      document)))
    (with-output-to-string (out)
      (eikonal.eikon:write-eikon-document-to-stream document out))))
