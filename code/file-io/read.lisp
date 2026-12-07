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

;;; ---------------------------------------------------------------------------
;;; PF1.1: 第一个形式是 (preamble …)
;;; ---------------------------------------------------------------------------

(defun %page-leading-token (string)
  "STRING 里第一个非空白字符与它的位置；UTF-8 BOM 跳过。"
  (let ((start 0))
    (when (and (plusp (length string)) (char= (char string 0) #\uFEFF))
      (incf start))
    (loop while (and (< start (length string))
                     (member (char string start)
                             '(#\Space #\Tab #\Newline #\Return)
                             :test #'eql))
          do (incf start))
    (values (and (< start (length string)) (char string start)) start)))

(defun %legacy-header-p (content)
  "CONTENT 是不是旧的 `;;;` 注释头页面（PF1.5 前暂时还认）。"
  (let ((head (subseq content 0 (min (length content) 4096))))
    (and (search "eikonal-" head)
         (let ((start 0))
           (loop while (< start (length head))
                 for newline = (position #\Newline head :start start)
                 for end = (or newline (length head))
                 for line = (subseq head start end)
                 do (cond
                      ((zerop (length line))
                       (return nil))
                      ((char= (char line 0) #\;)
                       (when (or (search "eikonal-version" line)
                                 (search "eikonal-autosave" line))
                         (return t))
                       (setf start (if newline (1+ newline) end)))
                      (t (return nil))))))))

(defun %section-kind (symbol)
  "段名符号 -> 规范段名；不是段名给 NIL。

旧页面正文写 `(eikonal.base:document …)`，新页面写 `(document …)`；两种都算
document 段（格式不因为包前缀而改变）。
"
  (cond
    ((eikonal.page::page-section-p symbol) symbol)
    ((and (symbolp symbol)
          (string= (symbol-name symbol) "DOCUMENT")
          (member (symbol-package symbol)
                  (list (find-package "EIKONAL.PAGE")
                        (find-package "EIKONAL.BASE"))
                  :test #'eq))
     (find-symbol "DOCUMENT" "EIKONAL.PAGE"))
    (t nil)))

(defun %read-page-sections (string position package requires)
  "从 POSITION 读正文的段形式，按文件顺序返回列表；校验段名与重复。"
  (let ((sections '())
        (seen '()))
    (loop
      (multiple-value-bind (form end eof-p)
          (eikonal.placeholder:read-form-with-placeholders
           string position requires :package package)
        (when eof-p
          (return (nreverse sections)))
        (setf position end)
        (let ((kind (and (consp form) (%section-kind (first form)))))
          (unless kind
            (error 'eikonal.page:page-form-error :form form))
          (when (member kind seen :test #'eq)
            (error 'eikonal.page:page-form-error :form form))
          (push kind seen)
          (push form sections))))))

(defun %page-metadata (page preamble definitions pagedata)
  "把导言字段、definitions/pagedata 与只读标志装进 PAGE。"
  (setf (eikonal.page:document-fields page)
        (eikonal.page:page-preamble-fields preamble)
        (eikonal.page:document-use page) nil
        (eikonal.page:document-definitions page) definitions
        (eikonal.page:document-pagedata page) pagedata)
  (when (eikonal.page:page-preamble-read-only-p preamble)
    (setf (eikonal.page:document-read-only-p page) t))
  page)

(defun %page-from-sections (preamble sections)
  "按类别求值：definitions -> document（pagedata 留给 PF1.2）。"
  (let ((eikonal.page:*page-definitions* (make-hash-table :test #'eq))
        (eikonal.page:*page-pagedata* (make-hash-table :test #'eq))
        (definitions nil)
        (pagedata nil))
    (let ((pagedata-form
            (find-if (lambda (form)
                       (eq (%section-kind (first form))
                           (find-symbol "PAGEDATA" "EIKONAL.PAGE")))
                     sections)))
      (when pagedata-form
        (setf pagedata (eikonal.page:eval-page-pagedata pagedata-form))))
    (let ((definitions-form
            (find-if (lambda (form)
                       (eq (%section-kind (first form))
                           (find-symbol "DEFINITIONS" "EIKONAL.PAGE")))
                     sections)))
      (when definitions-form
        (setf definitions (eikonal.page:eval-page-definitions definitions-form))))
    (let* ((document-form
           (find-if (lambda (form)
                      (eq (%section-kind (first form))
                          (find-symbol "DOCUMENT" "EIKONAL.PAGE")))
                    sections)))
    (unless document-form
      (error 'eikonal.page:page-form-error
             :form (list 'document)))
    (let ((value (eikonal.page:eval-page-form document-form)))
      (cond
        ((typep value 'eikonal.page:document)
         (when (or (eikonal.page:page-preamble-read-only-p preamble)
                   (%elements-contain-placeholders-p
                    (eikonal.page:document-elements value)))
           (setf (eikonal.page:document-read-only-p value) t))
         (%page-metadata value preamble definitions pagedata))
        ((typep value 'eikonal.document:placeholder-object)
         (setf (eikonal.document:placeholder-object-display value) :block)
         (let ((page (eikonal.page:document value)))
           (setf (eikonal.page:document-read-only-p page) t)
           (%page-metadata page preamble definitions pagedata)))
        (t
         (error "这个页面跑完给出的是 ~s，不是一个页面。" value)))))))

(defun %load-page-with-preamble (content)
  "新格式：先读 `(preamble …)`，再按 requires 建命名空间，最后读四段。"
  (multiple-value-bind (character start) (%page-leading-token content)
    (declare (ignore character))
    (eikonal.placeholder:call-with-placeholder-packages
     (lambda ()
       (let ((package (eikonal.page:make-page-namespace '())))
         (multiple-value-bind (form end eof-p)
             (eikonal.placeholder:read-form-with-placeholders
              content start nil :package package)
           (when eof-p
             (error 'eikonal.page:page-preamble-missing :form "文件是空的"))
           (let ((preamble (eikonal.page:read-page-preamble form)))
             (eikonal.page:import-page-namespace-providers
              package (eikonal.page:page-preamble-requires preamble))
             (let ((eikonal.page:*page-requires*
                     (eikonal.page:page-preamble-requires preamble))
                   ;; EVAL-PAGE-FORM 的占位源码按当前包打印；这里必须还是页面
                   ;; 命名空间，否则 `(foo bar)` 会带上 EIKONAL.PAGE.NAMESPACE 前缀。
                   (*package* package))
               (%page-from-sections
                preamble
                (%read-page-sections content end package
                                     eikonal.page:*page-requires*))))))))))

;;; ---------------------------------------------------------------------------
;;; 旧 `;;;` 头（PF1.5 删）
;;; ---------------------------------------------------------------------------

(defun %load-legacy-page (content)
  "旧格式：三行 `;;;` 头 + 恰好一个形式；PF1.1 起只是过渡读路径。"
  (let* ((header (eikonal.page:read-page-header-from-string content)))
    (multiple-value-bind (value any-p)
        (read-page-forms content header)
      (unless any-p
        (error "这个文件是空的：里面没有页面。"))
      (cond
        ((typep value 'eikonal.document:placeholder-object)
         (setf (eikonal.document:placeholder-object-display value) :block)
         (let ((page (eikonal.page:document value)))
           (setf (eikonal.page:document-read-only-p page) t
                 (eikonal.page:document-use page)
                 (eikonal.page:page-header-use header)
                 (eikonal.page:document-fields page)
                 (eikonal.page:page-header-fields header))
           page))
        ((typep value 'eikonal.page:document)
         (when (or (eikonal.page:page-header-read-only-p header)
                   (%elements-contain-placeholders-p
                    (eikonal.page:document-elements value)))
           (setf (eikonal.page:document-read-only-p value) t))
         (setf (eikonal.page:document-use value)
               (eikonal.page:page-header-use header)
               (eikonal.page:document-fields value)
               (eikonal.page:page-header-fields header))
         value)
        (t
         (error "这个文件跑完给出的是 ~s，不是一个页面。~@
                  第一个形式该是 (preamble :version 1 :requires (…))，~
                  后面跟 (document 元素…)。"
                value))))))

(defun load-document-from-stream (stream)
  "从 STREAM 载入一个 v1 `.eikon` 页面，返回 DOCUMENT。

PF1.1 起第一个顶层形式是 `(preamble :version 1 :requires (…))`；旧的 `;;;`
注释头在 PF1.5 之前暂时仍认。页面里出现占位时页面仍打开、默认只读。"
  (let ((content (%stream-to-string stream)))
    (multiple-value-bind (character start) (%page-leading-token content)
      (declare (ignore start))
      (cond
        ((null character)
         (error 'eikonal.page:page-preamble-missing :form "文件是空的"))
        ((and (eql character #\;) (%legacy-header-p content))
         (%load-legacy-page content))
        ((member character '(#\( #\;))
         (%load-page-with-preamble content))
        (t
         (error 'eikonal.page:page-preamble-missing
                :form (subseq content 0 (min 80 (length content)))))))))

(defun load-document (path)
  "载入 PATH 上的 v1 `.eikon` 页面：**解释它**，返回页面本身。

页面不再是一段任意可执行代码：只有登记过的构造器会运行，未登记的调用变成
占位对象。相对引用（图片路径之类）按文档所在目录解析，而不是按进程 cwd。"
  (let ((*load-pathname* path)
        (*default-pathname-defaults* (uiop:pathname-directory-pathname path)))
    (with-open-file (in path :direction :input :external-format :utf-8)
      (load-document-from-stream in))))
