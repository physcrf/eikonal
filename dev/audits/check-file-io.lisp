;;; 文件读写的审计（不开窗，只碰临时目录）。
;;;
;;;   sbcl --non-interactive --load check-file-io.lisp
;;;
;;; 前半是核心那一层（eikonal.base 的 file-io.lisp）：正文怎么取、改没改、文档
;;; （.eik）怎么编解码、读的时候什么不许发生（`#.`）。后半是落到真文件上的那一层
;;; （eikonal.clim.base 的 READ-PATH-INTO-BUFFER / WRITE-BUFFER-TO-PATH）：按后缀
;;; 分派、UTF-8、快照与 filepath。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun make-buffer (text)
  "一块装着 TEXT 的缓冲区（换行由 cluffer 断行，跟打字一个样）。"
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) text)
    buffer))

(defun buffer-of-document (document)
  "把 DOCUMENT 插进一块新缓冲区（界面层的 INSERT-DOCUMENT 走的就是它）。"
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (eikonal.clim.base:insert-document buffer document)
    buffer))

(defun read-string-as-document (string)
  "把 STRING 当成一份 .eik 文件读回来（不开真文件，但走的是同一条路）。"
  (with-input-from-string (stream string)
    (eikonal.base:read-document-from-stream stream)))

(defun document-string (buffer)
  "把 BUFFER 写成 .eik 的字符串（不开真文件，但走的是同一条路）。"
  (with-output-to-string (stream)
    (eikonal.base:write-document-to-stream buffer stream)))

(defun file-string (path)
  "PATH 上的文本，一整个字符串（按 UTF-8 读）。"
  (uiop:read-file-string path :external-format :utf-8))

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

