;;; 读：页头、真 reader、缺包占位、白名单解释。
;;;
;;; 这是 `.eikon` 唯一的读取实现：没有手写扫描器，也没有预扫描。真 reader 碰到
;;; 缺包时由 PLACEHOLDER.LISP 按需建空壳并重试；读完的每个形式交给
;;; EIKONAL.PAGE:EVAL-PAGE-FORM，未登记的操作符不执行。
(cl:in-package #:eikonal.file-io)

(defun %stream-to-string (stream)
  "把 STREAM 从头读到尾，原样保留换行。页面文件很小，整份读成字符串才能反复
FILE-POSITION 重试（EF1 §6）。"
  (with-output-to-string (out)
    (loop for character = (read-char stream nil nil)
          while character
          do (write-char character out))))

(defun %elements-contain-placeholders-p (elements)
  "页面元素里（含块内）有没有占位对象？有的话页面默认只读。"
  (labels ((contains-p (elements)
             (some (lambda (element)
                     (cond
                       ((typep element 'eikonal.document:placeholder-object) t)
                       ((block-page-element-p element)
                        (contains-p (getf (rest element) :children)))
                       (t nil)))
                   elements)))
    (contains-p elements)))

(defun read-page-forms (string header)
  "按头部声明读 STRING 的正文，返回最后一个形式的值（页面元素或占位）。

每个顶层形式：真 READ（缺包按需建空壳、读完删）→ EVAL-PAGE-FORM。返回
(values value any-p)；空文件 any-p 为 NIL。"
  (eikonal.placeholder:call-with-placeholder-packages
   (lambda ()
     (let* ((page-package (eikonal.page:page-namespace-for-header header))
            (*package* (or page-package (find-package '#:cl-user)))
            (*read-eval* nil)
            (eikonal.page:*page-requires*
              (eikonal.page:page-header-requires header))
            (position (eikonal.page:page-header-body-start header))
            (value nil)
            (any-p nil))
       (loop
         (multiple-value-bind (form end eof-p)
             (eikonal.placeholder:read-form-with-placeholders
              string position (eikonal.page:page-header-requires header)
              :package page-package)
           (when eof-p
             (return (values value any-p)))
           (setf value (eikonal.page:eval-page-form form)
                 any-p t
                 position end)))))))

(defun load-document-from-stream (stream)
  "从 STREAM 载入一个 v1 `.eikon` 页面，返回 DOCUMENT。

1. 读页头（版本必须 1；`eikonal-requires` 必填）；
2. 真 reader 逐形式读，缺包按需建空壳、读完删；
3. 每个形式走 `EVAL-PAGE-FORM` 白名单解释；
4. 最后一个值必须是 DOCUMENT；顶层占位会包成一页只读 document。

页面里出现占位（缺 provider / 未登记操作符 / 运行时失败）时页面仍打开，但默认
只读（EF1 §3.4）；`*PAGE-STRICT*` 时占位直接变错误。"
  (let* ((content (%stream-to-string stream))
         (header (eikonal.page:read-page-header-from-string content)))
    (multiple-value-bind (value any-p)
        (read-page-forms content header)
      (unless any-p
        (error "这个文件是空的：里面没有页面。"))
      (cond
        ((typep value 'eikonal.document:placeholder-object)
         ;; 整页就是一个跑不了的形式：包成只含它的只读 document。
         (setf (eikonal.document:placeholder-object-display value) :block)
         (let ((page (document value)))
           (setf (document-read-only-p page) t
                 (eikonal.page:document-use page)
                 (eikonal.page:page-header-use header)
                 (eikonal.page:document-fields page)
                 (eikonal.page:page-header-fields header))
           page))
        ((typep value 'document)
         (when (or (eikonal.page:page-header-read-only-p header)
                   (%elements-contain-placeholders-p (document-elements value)))
           (setf (document-read-only-p value) t))
         (setf (eikonal.page:document-use value)
               (eikonal.page:page-header-use header)
               (eikonal.page:document-fields value)
               (eikonal.page:page-header-fields header))
         value)
        (t
         (error "这个文件跑完给出的是 ~s，不是一个页面。~@
                 一个 .eikon 的最后那个形式该是 (eikonal.base:document 元素…)。"
                value))))))

(defun load-document (path)
  "载入 PATH 上的 v1 `.eikon` 页面：**解释它**，返回页面本身。

页面不再是一段任意可执行代码：只有登记过的构造器会运行，未登记的调用变成
占位对象。相对引用（图片路径之类）按文档所在目录解析，而不是按进程 cwd。"
  (let ((*load-pathname* path)
        (*default-pathname-defaults* (uiop:pathname-directory-pathname path)))
    (with-open-file (in path :direction :input :external-format :utf-8)
      (load-document-from-stream in))))
