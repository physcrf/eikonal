;;; 文件读写的审计（不开窗，只碰临时目录）。
;;;
;;;   sbcl --non-interactive --load check-file-io.lisp
;;;
;;; 前半是核心那一层（eikonal.base 的 file-io.lisp）：「改没改」、页面与元素、写出去的
;;; 形式、以及**载入**（读就是跑）。后半是落到真文件上的那一层（eikonal.editor.base 的
;;; READ-PATH-INTO-BUFFER / WRITE-BUFFER-TO-PATH 与 MAKE-FILE-BUFFER）：按后缀分派、
;;; UTF-8、filepath。
;;;
;;; `.eikon` 是**可执行文件**：这里也要就着这一点验 —— `(load "x.eikon")` 跑完给出页面。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  ;; `.eikon` 的格式由 eikon 包注册；核心自己不再认识后缀。
  (ql:quickload "eikonal.eikon" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))
(defun make-buffer (text)
  "一块装着 TEXT 的缓冲区（换行由 cluffer 断行，跟打字一个样）。"
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) text)
    buffer))

(defun buffer-of-document (elements)
  "把 ELEMENTS 插进一块新缓冲区（界面层的 INSERT-DOCUMENT 走的就是它）。"
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (eikonal.editor.base:insert-document buffer elements)
    buffer))

(defun document-string (buffer)
  "把 BUFFER 写成 .eikon 的那串文本（不开真文件，但走的是同一条路）。"
  (with-output-to-string (stream)
    (eikonal.base:write-document-to-stream buffer stream)))

(defun page-source (body &optional (requires ""))
  "给一段页面正文补上 EF1 的 v1 头；已有头就原样返回。"
  (if (search "eikonal-version:" body)
      body
      (format nil ";;; eikonal-version: 1~%;;; eikonal-requires: ~a~%~a"
              requires body)))

(defun load-string (string)
  "把 STRING 当成一个 v1 .eikon 载入（不开真文件，但走的是同一条路）。"
  (with-input-from-string (stream (page-source string))
    (eikonal.base:load-document-from-stream stream)))

(defun file-string (path)
  "PATH 上的文本，一整个字符串（按 UTF-8 读）。"
  (uiop:read-file-string path :external-format :utf-8))

(defun write-file-string (string path)
  "把 STRING 原样写进 PATH（UTF-8）—— 手写一个文件给载入用。"
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create :external-format :utf-8)
    (write-string string out))
  path)

(defmacro signals-error (name expression &optional needle)
  "跑 EXPRESSION，断言它报错（NEEDLE 给了就还要在消息里找得到）。"
  (let ((condition (gensym "CONDITION")))
    `(let ((,condition
             (handler-case (progn ,expression nil)
               (error (condition) (princ-to-string condition)))))
       (check ,name
              (and ,condition ,@(when needle `((search ,needle ,condition))))
              (format nil "~a" ,condition)))))

;;; ---------------------------------------------------------------------------
;;; 1. 正文与「改没改」
;;; ---------------------------------------------------------------------------

(defparameter *buffer* (make-buffer (format nil "abc~%def~%")))
(check "正文取出来就是打进去的那些（行间补换行）"
       (string= (format nil "abc~%def~%") (eikonal.base:buffer-text *buffer*))
       (format nil "~s" (eikonal.base:buffer-text *buffer*)))
(check "没跟盘打过交道的缓冲区算「有改动」" (eikonal.base:buffer-modified-p *buffer*))
(eikonal.base:note-buffer-saved *buffer*)
(check "记下「盘上就是现在这份」之后不算有改动"
       (not (eikonal.base:buffer-modified-p *buffer*)))
(eikonal.text.editing:insert-items (eikonal.text.editing:point *buffer*) "x")
(check "再动一下又算有改动" (eikonal.base:buffer-modified-p *buffer*))

