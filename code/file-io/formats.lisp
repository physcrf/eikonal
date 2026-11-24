;;; 文件后缀 → 外部表示的注册表（PB1 Phase C：file-io 域的第一块真实定义）。
(cl:in-package #:eikonal.file-io)

(defparameter +document-file-type+ "eikon"
  "默认文档后缀的建议名；真正的后缀 → 格式映射在 `*DOCUMENT-FORMATS*`。

核心不注册任何具体后缀：`.eikon` 由 `eikonal.eikon` 包登记。这个变量只给
「新文件建议什么名字」用，不参与分派。")

(defparameter +document-format-version+ 1
  "页面格式版本：EF1 的 v1（真 reader + 页头 + 白名单 + 占位）。")

(defvar *file-formats* '()
  "后缀（不带点，小写）→ 外部表示。

`:DOCUMENT` 是注册的页面格式（由 `REGISTER-DOCUMENT-FORMAT` 自动登记），`:TEXT` 是
UTF-8 纯文本，没登记的后缀也按纯文本。扩展可以 `REGISTER-FILE-FORMAT` 一种新的容器/
二进制格式；真正的读写在界面层的 FILES.LISP，那里按这里给出的格式分派，不再写死
`(if document ...)`。核心自己不再登记 `.eikon`。")

(defun register-file-format (types format)
  "把后缀 TYPES（字符串或列表）登记成 FORMAT，返回 FORMAT。

登记是**覆盖**的：同一个后缀后登记的赢。格式本身怎么读写由界面层按 FORMAT 分派。"
  (dolist (type (if (listp types) types (list types)) format)
    (let ((key (string-downcase (string-left-trim "." (string type)))))
      (setf *file-formats*
            (acons key format (remove key *file-formats* :key #'car :test #'equal)))))
  format)

(defun unregister-file-format (types)
  "摘掉后缀 TYPES 的格式关联，返回摘掉的条数。"
  (let ((keys (mapcar (lambda (type)
                        (string-downcase (string-left-trim "." (string type))))
                      (if (listp types) types (list types))))
        (before (length *file-formats*)))
    (setf *file-formats*
          (remove-if (lambda (pair) (member (car pair) keys :test #'equal))
                     *file-formats*))
    (- before (length *file-formats*))))

(defun file-format-for-path (path)
  "PATH 按后缀该用哪种外部表示；没登记就是 `:TEXT`。

最长后缀先赢（`x.tar.gz` 不会被 `gz` 反压），规则与文件类型关联一致。"
  (let* ((name (if path (string-downcase (file-namestring path)) ""))
         (best nil)
         (best-length -1))
    (when (plusp (length name))
      (dolist (pair *file-formats* (or best :text))
        (let ((suffix (concatenate 'string "." (car pair))))
          (when (and (> (length suffix) best-length)
                     (<= (length suffix) (length name))
                     (string= name suffix
                              :start1 (- (length name) (length suffix))))
            (setf best (cdr pair)
                  best-length (length suffix))))))))

(defun document-file-p (path)
  "PATH 是不是一个已注册的页面文档（后缀不分大小写）。

只看名字，不碰磁盘 —— 该不该读、该不该写都由它决定，所以打不开文件时也要问得出来。
核心不注册具体后缀；`.eikon` 是否算页面由 `eikonal.eikon` 包决定。"
  (eq (file-format-for-path path) :document))
