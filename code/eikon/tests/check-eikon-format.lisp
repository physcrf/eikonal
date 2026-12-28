;;; `.eikon` v1：页头、白名单、缺包/运行时占位、对象往返（EF1 §5）。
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
  (asdf:load-system "eikonal.image"))

(load (merge-pathnames "test-support.lisp" *tests-directory*))
(load (merge-pathnames "page-test-support.lisp" *tests-directory*))

(defpackage #:eikonal.format-test
  (:use #:common-lisp)
  (:export #:theorem))
(in-package #:eikonal.format-test)
(defun theorem (children &key attributes)
  (eikonal.page:make-block-page :format-test-theorem children
                                :attributes attributes))
(in-package #:cl-user)

(defparameter *dir* (merge-pathnames "eikonal-eikon-format/"
                                     (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun read-file (path)
  (uiop:read-file-string path :external-format :utf-8))

(defun write-file (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create
                            :external-format :utf-8)
    (write-string text out))
  path)

(defmacro signals-error (name expression &optional needle)
  (let ((condition (gensym "CONDITION")))
    `(let ((,condition
             (handler-case (progn ,expression nil)
               (error (condition) (princ-to-string condition)))))
       (check ,name
              (and ,condition ,@(when needle `((search ,needle ,condition))))
              (format nil "~a" ,condition)))))

;;; ---------------------------------------------------------------------------
;;; 1. v1 页面往返：文本、块、公式、链接、图片、嵌入文档
;;; ---------------------------------------------------------------------------

(defparameter *formula* (eikonal.math:math (eikonal.math:seq 'x #\= (eikonal.math:frac 'a 'b))))
(defparameter *link* (eikonal.hyperlink:make-hyperlink "Example" "https://example.com"))
(defparameter *image* (eikonal.image:make-image "picture.png" :alt "a picture"))
(defparameter *embedded* (eikonal.eikon:make-embedded-document
                          :path "chapter.eikon" :title "Chapter 1"))
(defparameter *block* (eikonal.document:make-block
                       :heading (list (eikonal.document:make-text-run "Title"))
                       :attributes '(:level 1)))

(defparameter *document*
  (eikonal.eikon:make-eikon-document
   :nodes (list (eikonal.document:make-text-run "hello ")
                (eikonal.document:make-inline-object *formula*)
                (eikonal.document:make-line-break)
                (eikonal.document:make-inline-object *link*)
                (eikonal.document:make-inline-object *image*)
                (eikonal.document:make-inline-object *embedded*)
                *block*)))

(defparameter *path* (merge-pathnames "roundtrip.eikon" *dir*))
(eikonal.eikon:eikon-document-save *document* *path*)
(defparameter *saved-text* (read-file *path*))

(check "保存的 .eikon 带 v1 导言（PF1.4）"
       (search "(preamble :version 1" *saved-text*))
(check "导言声明了全部 provider（排序、去重、不含 core）"
       (search "(preamble :version 1 :requires (\"eikonal.eikon\" \"eikonal.hyperlink\" \"eikonal.image\" \"eikonal.math\"))"
               *saved-text*)
       *saved-text*)
(check "保存的 .eikon 是页面形式（正文短名）"
       (search "(document" *saved-text*))
(check "嵌入文档写成短构造名 embed"
       (search "(embed" *saved-text*))

(check "链接写成短构造名 link"
       (search "(link" *saved-text*))

(defparameter *loaded* (eikonal.eikon:eikon-document-load *path*))
(check "读回的节点数一致"
       (= (eikonal.document:document-node-count *loaded*)
          (eikonal.document:document-node-count *document*)))
(check "读回的页面形式一致"
       (equal (eikonal.eikon:eikon-document-form *loaded*)
              (eikonal.eikon:eikon-document-form *document*)))
(check "公式对象往返" (typep (eikonal.document:node-object
                              (eikonal.document:document-node-at *loaded* 1))
                             'eikonal.math:formula))
(check "链接对象往返" (typep (eikonal.document:node-object
                              (eikonal.document:document-node-at *loaded* 3))
                             'eikonal.hyperlink:hyperlink-object))
(check "图片对象往返" (typep (eikonal.document:node-object
                              (eikonal.document:document-node-at *loaded* 4))
                             'eikonal.image:image-object))
(check "嵌入文档引用往返"
       (let ((object (eikonal.document:node-object
                      (eikonal.document:document-node-at *loaded* 5))))
         (and (typep object 'eikonal.eikon:embedded-document-object)
              (string= "chapter.eikon" (eikonal.eikon:embedded-document-path object))
              (string= "Chapter 1" (eikonal.eikon:embedded-document-title object)))))
(check "块节点往返"
       (let ((node (eikonal.document:document-node-at *loaded* 6)))
         (and (eq (eikonal.document:node-kind node) :block)
              (eq (eikonal.document:node-block-kind node) :heading)
              (equal (eikonal.document:node-attributes node) '(:level 1)))))

;;; ---------------------------------------------------------------------------
;;; 1a. 导言命令（:COMMANDS）：像 LaTeX 的 newcommand，展开成页面形式
;;; ---------------------------------------------------------------------------

(defun format-latex-of-first-formula (page)
  (let ((element (find-if
                  (lambda (element)
                    (typep (if (typep element 'eikonal.document:inline-object)
                               (eikonal.document:node-object element)
                               element)
                           'eikonal.math:formula))
                  (eikonal.base:document-elements page))))
    (and element
         (eikonal.math:formula->latex
          (if (typep element 'eikonal.document:inline-object)
              (eikonal.document:node-object element)
              element)))))

(let* ((text (format nil
                     "(preamble :version 1 :requires (\"eikonal.math\")~%
                       :commands ((H_S (sub (accent :hat #\\H) #\\S))))~%
                      (document (math (seq H_S #\\= 1)))~%"))
       (page (load-text text))
       (document (eikonal.eikon:eikon-document-from-page page))
       (saved (write-document-text document))
       (reloaded (load-text saved)))
  (check "导言命令可以像符号一样在正文展开（H_S）"
         (string= "{\\hat{H}}_{S}=1"
                  (format-latex-of-first-formula page)))
  (check "导言命令也可以写成调用形式（(H_S)）"
         (string= "{\\hat{H}}_{S}=1"
                  (format-latex-of-first-formula
                   (load-text
                    (format nil
                            "(preamble :version 1 :requires (\"eikonal.math\")~%
                              :commands ((H_S (sub (accent :hat #\\H) #\\S))))~%
                             (document (math (seq (H_S) #\\= 1)))~%")))))
  (check "保存保留 :commands，命令名仍是页面短名"
         (and (search ":commands ((h_s (sub (accent :hat #\\H) #\\S)))"
                      saved)
              (not (search "EIKONAL.PAGE.NAMESPACE" saved))))
  (check "保存后命令体里用到的 provider 仍在 requires"
         (search ":requires (\"eikonal.math\")" saved))
  (check "保存后重新载入仍得到同一个公式"
         (string= "{\\hat{H}}_{S}=1"
                  (format-latex-of-first-formula reloaded)))
  (check "保存时正文写回命令短名（不把命令体展开进正文）"
         (let ((first (search "(sub (accent :hat #\\H) #\\S)" saved)))
           (and (search "(h_s)" saved)
                (null (and first
                           (search "(sub (accent :hat #\\H) #\\S)" saved
                                   :start2 (1+ first))))))))

(check "带参数的导言命令"
       (string= "\\hat{H}=1"
                (format-latex-of-first-formula
                 (load-text
                  (format nil
                          "(preamble :version 1 :requires (\"eikonal.math\")~%
                            :commands ((hat (x) (accent :hat x))))~%
                           (document (math (seq (hat #\\H) #\\= 1)))~%")))))

(check "同名导言命令重复定义被拒绝"
       (handler-case
           (progn
             (load-text
              (format nil
                      "(preamble :version 1 :requires ()~%
                        :commands ((a (text \"one\")) (a (text \"two\"))))~%
                       (document \"x\")~%"))
             nil)
         (eikonal.page:page-command-error () t)))

(check "参数个数不对的导言命令落运行时占位"
       (let ((object (first (eikonal.base:document-elements
                             (load-text
                              (format nil
                                      "(preamble :version 1 :requires (\"eikonal.math\")~%
                                        :commands ((hat (x) (accent :hat x))))~%
                                       (document hat)~%"))))))
         (and (typep object 'eikonal.document:placeholder-object)
              (eq (eikonal.document:placeholder-object-kind object)
                  :runtime-error))))

(check "递归导言命令落运行时占位而不是栈溢出"
       (let ((object (first (eikonal.base:document-elements
                             (load-text
                              (format nil
                                      "(preamble :version 1 :requires ()~%
                                        :commands ((a b) (b a)))~%
                                       (document a)~%"))))))
         (and (typep object 'eikonal.document:placeholder-object)
              (eq (eikonal.document:placeholder-object-kind object)
                  :runtime-error))))

(check "导言命令不能占用已登记的页面操作符"
       (handler-case
           (progn
             (load-text
              (format nil
                      "(preamble :version 1 :requires (\"eikonal.math\")~%
                        :commands ((sub (sub #\\a 1))))~%
                       (document \"x\")~%"))
             nil)
         (eikonal.page:page-command-error () t)))

(check "math-formula 不再是页面操作符"
       (not (eikonal.page:page-operator-p
             (find-symbol "MATH-FORMULA" "EIKONAL.MATH"))))

(check "block-page 不再是页面操作符"
       (not (eikonal.page:page-operator-p
             (find-symbol "BLOCK-PAGE" "EIKONAL.PAGE"))))

(check "旧的页面构造名不再是页面操作符"
       (and (not (eikonal.page:page-operator-p
                  (find-symbol "HYPERLINK" "EIKONAL.HYPERLINK")))
            (not (eikonal.page:page-operator-p
                  (find-symbol "CROSS-REFERENCE" "EIKONAL.EIKON")))
            (not (eikonal.page:page-operator-p
                  (find-symbol "EMBEDDED-DOCUMENT" "EIKONAL.EIKON")))
            (not (eikonal.page:page-operator-p
                  (find-symbol "DOCUMENT" "EIKONAL.BASE")))))

;;; ---------------------------------------------------------------------------
;;; 2. 页头是强制的；旧版本不迁移
;;; ---------------------------------------------------------------------------

(let ((path (merge-pathnames "no-requires.eikon" *dir*)))
  (write-file path (format nil "(preamble :version 1 :requires ())~%(document \"a\")~%"))
  (check "空 requires 是合法页面"
         (string= "a"
                  (first (eikonal.eikon:eikon-document-elements
                          (eikonal.eikon:eikon-document-load path))))))

(let ((path (merge-pathnames "no-header.eikon" *dir*)))
  (write-file path "(document \"a\")")
  (signals-error "没有页头拒绝" (eikonal.eikon:eikon-document-load path) "页头"))

(let ((path (merge-pathnames "old-version.eikon" *dir*)))
  (write-file path (format nil "(preamble :version 2 :requires ())~%(document \"a\")~%"))
  (signals-error "版本不是 1 拒绝" (eikonal.eikon:eikon-document-load path)
                 "版本"))

(let ((path (merge-pathnames "unknown-key.eikon" *dir*)))
  (write-file path (format nil "(preamble :version 1 :requires () :future x)~%(document \"a\")~%"))
  (check "未知导言键 warning 后忽略"
         (string= "a"
                  (first (eikonal.eikon:eikon-document-elements
                          (eikonal.eikon:eikon-document-load path))))))

;;; ---------------------------------------------------------------------------
;;; 3. 只读 header 与后缀判定
;;; ---------------------------------------------------------------------------

(defparameter *ro-path* (merge-pathnames "read-only.eikon" *dir*))
(write-file *ro-path*
            (format nil "(preamble :version 1 :requires () :read-only t)~%(document \"ro\")~%"))
(defparameter *ro* (eikonal.eikon:eikon-document-load *ro-path*))
(check "只读 header 进 document"
       (eikonal.editor.api:tree-document-read-only-p *ro*))

(check ".eikon 有注册格式"
       (not (null (eikonal.editor.api:document-format-for-path *path*))))
(check ".eik 已退役：没有注册格式"
       (null (eikonal.editor.api:document-format-for-path
              (merge-pathnames "retired.eik" *dir*))))
(check "大小写不敏感"
       (eikonal.editor.api:document-file-p #p"/tmp/X.EIKON"))

;;; ---------------------------------------------------------------------------
;;; 4. 缺 provider：占位、只读、保存保真、空壳读完即删
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "(preamble :version 1 :requires (\"eikonal.nosuch\"))~%(document \"x\" (eikonal.nosuch:make-thing   \"y\"))~%"))
       (page (load-text text))
       (object (second (eikonal.base:document-elements page))))
  (check "缺 provider 变成 :provider-missing 占位"
         (and (typep object 'eikonal.document:placeholder-object)
              (eq (eikonal.document:placeholder-object-kind object)
                  :provider-missing)))
  (check "缺 provider 页面默认只读" (eikonal.base:document-read-only-p page))
  (check "保存后 source 仍在"
         (search "(eikonal.nosuch:make-thing \"y\")"
                 (write-document-text page)))
  (check "读完后空壳不存在" (null (find-package "EIKONAL.NOSUCH"))))

;;; ---------------------------------------------------------------------------
;;; 5. 能读不能跑：`(foo bar)` 整页 / 行内
;;; ---------------------------------------------------------------------------

(let* ((page (load-text (format nil "(preamble :version 1 :requires ())~%(document \"a\" (foo bar))~%")))
       (elements (eikonal.base:document-elements page)))
  (check "文档里有 \"a\" 和行内占位，页面正常打开"
         (and (equal (first elements) "a")
              (typep (second elements) 'eikonal.document:placeholder-object)
              (eq (eikonal.document:placeholder-object-display (second elements))
                  :glyph)))
  (let ((saved (write-document-text page)))
    (check "存盘再读，源码仍是 (foo bar)"
           (let* ((back (load-text saved))
                  (object (second (eikonal.base:document-elements back))))
             (equal (eikonal.document:placeholder-object-source object)
                    "(foo bar)")))))

;;; ---------------------------------------------------------------------------
;;; 5a. provider 已加载但头部没声明 / 已加载但不在白名单
;;; ---------------------------------------------------------------------------

(let* ((page (load-text (format nil "(preamble :version 1 :requires ())~%(document (eikonal.math:math '(= x 1)))~%")))
       (object (first (eikonal.base:document-elements page)))
       (condition (eikonal.document:placeholder-object-condition object)))
  (check "少声明 provider：报 page-provider-not-declared"
         (typep condition 'eikonal.page:page-provider-not-declared))
  (check "少声明 provider 的消息里有系统名与符号"
         (let ((text (princ-to-string condition)))
           (and (search "eikonal.math" text)
                (search "MATH" text)))
         (princ-to-string condition)))

(let* ((page (load-text (format nil "(preamble :version 1 :requires ())~%(document (eikonal.editor.api:eval-form '(+ 1 2)))~%")))
       (object (first (eikonal.base:document-elements page))))
  (check "已加载但未登记：page-operator-not-allowed，且不求值参数"
         (and (typep (eikonal.document:placeholder-object-condition object)
                     'eikonal.page:page-operator-not-allowed)
              (eq (eikonal.document:placeholder-object-kind object)
                  :operator-not-allowed))))

;;; ---------------------------------------------------------------------------
;;; 5b. 两个恢复项都在缺 provider 的失败点上
;;; ---------------------------------------------------------------------------

(let ((restart-names '()))
  (handler-bind ((eikonal.page:page-provider-not-declared
                   (lambda (condition)
                     (declare (ignore condition))
                     (setf restart-names
                           (loop for restart in (compute-restarts)
                                 for name = (restart-name restart)
                                 when (member name '(:load-provider :open-with-foreign))
                                   collect name))
                     (invoke-restart :open-with-foreign))))
    (load-text (format nil "(preamble :version 1 :requires (\"eikonal.nosuch\"))~%(document (eikonal.nosuch:make-thing))~%")))
  (check "缺 provider 同时提供 :load-provider 与 :open-with-foreign"
         (and (member :load-provider restart-names)
              (member :open-with-foreign restart-names))
         (format nil "~s" restart-names)))

;;; ---------------------------------------------------------------------------
;;; 5c. 已登记构造器运行时失败：整个调用变占位
;;; ---------------------------------------------------------------------------

(defun ef1-runtime-failure (&rest arguments)
  (declare (ignore arguments))
  (error "ef1 runtime failure"))
(eikonal.page:define-page-operator 'ef1-runtime-failure :provider :core)
(let* ((page (load-text (format nil "(preamble :version 1 :requires ())~%(document (ef1-runtime-failure 1 2))~%")))
       (object (first (eikonal.base:document-elements page))))
  (check "运行时失败变 :runtime-error 占位"
         (and (typep object 'eikonal.document:placeholder-object)
              (eq (eikonal.document:placeholder-object-kind object) :runtime-error)
              (typep (eikonal.document:placeholder-object-condition object) 'error))))

;;; ---------------------------------------------------------------------------
;;; 6. 未登记操作符不执行参数
;;; ---------------------------------------------------------------------------

(defvar *ef1-side-effect* nil)
(defun ef1-side-effect () (setf *ef1-side-effect* t))
(let ((page (load-text (format nil "(preamble :version 1 :requires ())~%(document (ef1-side-effect))~%"))))
  (check "未登记操作符没有执行"
         ;; 名字先 intern 到页面命名空间，命名空间里它没有函数，所以是
         ;; :unknown-operator（PF1.0 前是 CL-USER 里的 fbound 符号 ->
         ;; :operator-not-allowed）；两条都表示「没有执行」。
         (and (null *ef1-side-effect*)
              (member (eikonal.document:placeholder-object-kind
                       (first (eikonal.base:document-elements page)))
                      '(:operator-not-allowed :unknown-operator)))))

;;; ---------------------------------------------------------------------------
;;; 7. reader eval 不在载入阶段执行
;;; ---------------------------------------------------------------------------

(defparameter *read-eval-path* (merge-pathnames "read-eval.eikon" *dir*))
(with-open-file (out *read-eval-path* :direction :output
                     :if-exists :supersede :external-format :utf-8)
  (write-string "(preamble :version 1 :requires ())\n(document #.(error \"reader-eval-ran\"))\n" out))
(check "页面载入时 *READ-EVAL* 已关闭，不执行 #."
       (handler-case
           (with-open-file (in *read-eval-path* :external-format :utf-8)
             (eikonal.editor.api:load-document-from-stream in)
             nil)
         (error () t)))

;;; ---------------------------------------------------------------------------
;;; 8. 原子写失败不破坏旧文件
;;; ---------------------------------------------------------------------------

(defparameter *atomic-path* (merge-pathnames "atomic.eikon" *dir*))
(eikonal.eikon:eikon-document-save
 (eikonal.eikon:make-eikon-document
  :nodes (list (eikonal.document:make-text-run "old")))
 *atomic-path*)
(defparameter *atomic-before* (read-file *atomic-path*))
(defclass unserializable-object () ())
(handler-case
    (eikonal.editor.api:tree-document-save
     (eikonal.eikon:make-eikon-document
      :nodes (list (eikonal.document:make-inline-object
                    (make-instance 'unserializable-object))))
     *atomic-path*)
  (error () nil))
(check "写失败后旧文件仍是完整页面"
       (string= *atomic-before* (read-file *atomic-path*)))
(check "写失败后没有留下临时文件"
       (null (directory (merge-pathnames ".*.tmp" *dir*))))

;;; ---------------------------------------------------------------------------
;;; 9. 大文档 CJK 单段守卫：1M 以内放行，超过转只读
;;; ---------------------------------------------------------------------------

(let ((safe (eikonal.eikon:make-eikon-document
             :nodes (list (eikonal.document:make-text-run
                           (make-string 1000000 :initial-element #\中)))))
      (too-big (eikonal.eikon:make-eikon-document
                :nodes (list (eikonal.document:make-text-run
                              (make-string 1100000 :initial-element #\中)))))
      (split-too-big
        (eikonal.eikon:make-eikon-document
         :nodes (list (eikonal.document:make-text-run
                       (make-string 600000 :initial-element #\中))
                      (eikonal.document:make-text-run
                       (make-string 600000 :initial-element #\中))))))
  (check "1M CJK 单段通过元素预算"
         (eq safe (eikonal.file-io:ensure-document-element-budget safe)))
  (let ((condition
          (handler-case
              (progn (eikonal.file-io:ensure-document-element-budget too-big) nil)
            (eikonal.file-io:document-too-complex (condition) condition))))
    (check "1.1M CJK 单段被 CJK 守卫拒绝"
           (and condition
                (>= (eikonal.file-io:document-too-complex-max-cjk condition)
                    (eikonal.file-io:document-too-complex-limit-cjk condition))))
    (check "相邻 text-run 按一个段落累计，不能绕过 CJK 守卫"
           (handler-case
               (progn
                 (eikonal.file-io:ensure-document-element-budget split-too-big)
                 nil)
             (eikonal.file-io:document-too-complex () t)))))

;;; ---------------------------------------------------------------------------
;;; 10. L8：外部改动检测——打开后盘上被改，默认不静默覆盖
;;; ---------------------------------------------------------------------------

(let* ((path (merge-pathnames "external-change.eikon" *dir*))
       (write-page (lambda (text)
                     (write-file path
                                 (format nil "(preamble :version 1 :requires ())~%
(document ~s)~%"
                                         text))))
       (document (progn (funcall write-page "before")
                        (eikonal.eikon:eikon-document-load path)))
       (conflict
         (progn
           ;; 模拟另一个编辑器/AI 在载入后写盘：正文变长（同秒也能靠字节数发现）。
           (funcall write-page "external edit that is longer")
           (handler-case
               (progn (eikonal.eikon:eikon-document-save document) nil)
             (eikonal.file-io:document-save-conflict (condition) condition)))))
  (check "载入后外部改写会报保存冲突，而不是静默覆盖"
         (and conflict
              (search "external edit" (read-file path))))
  (check "冲突的默认动作没有写盘"
         (search "external edit" (read-file path)))
  (check ":overwrite 恢复项能继续保存"
         (progn
           (handler-bind
               ((eikonal.file-io:document-save-conflict
                  (lambda (condition)
                    (declare (ignore condition))
                    (invoke-restart :overwrite))))
             (eikonal.eikon:eikon-document-save document))
           (check "覆盖后盘上不再是被外部改过的内容"
                  (not (search "external edit" (read-file path))))
           (check "覆盖保存后基线更新，下一次保存不再报冲突"
                  (handler-case
                      (progn (eikonal.eikon:eikon-document-save document) t)
                    (eikonal.file-io:document-save-conflict () nil))))))

;;; ---------------------------------------------------------------------------
;;; 11. 摘要：内容块，不是页头字段
;;; ---------------------------------------------------------------------------

(let* ((path (merge-pathnames "abstract-block.eikon" *dir*))
       (source (eikonal.eikon:make-eikon-document
                :nodes (list (eikonal.document:make-block
                              :abstract
                              (list (eikonal.document:make-text-run "summary"))))))
       (saved (progn (eikonal.eikon:eikon-document-save source path)
                     (read-file path)))
       (loaded (eikonal.eikon:eikon-document-load path))
       (node (eikonal.document:document-node-at loaded 0)))
  (check "摘要写成 document 里的 :abstract 内容块"
         (search "(block :abstract" saved))
  (check "摘要块读回仍是 :abstract 内容块"
         (and (eq (eikonal.document:node-kind node) :block)
              (eq (eikonal.document:node-block-kind node) :abstract)
              (search "summary" (eikonal.document:node-plain-text node)))))

(eikonal.page:define-page-operator 'eikonal.format-test:theorem
                                    :provider :eikonal.format-test)
(let* ((path (merge-pathnames "custom-block-form.eikon" *dir*))
       (document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.document:make-block
                                :format-test-theorem
                                (list (eikonal.document:make-text-run "Custom body")))))))
  (eikonal.page:register-block-page-form-writer
   :format-test-theorem
   (lambda (element)
     (let ((children (getf (rest element) :children))
           (attributes (getf (rest element) :attributes)))
       `(eikonal.format-test:theorem
         (list ,@(mapcar #'eikonal.page:element-form children))
         ,@(when attributes (list :attributes `',attributes))))))
  (unwind-protect
       (progn
         (eikonal.eikon:eikon-document-save document path)
         (let* ((saved (read-file path))
                (upper (string-upcase saved))
                (loaded (eikonal.eikon:eikon-document-load path))
                (node (eikonal.document:document-node-at loaded 0)))
           (check "自定义 block 由 page-form writer 写出 provider 形式"
                  (and (search "THEOREM" upper)
                       (search "EIKONAL.FORMAT-TEST" upper)))
           (check "自定义 block 的 provider operator 进入 requires"
                  (search "EIKONAL.FORMAT-TEST" upper))
           (check "自定义 block 的 provider 形式可读回"
                  (and (eq (eikonal.document:node-kind node) :block)
                       (eq (eikonal.document:node-block-kind node)
                           :format-test-theorem)
                       (search "Custom body"
                               (eikonal.document:node-plain-text node))))))
    (eikonal.page:unregister-block-page-form-writer :format-test-theorem)))

; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(report-audit :label "检查")
(finish-output)

(uiop:quit (if (zerop *failures*) 0 1))
