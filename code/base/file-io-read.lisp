;;; 读：版本检查、从流/文件载入页面。
;;; 顶层形式扫描见 FILE-IO-SCAN.LISP，缺包占位见 FILE-IO-FOREIGN.LISP。
(cl:in-package #:eikonal.base)


(defun check-document-version (stream)
  "看 STREAM 第一行有没有 `;;; eikonal-version: N`，版本比本程序新就报错。

老文件没有这一行：当作版本 1（它本来就是版本 1 的形状），不打扰。读之前先记下文件位置，
看完把流复位 —— 检查不能吃掉文件里的第一个形式。字符串流与文件流都支持 FILE-POSITION；
不支持的流（管道之类）跳过检查。
"
  (let ((position (ignore-errors (file-position stream)))
        (read-only-p nil))
    (when position
      (unwind-protect
           (loop for line = (read-line stream nil nil)
                 while (and line (plusp (length line)) (char= (char line 0) #\;))
                 do (cond
                      ((search "eikonal-version:" line)
                       (let* ((start (search "eikonal-version:" line))
                              (rest (subseq line (+ start (length "eikonal-version:"))))
                              (end (position-if-not
                                    (lambda (char)
                                      (or (digit-char-p char)
                                          (member char '(#\Space #\Tab))))
                                    rest))
                              (text (string-trim '(#\Space #\Tab)
                                                 (subseq rest 0 end)))
                              (version (ignore-errors (parse-integer text))))
                         (cond ((null version)
                                (warn "~a 的 eikonal-version 读不懂（~s），按版本 1 读。"
                                      line text))
                               ((> version +document-format-version+)
                                (error "这个 .eikon 的格式版本是 ~d，本编辑器只认到 ~d。"
                                       version +document-format-version+)))))
                      ((search "eikonal-read-only:" line)
                       (setf read-only-p t))))
        (ignore-errors (file-position stream position))))
    read-only-p))
(defun load-document-from-stream (stream)
  "从 STREAM 载入一个页面：把流里的形式**一个个求值**，返回最后一个形式的值 ——
它必须是一个页面（DOCUMENT 的实例）。

与 LOAD 一样：`*PACKAGE*` 绑在 CL-USER 上（所以文件里没限定包名的符号落在 CL-USER），
顶层形式照常求值。**读时求值 `#.` 被关掉**（`*READ-EVAL*` NIL）：页面仍可执行函数调用，
但至少不能借 reader 在读取阶段执行代码。与 LOAD 的两点不同：不去找同名编译文件，
也不打印载入日志。

文件跑完给出的不是一个页面就报错 —— 硬塞进缓冲区只会让人以为读成功了。旧格式（头是
`:EIKONAL-DOCUMENT` 的那一份）在这里点名说出来，免得它被当代码跑出一个看不懂的错。"
  (let ((read-only-p (check-document-version stream))
        (*package* (find-package '#:cl-user))
        (*read-eval* nil)
        (value nil)
        (any-p nil))
    ;; 按**顶层形式**读：先截原文，再决定照常 read+eval 还是走缺包占位。这样
    ;; `.eikon` 开头若先 (asdf:load-system "eikonal.link")，后面的形式就能看到真包。
    (loop
      (multiple-value-bind (text eof-p) (%scan-form stream)
        (when eof-p (return))
        (if (%form-needs-foreign-fallback-p text)
            ;; 缺包：只改写 token，原文保存在 FOREIGN-OBJECT 里。
            (setf value (%eval-foreign-form text)
                  any-p t)
            (let ((form (read-from-string text)))
              (when (and (consp form) (eq (first form) :eikonal-document))
                (error "这是旧格式（头是 :EIKONAL-DOCUMENT）：现在的一份 .eikon 是一个~@
                        可运行的页面形式 (eikonal.base:document 元素…)。"))
              (setf value (eval form)
                    any-p t)))))
    (unless any-p
      (error "这个文件是空的：里面没有页面。"))
    (unless (typep value 'document)
      (error "这个文件跑完给出的是 ~s，不是一个页面。~@
              一个 .eikon 的最后那个形式该是 (eikonal.base:document 元素…)。"
             value))
    (when read-only-p
      (setf (document-read-only-p value) t))
    value))

(defun load-document (path)
  "载入 PATH 上的那个页面：**跑它**，返回页面本身。

`.eikon` 是可执行文件，所以这里与 LOAD 一样会执行文件里的代码（`*PACKAGE*` 绑在 CL-USER
上、顶层函数调用照常求值；`#.` 在读阶段被 `*READ-EVAL*` NIL 拒绝）。与 LOAD 的两点不同：
不去找同名编译文件、不打印载入日志 ——
最要紧的是**返回页面本身**（CL 的 LOAD 按标准只回报「加载成功」，SBCL 给的是 T，拿不到
形式的值；要那个值就得自己读一个形式、求值一个形式，那正是这里做的事）。"
  ;; 相对引用（图片路径之类）按文档所在目录解析，而不是按进程 cwd。
  (let ((*load-pathname* path)
        (*default-pathname-defaults* (uiop:pathname-directory-pathname path)))
    (with-open-file (in path :direction :input :external-format :utf-8)
      (load-document-from-stream in))))
