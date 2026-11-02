;;; xref 的数据层：引用扫描（已加载系统 + 九个同级包）与 M-, 的回跳栈。
;;;
;;; 从 HELP-DATA.LISP 拆出来（LF1 ratchet）：help-data 的定义数到 27，超过 25；
;;; 这里只放「查引用/记位置」的数据函数，渲染与命令仍在 HELP-TOPICS / XREF。
;;;
;;; 只扫**当前 image 已加载系统**的源文件（ASDF 组件）与九个同级包的 .lisp/.asd：
;;; 正好是这份代码自己认识的文件，不含 _reference/、dist/ 与没装进来的第三方代码。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; xref：引用扫描
;;;
;;; 只扫**当前 image 已加载系统**的源文件（ASDF 组件）：正好是这份代码自己认识的
;;; 文件，不含 _reference/、dist/ 与没装进来的包。定义跳转见 XREF.LISP；这里只出数据。
;;; ---------------------------------------------------------------------------

(defparameter *help-xref-limit* 400
  "一次引用查询最多报多少条（防大文件刷屏）。")

(defun help-xref-source-files ()
  "当前 image 里已加载系统的 Lisp 源文件（去重、排序）。"
  (let ((files '()))
    (labels ((walk (component)
               (when (typep component 'asdf:cl-source-file)
                 (let ((path (ignore-errors (asdf:component-pathname component))))
                   (when (and path (probe-file path))
                     (pushnew (truename path) files :test #'equal))))
               (when (typep component 'asdf:module)
                 (dolist (child (ignore-errors (asdf:component-children component)))
                   (walk child)))))
      (dolist (name (asdf:already-loaded-systems))
        (ignore-errors (walk (asdf:find-system name nil)))))
    (sort files #'string< :key #'namestring)))

;;; --- 工作区里的九个包（未加载时也能查到引用） --------------------------------

(defun help-xref-checkout-root ()
  "eikonal checkout 根：从 ASDF 的系统源目录往上三级（与 PLATFORM-EIKONAL-ROOT 同口径）。"
  (let ((dir (ignore-errors (asdf:system-source-directory "eikonal.editor"))))
    (when dir
      (uiop:pathname-parent-directory-pathname
       (uiop:pathname-parent-directory-pathname
        (uiop:pathname-parent-directory-pathname dir))))))

(defun help-xref-package-directories ()
  "同级 checkout 里九个包的目录（eikonal.pdf 等）；不存在的跳过。"
  (let ((root (help-xref-checkout-root)))
    (when root
      (let ((workspace (uiop:pathname-parent-directory-pathname root)))
        (loop for name in '("eikonal.pdf" "eikonal.eikon" "eikonal.smex"
                            "eikonal.markdown" "eikonal.link" "eikonal.ebib"
                            "eikonal.latex" "eikonal.math" "eikonal.image")
              for dir = (merge-pathnames (concatenate 'string name "/") workspace)
              when (uiop:directory-exists-p dir)
                collect dir)))))

(defun help-xref-package-files ()
  "九个包目录下的 .lisp/.asd（跳过 dist/ 与隐藏目录）；包没 checkout 时给空表。"
  (let ((files '()))
    (dolist (dir (help-xref-package-directories))
      (dolist (pattern '("**/*.lisp" "**/*.asd"))
        (dolist (path (ignore-errors (directory (merge-pathnames pattern dir))))
          (unless (or (uiop:directory-pathname-p path)
                      (search "/dist/" (namestring path))
                      (search "/.git/" (namestring path)))
            (pushnew (truename path) files :test #'equal)))))
    (sort files #'string< :key #'namestring)))

(defun help-xref-symbol-char-p (char)
  "符号名里会出现的字符（用来判 token 边界；不追求和 reader 完全一致）。"
  (or (alphanumericp char)
      (find char "-+*/<>=!?%&_^~.")))

(defun help-xref-line-positions (line name)
  "NAME 在 LINE 里作为独立符号 token 出现的列（0 起）。"
  (let ((lower (string-downcase line))
        (needle (string-downcase name))
        (name-length (length (string-downcase name)))
        (positions '())
        (start 0))
    (loop
      (let ((pos (search needle lower :start2 start)))
        (unless pos (return))
        (let ((before (and (plusp pos) (char lower (1- pos))))
              (after (and (< (+ pos name-length) (length lower))
                          (char lower (+ pos name-length)))))
          (unless (or (and before (help-xref-symbol-char-p before))
                      (and after (help-xref-symbol-char-p after)))
            (push pos positions)))
        (setf start (1+ pos))))
    (nreverse positions)))

(defun help-xref-references (symbol &key (limit *help-xref-limit*)
                                        (include-packages nil))
  "SYMBOL 的引用：((路径 行号 行文本) ...)，最多 LIMIT 条。

  INCLUDE-PACKAGES 为真时也扫同级 checkout 里的九个包（未加载的包也能查到）。"
  (let ((name (symbol-name symbol))
        (hits '())
        (count 0)
        (files (help-xref-source-files)))
    (when include-packages
      (setf files (sort (remove-duplicates (append files (help-xref-package-files))
                                           :test #'equal)
                        #'string< :key #'namestring)))
    (dolist (path files (nreverse hits))
      (when (< count limit)
        (ignore-errors
          (with-open-file (in path :external-format :utf-8)
            (loop for line = (read-line in nil nil)
                  for number from 1
                  while (and line (< count limit))
                  do (when (help-xref-line-positions line name)
                       (push (list path number line) hits)
                       (incf count)))))))))

;;; ---------------------------------------------------------------------------
;;; xref：回跳栈（M-,）
;;;
;;; 跳定义/引用之前把当前缓冲区与光标位置记下来（Emacs 的 xref marker stack）。
;;; 只存行/列，不存 point 对象：point 会随编辑移动，行/列更接近「我原来在哪」。
;;; ---------------------------------------------------------------------------

(defparameter *help-xref-position-stack* '()
  "跳转前的位置栈：((缓冲区 行 列) ...)，行/列 0 起；新的在前，最多 64 条。")

(defun help-xref-push-position (buffer point)
  "把 BUFFER 的 POINT 位置记进回跳栈；BUFFER/POINT 缺一个就什么都不做。"
  (when (and buffer point)
    (let ((line (ignore-errors (eikonal.cluffer:line-number point)))
          (column (ignore-errors (eikonal.cluffer:cursor-position point))))
      (when (and line column)
        (push (list buffer line column) *help-xref-position-stack*)
        (when (> (length *help-xref-position-stack*) 64)
          (setf *help-xref-position-stack*
                (subseq *help-xref-position-stack* 0 64))))))
  buffer)

(defun help-xref-pop-position ()
  "弹出回跳栈顶：返回 (VALUES 缓冲区 行 列)；空栈三项都是 NIL。"
  (let ((entry (pop *help-xref-position-stack*)))
    (values (first entry) (second entry) (third entry))))