(defparameter *buffer* (make-buffer "abc
def
"))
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
  (check "空缓冲区还没有文档" (null (eikonal.base:document-of-buffer empty))))

;;; ---------------------------------------------------------------------------
;;; 2. 哪些文件是 eikonal 文档
;;; ---------------------------------------------------------------------------

(check ".eik 是 eikonal 文档" (eikonal.base:document-file-p #p"/tmp/a.eik"))
(check "后缀不分大小写" (eikonal.base:document-file-p #p"/tmp/a.EIK"))
(check "别的后缀不是" (not (eikonal.base:document-file-p #p"/tmp/a.txt")))
(check "没有后缀的不是" (not (eikonal.base:document-file-p #p"/tmp/README")))
(check "目录 pathname 也不是" (not (eikonal.base:document-file-p #p"/tmp/eikonal-file-io-audit/")))

;;; ---------------------------------------------------------------------------
;;; 3. 文档：缓冲区 → 一串对象 → 可读形式 → 读回来 → 缓冲区
;;; ---------------------------------------------------------------------------

(check "文档把相邻的字符并成一段，行间是 (:line)"
       (equal (eikonal.base:document-of-buffer *buffer*)
              (list "abc" '(:line) "def" '(:line) "x"))
       (format nil "~s" (eikonal.base:document-of-buffer *buffer*)))

(let* ((buffer (make-buffer (format nil "第一行~%第二行~%")))
       (document (eikonal.base:document-of-buffer buffer))
       (form (eikonal.base:document-form document))
       (back (eikonal.base:document-from-form form)))
  (check "文档的可读形式往返不变" (equal document back) (format nil "~s" form))
  (check "读回来的文档插进缓冲区，正文一模一样"
         (string= (eikonal.base:buffer-text buffer)
                  (eikonal.base:buffer-text (buffer-of-document back)))))

(let* ((buffer (make-buffer "汉字与 λ\n"))
       (text (document-string buffer)))
  (check "写出去的 .eik 是一份带版本头的 S 表达式"
         (and (search ":eikonal-document" text)
              (search ":version 1" text)
              (search "汉字与 λ" text))
         (format nil "~s" text))
  (check "写出去再读回来，正文一模一样"
         (string= "汉字与 λ\n"
                  (eikonal.base:buffer-text
                   (buffer-of-document (read-string-as-document text)))))
  (check "空缓冲区写出去读回来还是空"
         (null (read-string-as-document (document-string (eikonal.base:make-empty-standard-buffer))))))

;;; ---------------------------------------------------------------------------
;;; 4. 读的时候什么不许发生
;;; ---------------------------------------------------------------------------

(signals-error "空文件读不出来（说得出它是空的）"
               (read-string-as-document "")
               "空")
(signals-error "不是 eikonal 文档就报错"
               (read-string-as-document "(hello world)")
               ":EIKONAL-DOCUMENT")
(signals-error "没写版本号就报错"
               (read-string-as-document "(:eikonal-document :document (\"x\"))")
               "版本")
(signals-error "比认识的版本新就报错"
               (read-string-as-document "(:eikonal-document :version 99 :document (\"x\"))")
               "99")
(signals-error ":DOCUMENT 不是一串对象就报错"
               (read-string-as-document "(:eikonal-document :version 1 :document 42)")
               ":DOCUMENT")
(signals-error "认不出来的元素就报错"
               (read-string-as-document "(:eikonal-document :version 1 :document (42))")
               "42")
(signals-error "没登记过的对象标签就报错（消息里点它的名）"
               (read-string-as-document
                "(:eikonal-document :version 1 :document ((:object :eikonal.nope 1)))")
               ":EIKONAL.NOPE")

(defparameter *executed* nil)
(check "文件里的 #. 不会被执行（读的时候就报错）"
       (let ((result (handler-case
                         (progn (read-string-as-document
                                 "(:eikonal-document :version 1
                                   :document (#.(setf *executed* t)))")
                                nil)
                       (error () :refused))))
         (and (eq result :refused) (null *executed*))))

;;; ---------------------------------------------------------------------------
;;; 5. 纯文本写不出来行内对象
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "abc")))
  (eikonal.cluffer:insert-item (eikonal.text.editing:point buffer) :不是字符)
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
  (eikonal.clim.base::write-buffer-to-path buffer path)
  (check "写盘之后 filepath 记着那条路径"
         (equal (namestring path)
                (namestring (eikonal.esclados.buffer:filepath buffer))))
  (check "写盘之后不算有改动" (not (eikonal.base:buffer-modified-p buffer)))
  (check "写盘之后的正文与盘上那份一致"
         (string= (eikonal.base:buffer-text buffer) (file-string path)))
  (let ((again (eikonal.base:make-empty-standard-buffer)))
    (eikonal.clim.base::read-path-into-buffer again path)
    (check "读回来的正文与写出去的一模一样"
           (string= (eikonal.base:buffer-text buffer)
                    (eikonal.base:buffer-text again)))
    (check "刚读进来的缓冲区不算有改动" (not (eikonal.base:buffer-modified-p again)))
    (eikonal.text.editing:insert-items (eikonal.text.editing:point again) "改一下")
    (check "读进来之后改了，就又有改动了" (eikonal.base:buffer-modified-p again)))
  ;; 「C-M-O 打开一个文件」造的那块标签页：filepath、正文、改动三样都要对。
  ;; FRAME 传 NIL：这里没有真窗口，名字就按原名取（见 UNIQUE-BUFFER-NAME）。
  (let* ((object (eikonal.base:make-object path :kind :file))
         (tab (eikonal.clim.base::make-file-buffer object nil)))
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
           (format nil "~s" (eikonal.esclados.utils:name tab)))))

(let* ((path (merge-pathnames "doc.eik" *dir*))
       (buffer (make-buffer (format nil "文档的正文~%第二行~%"))))
  (eikonal.clim.base::write-buffer-to-path buffer path)
  (check "写出来的 .eik 里有版本头与正文"
         (search ":eikonal-document" (file-string path))
         (format nil "~s" (file-string path)))
  (let ((again (eikonal.base:make-empty-standard-buffer)))
    (eikonal.clim.base::read-path-into-buffer again path)
    (check ".eik 读回来的正文与原来一模一样"
           (string= (eikonal.base:buffer-text buffer)
                    (eikonal.base:buffer-text again)))
    (check ".eik 读回来的文档形式也一模一样"
           (equal (eikonal.base:document-form
                   (eikonal.base:document-of-buffer buffer))
                  (eikonal.base:document-form
                   (eikonal.base:document-of-buffer again))))
    (check "读进来的 .eik 不算有改动" (not (eikonal.base:buffer-modified-p again)))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