(let ((empty (eikonal.base:make-empty-standard-buffer)))
  (check "空缓冲区的正文是空串" (string= "" (eikonal.base:buffer-text empty)))
  (check "空缓冲区还没有元素" (null (eikonal.base:document-of-buffer empty))))

;;; ---------------------------------------------------------------------------
;;; 2. 哪些文件是 eikonal 文档
;;; ---------------------------------------------------------------------------

(check ".eikon 是 eikonal 文档" (eikonal.base:document-file-p #p"/tmp/a.eikon"))
(check ".eik 后缀已退役" (not (eikonal.base:document-file-p #p"/tmp/a.eik")))
(check "后缀不分大小写" (eikonal.base:document-file-p #p"/tmp/a.EIKON"))
(check ".eik 大小写变体也已退役" (not (eikonal.base:document-file-p #p"/tmp/a.EIK")))
(check "别的后缀不是" (not (eikonal.base:document-file-p #p"/tmp/a.txt")))
(check "没有后缀的不是" (not (eikonal.base:document-file-p #p"/tmp/README")))
(check "目录 pathname 也不是" (not (eikonal.base:document-file-p #p"/tmp/eikonal-file-io-audit/")))

;;; ---------------------------------------------------------------------------
;;; 3. 缓冲区 → 元素 → 可运行的形式
;;; ---------------------------------------------------------------------------

(check "元素：相邻的字符并成一段，行间是 :LINE"
       (equal (eikonal.base:document-of-buffer *buffer*)
              (list "abc" :line "def" :line "x"))
       (format nil "~s" (eikonal.base:document-of-buffer *buffer*)))

(check "页面的形式是 (DOCUMENT 元素…)，头一个符号带包名"
       (let ((form (eikonal.base:document-form (eikonal.base:document-of-buffer *buffer*))))
         (and (equal (first form) 'eikonal.base:document)
              (equal (rest form) (list "abc" :line "def" :line "x"))))
       (format nil "~s" (eikonal.base:document-form
                         (eikonal.base:document-of-buffer *buffer*))))

(let* ((buffer (make-buffer (format nil "第一行~%第二行~%")))
       (text (document-string buffer)))
  (check "写出去的 .eikon 是一份可运行的 Lisp（头是 EIKONAL.BASE:DOCUMENT）"
         (and (search "(eikonal.base:document" text) (search ":line" text))
         (format nil "~s" text))
  (check "写出去的都是数据，没有打印不出来的东西"
         (null (search "#<" text))
         (format nil "~s" text))
  (check "载入回来是一块一模一样的缓冲区"
         (string= (eikonal.base:buffer-text buffer)
                  (eikonal.base:buffer-text
                   (buffer-of-document (eikonal.base:document-elements (load-string text))))))
  (check "空缓冲区写出去载回来还是空"
         (null (eikonal.base:document-elements
                (load-string (document-string (eikonal.base:make-empty-standard-buffer)))))))

;;; ---------------------------------------------------------------------------
;;; 4. 载入：读就是跑
;;; ---------------------------------------------------------------------------

(let ((page (load-string "(eikonal.base:document \"一\" :line \"二\")")))
  (check "载入得到的是一个页面（DOCUMENT 的实例）"
         (typep page 'eikonal.base:document)
         (format nil "~s" page))
  (check "页面里的元素就是文件里写的那些"
         (equal (eikonal.base:document-elements page) (list "一" :line "二"))
         (format nil "~s" (eikonal.base:document-elements page))))

(check "可以先有别的东西，取最后一个形式的值当页面"
       (equal (eikonal.base:document-elements
               (load-string "(defparameter *audit-x* 1) (eikonal.base:document \"x\")"))
              '("x")))

(signals-error "空文件载入不出来（说得出它是空的）" (load-string "") "空")
(check "未登记的操作符作为整页：变成只读占位，不执行"
       (let ((page (load-string "(+ 1 2)")))
         (and (typep page 'eikonal.base:document)
              (eikonal.base:document-read-only-p page)
              (typep (first (eikonal.base:document-elements page))
                     'eikonal.document:placeholder-object))))
(signals-error "只写了一个字符串（自求值，但不是页面）也报错"
               (load-string "\"只是一句话\"")
               "不是一个页面")
(check "页面里不存在的函数变成局部占位，页面照常打开"
       (let* ((page (load-string
                     "(eikonal.base:document \"a\" (没有这个函数 1))"))
              (placeholder (second (eikonal.base:document-elements page))))
         (and (typep placeholder 'eikonal.document:placeholder-object)
              (eikonal.document:placeholder-object-source placeholder))))

;;; ---------------------------------------------------------------------------
;;; 5. 纯文本写不出来行内对象
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "abc")))
  (eikonal.text.editing:insert-item (eikonal.text.editing:point buffer) :不是字符)
  (signals-error "纯文本遇到不是字符的对象就报错"
                 (with-output-to-string (stream)
                   (eikonal.base:write-buffer-to-stream buffer stream))
                 "纯文本"))

;;; ---------------------------------------------------------------------------
;;; 6. 落到真文件上：按后缀分派
;;; ---------------------------------------------------------------------------
;;;
;;; 这里走的是界面层那两个入口（READ-PATH-INTO-BUFFER / WRITE-BUFFER-TO-PATH）与
;;; 「打开一个文件造的标签页」（MAKE-FILE-BUFFER）。**filepath 是这一节的要害**：读、
;;; 「改没改」、C-x C-s 存回哪儿，全都照它认这块缓冲区是哪个文件的（合成按键那次探针
;;; 抓到过漏设它的后果：文件读进来了，可它看起来还是个没落过盘的临时缓冲区）。

(defparameter *dir* #p"/tmp/eikonal-file-io-audit/")
(ensure-directories-exist *dir*)

(let* ((path (merge-pathnames "plain.txt" *dir*))
       (buffer (make-buffer (format nil "盘上的第一行~%盘上的第二行~%"))))
  (eikonal.editor.base::write-buffer-to-path buffer path)
  (check "写盘之后 filepath 记着那条路径"
         (equal (namestring path)
                (namestring (eikonal.esclados.buffer:filepath buffer))))
  (check "写盘之后不算有改动" (not (eikonal.base:buffer-modified-p buffer)))
  (check "写盘之后的正文与盘上那份一致"
         (string= (eikonal.base:buffer-text buffer) (file-string path)))
  (let ((again (eikonal.base:make-empty-standard-buffer)))
    (eikonal.editor.base::read-path-into-buffer again path)
    (check "读回来的正文与写出去的一模一样"
           (string= (eikonal.base:buffer-text buffer)
                    (eikonal.base:buffer-text again)))
    (check "刚读进来的缓冲区不算有改动" (not (eikonal.base:buffer-modified-p again)))
    (eikonal.text.editing:insert-items (eikonal.text.editing:point again) "改一下")
    (check "读进来之后改了，就又有改动了" (eikonal.base:buffer-modified-p again)))
  ;; 「C-M-O 打开一个文件」造的那块标签页：filepath、正文、改动三样都要对。
  ;; FRAME 传 NIL：这里没有真窗口，名字就按原名取（见 UNIQUE-BUFFER-NAME）。
  (let* ((object (eikonal.base:make-object path :kind :file))
         (tab (eikonal.editor.base::make-file-buffer object nil)))
    (check "打开文件造的标签页：filepath 记着那个文件、正文是盘上那份、不算有改动"
           (and (equal (namestring path)
                       (namestring (eikonal.esclados.buffer:filepath tab)))
                (string= (eikonal.base:buffer-text buffer)
                         (eikonal.base:buffer-text tab))
                (not (eikonal.base:buffer-modified-p tab)))
           (format nil "~s / ~s"
                   (eikonal.esclados.buffer:filepath tab)
                   (eikonal.base:buffer-text tab)))
    (check "打开文件造的标签页名字是文件名"
           (string= "plain.txt" (eikonal.esclados.utils:name tab))
           (format nil "~s" (eikonal.esclados.utils:name tab)))
    (check "纯文本标签页用 document 存储（text-buffer）"
           (typep tab 'eikonal.base:text-buffer)
           (format nil "~s" (type-of tab)))))

;;; 无模式、无后缀的文件（未知后缀也一样）：:TEXT 一律用 text-buffer。
(let* ((path (merge-pathnames "notes-no-mode" *dir*))
       (text (format nil "plain~%notes~%")))
  (write-file-string text path)
  (let* ((object (eikonal.base:make-object path :kind :file))
         (buffer (eikonal.editor.base::make-file-buffer object nil)))
    (check "无后缀/无模式文本文件也用 text-buffer"
           (typep buffer 'eikonal.base:text-buffer)
           (format nil "~s" (type-of buffer)))
    (check "无后缀文件的正文读对了"
           (string= (eikonal.base:buffer-text buffer) text)
           (format nil "~s" (eikonal.base:buffer-text buffer)))))

;;; text-buffer 也要走「大小写替换」与「发给 AI 的正文」这两条命令/聊天路径。
(let ((buffer (eikonal.base:make-text-buffer-from-string "abc def")))
  (check "text-buffer 的 buffer-ai-text 给原文"
         (string= (eikonal.editor.base::buffer-ai-text buffer) "abc def")
         (format nil "~s" (eikonal.editor.base::buffer-ai-text buffer)))
  (check "text-buffer 上 apply-editor-text-edit 能替换"
         (string= (eikonal.editor.base::apply-editor-text-edit buffer "abc" "ABC")
                  "ABC def")
         (format nil "~s" (eikonal.base:buffer-text buffer)))
  (check "text-buffer 替换后正文正确"
         (string= (eikonal.base:buffer-text buffer) "ABC def")
         (format nil "~s" (eikonal.base:buffer-text buffer))))

;;; C-k / M-d 在 text-buffer 上的区间端点（line / word 单位）。
(let ((buffer (eikonal.base:make-text-buffer-from-string
               (format nil "one two~%three~%"))))
  (let ((range (eikonal.editor.base::deletion-range
                buffer eikonal.text.editing:semi-line :forward)))
    (eikonal.editor.base::delete-document-range buffer range)
    (check "text-buffer 的 C-k 删到行尾"
           (string= (eikonal.base:buffer-text buffer) (format nil "~%three~%"))
           (format nil "~s" (eikonal.base:buffer-text buffer)))))

(let ((buffer (eikonal.base:make-text-buffer-from-string "one two")))
  (let ((range (eikonal.editor.base::deletion-range
                buffer eikonal.text.editing:word :forward)))
    (eikonal.editor.base::delete-document-range buffer range)
    (check "text-buffer 的 M-d 删掉一个词"
           (string= (eikonal.base:buffer-text buffer) " two")
           (format nil "~s" (eikonal.base:buffer-text buffer)))))

(let ((buffer (eikonal.base:make-text-buffer-from-string "one two")))
  (eikonal.text.editing:move-cursor-to-line
   (eikonal.text.editing:point buffer) 0 7)
  (let ((range (eikonal.editor.base::deletion-range
                buffer eikonal.text.editing:word :backward)))
    (eikonal.editor.base::delete-document-range buffer range)
    (check "text-buffer 的 M-BS 删掉前一个词"
           (string= (eikonal.base:buffer-text buffer) "one ")
           (format nil "~s" (eikonal.base:buffer-text buffer)))))

;;; M-e / C-down 的句、段单位（text-buffer）。
(let ((buffer (eikonal.base:make-text-buffer-from-string "One. Two.")))
  (let ((range (eikonal.editor.base::deletion-range
                buffer eikonal.text.editing:sentence :forward)))
    (eikonal.editor.base::delete-document-range buffer range)
    (check "text-buffer 的 M-e 删掉一句"
           (string= (eikonal.base:buffer-text buffer) " Two.")
           (format nil "~s" (eikonal.base:buffer-text buffer)))))

(let ((buffer (eikonal.base:make-text-buffer-from-string
               (format nil "para one~%~%para two~%~%"))))
  (let ((range (eikonal.editor.base::deletion-range
                buffer eikonal.text.editing:paragraph :forward)))
    (eikonal.editor.base::delete-document-range buffer range)
    (check "text-buffer 的 C-down 删掉一段"
           (string= (eikonal.base:buffer-text buffer)
                    (format nil "~%~%para two~%~%"))
           (format nil "~s" (eikonal.base:buffer-text buffer)))))

(let ((buffer (eikonal.base:make-text-buffer-from-string "all of it")))
  (let ((range (eikonal.editor.base::deletion-range
                buffer eikonal.text.editing:buffer :forward)))
    (eikonal.editor.base::delete-document-range buffer range)
    (check "text-buffer 的整缓冲区单位删空"
           (string= (eikonal.base:buffer-text buffer) "")
           (format nil "~s" (eikonal.base:buffer-text buffer)))))

;;; 命令边界在**当前缓冲区**上开着事务时，读盘到**另一块**新缓冲区不能撞跨文档
;;; 守卫（DS1 P3：打开文件也是命令）。CALL-WITH-BUFFER-READ-EDITS 负责挂起外层事务。
(let* ((path (merge-pathnames "nested-read.txt" *dir*))
       (text (format nil "nested~%read~%"))
       (outer (eikonal.base:make-text-buffer-from-string "")))
  (write-file-string text path)
  (eikonal.document:with-document-transaction (outer)
    (let ((inner (eikonal.base:make-text-buffer-from-string "")))
      (eikonal.editor.base::read-path-into-buffer inner path)
      (check "外层事务开着时，读盘到另一块缓冲区不撞跨文档守卫"
             (string= (eikonal.base:buffer-text inner) text)
             (format nil "~s" (eikonal.base:buffer-text inner))))))

;;; ---------------------------------------------------------------------------
;;; 6b. TEXT-BUFFER 走同一套文件入口（DS1 P3）
;;; ---------------------------------------------------------------------------

(let* ((path (merge-pathnames "text-buffer.txt" *dir*))
       (text (format nil "第一行~%第二行~%"))
       (buffer (eikonal.base:make-text-buffer-from-string "")))
  (write-file-string text path)
  (eikonal.editor.base::read-path-into-buffer buffer path)
  (check "text-buffer：读盘后正文一致"
         (string= (eikonal.base:buffer-text buffer) text)
         (format nil "got=~s" (eikonal.base:buffer-text buffer)))
  (check "text-buffer：读盘后不算有改动"
         (not (eikonal.base:buffer-modified-p buffer)) "")
  (check "text-buffer：file-format 是 :text"
         (eq (eikonal.base:buffer-file-format buffer) :text) "")
  (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) "改")
  (check "text-buffer：编辑后有改动"
         (eikonal.base:buffer-modified-p buffer) "")
  (eikonal.editor.base::write-buffer-to-path buffer path)
  (check "text-buffer：写盘后 filepath 记着路径"
         (equal (namestring path)
                (namestring (eikonal.editor.base::buffer-filepath buffer)))
         "")
  (check "text-buffer：写盘后不算有改动"
         (not (eikonal.base:buffer-modified-p buffer)) "")
  (check "text-buffer：盘上正文是编辑后的"
         (string= (file-string path) (eikonal.base:buffer-text buffer)) "")
  (let ((again (eikonal.base:make-text-buffer-from-string "")))
    (eikonal.editor.base::read-path-into-buffer again path)
    (check "text-buffer：再读回来与写出去的一致"
           (string= (eikonal.base:buffer-text buffer)
                    (eikonal.base:buffer-text again))
           "")))

(let* ((path (merge-pathnames "doc.eikon" *dir*))
       (buffer (make-buffer (format nil "文档的正文~%第二行~%"))))
  (eikonal.editor.base::write-buffer-to-path buffer path)
  (check "写出来的 .eikon 头一行是说明、正文是可运行的形式"
         (and (search "eikonal 文档" (file-string path))
              (search "(eikonal.base:document" (file-string path)))
         (format nil "~s" (file-string path)))
  (check "反正它是一份能跑的 Lisp：CL 的 LOAD 直接跑它不出错"
         (progn (load path) t)
         (format nil "~s" (file-string path)))
  (let ((page (eikonal.base:load-document path)))
    (check "LOAD-DOCUMENT 载入并**返回页面**（载入运行，拿到一个 Lisp 对象）"
           (typep page 'eikonal.base:document)
           (format nil "~s" page))
    (check "页面里的正文与写出去的缓冲区一致"
           (string= (eikonal.base:buffer-text buffer)
                    (eikonal.base:buffer-text
                     (buffer-of-document (eikonal.base:document-elements page))))
           (format nil "~s" (eikonal.base:document-elements page))))
  (let ((again (eikonal.base:make-empty-standard-buffer)))
    (eikonal.editor.base::read-path-into-buffer again path)
    (check ".eikon 读回来的正文与原来一模一样"
           (string= (eikonal.base:buffer-text buffer)
                    (eikonal.base:buffer-text again)))
    (check ".eikon 读回来的页面形式也一模一样"
           (equal (eikonal.base:document-form (eikonal.base:document-of-buffer buffer))
                  (eikonal.base:document-form (eikonal.base:document-of-buffer again))))
    (check "读进来的 .eikon 不算有改动" (not (eikonal.base:buffer-modified-p again)))))

(let ((path (merge-pathnames "literal.eikon" *dir*)))
  ;; 手打一个页面文件：没有编译器参与，就是一个 Lisp 形式（这正说明格式是普通 Lisp）。
  (write-file-string
   (page-source "(eikonal.base:document \"手写的\" :line \"第二行\")")
   path)
  (check "手写一个页面文件也能载入（它就是一个 Lisp 形式）"
         (let ((page (eikonal.base:load-document path)))
           (and (typep page 'eikonal.base:document)
                (equal (eikonal.base:document-elements page) '("手写的" :line "第二行"))))
         (format nil "~s" (file-string path))))

(let ((path #p"/tmp/eikonal-audit-runtime-ro.txt"))
  (with-open-file (out path :direction :output :if-exists :supersede)
    (write-string "x" out))
  (sb-posix:chmod path #o644)
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (setf (eikonal.esclados.buffer:filepath buffer) path)
    (eikonal.editor.base::read-path-into-buffer buffer path)
    (sb-posix:chmod path #o444)
    (eikonal.editor.base::refresh-buffer-read-only buffer)
    (check "运行期权限变化后同步只读"
           (eikonal.base:buffer-read-only-p buffer)))
  (sb-posix:chmod path #o644)
  (delete-file path))

(let ((path #p"/tmp/eikonal-audit-readonly.txt"))
  (with-open-file (out path :direction :output :if-exists :supersede)
    (write-string "readonly" out))
  (sb-posix:chmod path #o444)
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (eikonal.editor.base::read-path-into-buffer buffer path)
    (check "chmod -w 的文件打开成只读"
           (and (eikonal.base:buffer-read-only-p buffer)
                (string= "readonly" (eikonal.base:buffer-text buffer)))))
  (sb-posix:chmod path #o644)
  (delete-file path))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.editor.base:insert-document buffer (list "只读文档"))
  (setf (eikonal.base:buffer-read-only-p buffer) t)
  (let* ((text (with-output-to-string (stream)
                 (eikonal.base:write-document-to-stream buffer stream)))
         (page (with-input-from-string (stream text)
                 (eikonal.base:load-document-from-stream stream))))
    (check "只读状态写进 .eikon 并读回"
           (and (search "eikonal-read-only: t" text)
                (eikonal.base:document-read-only-p page))
           text)))

;;; ---------------------------------------------------------------------------
;;; 7. 原子保存：权限位与符号链接
;;; ---------------------------------------------------------------------------
;;;
;;; 临时文件 + rename 的副作用：新文件用默认 umask 的权限，原文件的 0600 会变成 0644
;;; （秘密文件对同机其他用户可读）；目标是符号链接时，链接会被普通文件替换，指向的
;;; 文件反而不动。CALL-WITH-ATOMIC-OUTPUT-FILE 两件都处理：先解析 truename，再沿用原
;;; mode。缓冲区保存与 tree document 保存都走它。

(flet ((mode-of (path)
         (logand #o777
                 (sb-posix:stat-mode (sb-posix:stat (namestring path)))))
       (link-p (path)
         (eql #o120000
              (logand #o170000
                      (sb-posix:stat-mode (sb-posix:lstat (namestring path)))))))
  (let* ((path (merge-pathnames "secret.txt" *dir*))
         (buffer (make-buffer "秘密")))
    (with-open-file (out path :direction :output :if-exists :supersede)
      (write-string "旧内容" out))
    (sb-posix:chmod path #o600)
    (eikonal.editor.base::write-buffer-to-path buffer path)
    (check "保存保留 0600 权限"
           (= #o600 (mode-of path))
           (format nil "~o" (mode-of path)))
    (check "保存后正文是新的"
           (string= "秘密" (file-string path))
           (file-string path)))
  (let* ((target (merge-pathnames "linked-target.txt" *dir*))
         (link (merge-pathnames "linked.txt" *dir*))
         (buffer (make-buffer "通过链接保存")))
    (with-open-file (out target :direction :output :if-exists :supersede)
      (write-string "旧内容" out))
    (when (or (probe-file link) (ignore-errors (sb-posix:lstat (namestring link))))
      (delete-file link))
    (sb-posix:symlink (namestring target) (namestring link))
    (eikonal.editor.base::write-buffer-to-path buffer link)
    (check "保存符号链接：链接还在"
           (link-p link))
    (check "保存符号链接：更新的是链接指向的文件"
           (string= "通过链接保存" (file-string target))
           (file-string target))
    (delete-file link)
    (delete-file target))
  ;; 直接验共用助手：失败时旧文件不动、临时文件不留下。
  (let ((path (merge-pathnames "atomic.txt" *dir*)))
    (with-open-file (out path :direction :output :if-exists :supersede)
      (write-string "旧内容" out))
    (handler-case
        (eikonal.base:call-with-atomic-output-file
         path (lambda (out) (write-string "半截" out) (error "写失败")))
      (error () nil))
    (check "原子写失败时旧文件不动"
           (string= "旧内容" (file-string path))
           (file-string path))
    (check "原子写失败时不留临时文件"
           (null (directory (merge-pathnames ".*.save-*.tmp" *dir*)))))
  ;; 只读目录里保存：写临时文件就失败，错误必须抛出来而不是静默成功。
  (let* ((dir (merge-pathnames "readonly-dir/" *dir*))
         (path (merge-pathnames "f.txt" dir)))
    (ensure-directories-exist path)
    (with-open-file (out path :direction :output :if-exists :supersede)
      (write-string "旧" out))
    (sb-posix:chmod (namestring dir) #o555)
    (unwind-protect
         (check "只读目录里保存报错而不是静默失败"
                (handler-case
                    (progn
                      (eikonal.base:call-with-atomic-output-file
                       path (lambda (out) (write-string "新" out)))
                      nil)
                  (error () t)))
      (sb-posix:chmod (namestring dir) #o755))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
