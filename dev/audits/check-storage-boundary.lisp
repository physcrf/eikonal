;;; 审计：DS1 P3/P4 的存储边界（Cluffer 只能缩，不能扩散）。
;;;
;;;   sbcl --non-interactive --load check-storage-boundary.lisp
;;;
;;; P3 之后，用户能打开/编辑的纯文本（:TEXT）全部走 text-buffer；对象页面/Markdown
;;; 走 tree document。剩下的 Cluffer 只该在：
;;;   - code/base 的 Cluffer adapter/派生重建/原始编辑/片段 这几个后端文件；
;;;   - text-editing 引擎内部（P4 才清）。
;;; 这个审计钉住「GUI 不再直接碰 cluffer」「code/base 的引用只在白名单文件」
;;; 「text-editing 的 c: 引用数不增长」三条，P4 每删一块就把上限往下调。
(cl:in-package #:cl-user)
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(defparameter *root*
  (merge-pathnames "../../" (uiop:pathname-directory-pathname *load-truename*)))

(defun tracked-files (directory)
  (let ((output (uiop:run-program
                 (list "git" "ls-files" directory)
                 :output :string :directory (namestring *root*))))
    (remove-if-not (lambda (name)
                     (or (uiop:string-suffix-p name ".lisp")
                         (uiop:string-suffix-p name ".asd")))
                   (remove "" (uiop:split-string output :separator '(#\Newline))
                           :test #'string=))))

(defun file-text (relative)
  (uiop:read-file-string (merge-pathnames relative *root*)))

(defun count-string (needle text)
  (loop with start = 0
        for position = (search needle text :start2 start)
        while position
        count 1
        do (setf start (1+ position))))

(defun files-with (needle files)
  (remove-if (lambda (relative)
               (zerop (count-string needle (file-text relative))))
             files))

;;; ---------------------------------------------------------------------------
;;; 1. code/gui：零 cluffer: 引用
;;; ---------------------------------------------------------------------------

(let ((offenders (files-with "cluffer:" (tracked-files "code/gui"))))
  (check "GUI 代码不再直接引用 cluffer:" (null offenders)
         (format nil "~s" offenders)))

;;; `buf:` 只允许在文件元数据的 stealth mixin 上（filepath/saved/write-time）。
(let ((offenders (set-difference
                  (files-with "buf:" (tracked-files "code/gui"))
                  '("code/gui/clim-esa/base/esa-buffer.lisp")
                  :test #'string=)))
  (check "GUI 的 buf: 引用只在文件元数据 mixin" (null offenders)
         (format nil "~s" offenders)))

;;; ---------------------------------------------------------------------------
;;; 2. code/base：cluffer: 只在白名单后端文件
;;; ---------------------------------------------------------------------------

(defparameter *base-cluffer-files*
  '("code/base/document-adapter.lisp"
    "code/base/document-edits.lisp"
    "code/base/derived-buffer.lisp"
    "code/base/fragment-buffer.lisp"
    "code/base/file-io.lisp"
    "code/base/file-io-write.lisp"
    ;; P4 要删的类定义本身（mixin 里有 cluffer 的 buffer/line 父类）。
    "code/base/standard-buffer.lisp")
  "P4 删 Cluffer 时要清掉的文件；只减不增。")

(let* ((with-refs (files-with "cluffer:" (tracked-files "code/base")))
       (unexpected (set-difference with-refs *base-cluffer-files*
                                   :test #'string=)))
  (check "code/base 的 cluffer: 引用只在白名单后端文件" (null unexpected)
         (format nil "~s" unexpected))
  (check "白名单文件之外没有 cluffer: 引用"
         (null (set-difference *base-cluffer-files* with-refs :test #'string=))
         (format nil "白名单里已无引用的：~s"
                 (set-difference *base-cluffer-files* with-refs :test #'string=))))

;;; ---------------------------------------------------------------------------
;;; 3. text-editing：c: 引用数只减不增
;;; ---------------------------------------------------------------------------

(defparameter *text-editing-c-refs-limit* 486
  "2026-11-09 P3 收尾时的 c: 引用数；P4 每清一块就往下调。")

(let* ((files (tracked-files "text-editing"))
       (total (loop for relative in files
                    sum (count-string "c:" (file-text relative)))))
  (check "text-editing 的 c: 引用数不超过上限"
         (<= total *text-editing-c-refs-limit*)
         (format nil "现在 ~d，上限 ~d" total *text-editing-c-refs-limit*))
  (format t "~&@@@ text-editing c: 引用 = ~d（上限 ~d）~%"
          total *text-editing-c-refs-limit*))

;;; ---------------------------------------------------------------------------
;;; 4. 生产 GUI 不再创建 standard-buffer（除了 legacy :DOCUMENT 入口）
;;; ---------------------------------------------------------------------------

(let ((offenders (remove "code/gui/clim-esa/files.lisp"
                         (files-with "make-empty-standard-buffer"
                                     (tracked-files "code/gui"))
                         :test #'string=)))
  (check "GUI 创建 standard-buffer 只在 make-file-buffer 的 legacy 入口"
         (null offenders)
         (format nil "~s" offenders)))

(format t "~&@@@ ~d 项，失败 ~d 项~%" *checks* *failures*)
(format t "~&@@@ ~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
