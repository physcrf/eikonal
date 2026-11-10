;;; 审计：document-revision 的使用点都有类别（Q2-A2）。
;;;
;;; 验的是：
;;;
;;;   * `dev/audits/revision-keys.sexp` 的格式与路径；
;;;   * code/ 里每个含 `document-revision` 的 .lisp 都在表里（新增使用点必须登记）；
;;;   * 表里没有陈旧行（每个登记的路径仍然真的出现 `document-revision`）；
;;;   * 类别只能是 `:rev` / `:epoch`；`:epoch` 的文件必须真的用 `document-edit-epoch`。
;;;
;;; 规则：提交后才算数（CAS / 落盘 / 自省快照 / 定义）用 revision；绘制与派生视图
;;; （版面、排版、窗口 tick）用 edit-epoch，否则事务内的编辑不会让缓存失效。
;;; 见 documentation/document-model.md §2.8。
;;;
;;;   sbcl --non-interactive --load check-revision-keys.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(defparameter *table-path*
  (merge-pathnames "revision-keys.sexp" *load-truename*)
  "分类表与脚本放在同一个目录（dev/audits/）。")

(defparameter *code-root*
  (merge-pathnames "code/" *checkout*))

(defun lisp-files-under (directory)
  "DIRECTORY 下所有 .lisp 文件（递归）。"
  (let ((files '()))
    (labels ((walk (dir)
               (dolist (file (uiop:directory-files dir))
                 (when (string-equal (pathname-type file) "lisp")
                   (push file files)))
               (dolist (sub (uiop:subdirectories dir))
                 (walk sub))))
      (walk directory)
      (nreverse files))))

(defun file-has-token-p (file token)
  (with-open-file (in file :external-format :utf-8)
    (loop for line = (read-line in nil nil)
          while line
          thereis (search token line))))

(defun table-entries ()
  (with-open-file (in *table-path* :external-format :utf-8)
    (let ((table (read in)))
      (unless (eql (getf table :format) 1)
        (error "revision-keys.sexp 的 :format 不是 1"))
      (getf table :files))))

(defun relative (file)
  "FILE 相对 checkout 根的名字；*checkout* 带 ../，enough-namestring 不可靠。"
  (let* ((root (namestring (truename *checkout*)))
         (full (namestring (truename file))))
    (if (and (>= (length full) (length root))
             (string= root full :end2 (length root)))
        (subseq full (length root))
        full)))

(defun entries-only-in (a b)
  "A 里有、B 里没有的字符串（按 string= 比较）。"
  (remove-if (lambda (item) (member item b :test #'string=)) a))

;;; ---------------------------------------------------------------------------
;;; 扫描与对账
;;; ---------------------------------------------------------------------------

(let* ((entries (table-entries))
       (paths (mapcar (lambda (entry) (getf entry :path)) entries))
       (categories (mapcar (lambda (entry) (getf entry :category)) entries))
       (actual (loop for file in (lisp-files-under *code-root*)
                     when (file-has-token-p file "document-revision")
                       collect (relative file)))
       (missing (entries-only-in actual paths))
       (stale (entries-only-in paths actual)))

  (check "分类表有内容（扫描到 document-revision 使用点）"
         (plusp (length actual))
         (format nil "~d 个文件" (length actual)))
  (check "每个使用点都登记了类别（新增使用点必须同一次改动登记）"
         (null missing)
         (format nil "~{~a~^, ~}" missing))
  (check "表里没有陈旧行（登记的路径仍然出现 document-revision）"
         (null stale)
         (format nil "~{~a~^, ~}" stale))
  (check "表里没有重复路径"
         (= (length paths) (length (remove-duplicates paths :test #'string=))))
  (check "类别只有 :rev / :epoch / :test"
         (every (lambda (category) (member category '(:rev :epoch :test)))
                categories)
         (format nil "~{~s~^, ~}" categories))
  (let ((bad (loop for entry in entries
                   when (and (eq (getf entry :category) :test)
                             (not (search "/test/" (getf entry :path))))
                     collect (getf entry :path))))
    (check ":test 只登记 test/ 下的文件"
           (null bad)
           (format nil "~{~a~^, ~}" bad)))
  (let ((absent (remove-if (lambda (path)
                             (probe-file (merge-pathnames path *checkout*)))
                           paths)))
    (check "登记的文件都存在"
           (null absent)
           (format nil "~{~a~^, ~}" absent)))

  ;; :epoch 不是换个名字就算：该文件必须真的引用 document-edit-epoch。
  (let ((bad '()))
    (loop for entry in entries
          when (eq (getf entry :category) :epoch)
            do (let ((file (merge-pathnames (getf entry :path) *checkout*)))
                 (unless (and (probe-file file)
                              (file-has-token-p file "document-edit-epoch"))
                   (push (getf entry :path) bad))))
    (check ":epoch 的文件真的用了 document-edit-epoch"
           (null bad)
           (format nil "~{~a~^, ~}" (reverse bad))))

  (check "使用点文件数与表行数一致"
         (= (length actual) (length paths))
         (format nil "实际 ~d 个文件 / 表内 ~d 行" (length actual) (length paths))))

(report-audit :label "document-revision 使用点分类")
(if (zerop *failures*)
    (progn (format t "~&@@@ REVISION-KEYS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ REVISION-KEYS-FAILED~%") (uiop:quit 1)))
