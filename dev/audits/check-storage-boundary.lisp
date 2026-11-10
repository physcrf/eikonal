;;; 审计：DS1 P3/P4 的存储边界（Cluffer 已删，引用只许保持 0）。
;;;
;;;   sbcl --non-interactive --load check-storage-boundary.lisp
;;;
;;; P4 之后，用户能打开/编辑的纯文本（:TEXT）全部走 text-buffer；对象页面/Markdown
;;; 走 tree document。Cluffer 包与 backend 已删，这个审计钉住三条回归线：
;;;   - code/gui 不再直接引用 cluffer: / buf:；
;;;   - code/base 的 cluffer: 引用为 0；
;;;   - text-editing 不再长回 c: 引用（上限 0）。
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

;;; 文件元数据已经是 base:buffer 的槽；`buf:` 只在 buffer-metadata 里做协议转发。
(let ((offenders (set-difference
                  (files-with "buf:" (tracked-files "code/gui"))
                  '("code/gui/clim-esa/base/buffer-metadata.lisp")
                  :test #'string=)))
  (check "GUI 的 buf: 只在 buffer-metadata 协议转发" (null offenders)
         (format nil "~s" offenders)))

;;; ---------------------------------------------------------------------------
;;; 2. code/base：cluffer: 引用为 0
;;; ---------------------------------------------------------------------------

(let ((offenders (files-with "cluffer:" (tracked-files "code/base"))))
  (check "code/base 不再引用 cluffer:" (null offenders)
         (format nil "~s" offenders)))

;;; ---------------------------------------------------------------------------
;;; 3. text-editing：c: 引用数只减不增
;;; ---------------------------------------------------------------------------

(defparameter *text-editing-c-refs-limit* 0
  "2026-11-09 P4 删掉 legacy search/expression、call-with-cloned-cursor 变 generic
后的 c: 引用数；之后只减不增。")

(let* ((files (tracked-files "text-editing"))
       (total (loop for relative in files
                    sum (count-string "c:" (file-text relative)))))
  (check "text-editing 的 c: 引用数不超过上限"
         (<= total *text-editing-c-refs-limit*)
         (format nil "现在 ~d，上限 ~d" total *text-editing-c-refs-limit*))
  (format t "~&@@@ text-editing c: 引用 = ~d（上限 ~d）~%"
          total *text-editing-c-refs-limit*))

(format t "~&@@@ ~d 项，失败 ~d 项~%" *checks* *failures*)
(format t "~&@@@ ~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
