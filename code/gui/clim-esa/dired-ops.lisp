;;; dired 的文件系统层：只读目录、排序、行格式。不弹提示，不依赖 frame。
;;;
;;; 用 UIOP 列名字（含 dotfiles），sb-posix 的 lstat 拿类型/大小/时间/链接目标。
;;; 不让命令层自己 stat：同一个目录刷两次得到同样顺序的条目。
(cl:in-package #:eikonal.editor.base)

(defstruct dired-entry
  "目录里的一条：名字、路径、类型与 stat 字段（拿不到的给 NIL）。"
  name path kind mode nlink uid gid size mtime target)

(defun dired-name-of-directory (pathname)
  "目录 PATHNAME 的最后一段名字（根目录给 \"/\"）。"
  (let ((directory (pathname-directory pathname)))
    (if (cdr directory)
        (car (last directory))
        "/")))

(defun dired-kind-of-mode (mode)
  (let ((type (and mode (logand mode #o170000))))
    (cond ((null mode) :other)
          ((= type #o040000) :dir)
          ((= type #o120000) :symlink)
          ((= type #o100000) :file)
          (t :other))))

(defun dired-entry-for-path (path &optional name)
  "PATH 的 DIRED-ENTRY；NAME 缺省取文件名。stat 失败只把类型记成 :OTHER。"
  (let* ((name (or name (file-namestring path)))
         (stat (with-noted-errors () (sb-posix:lstat (namestring path))))
         (mode (and stat (sb-posix:stat-mode stat)))
         (kind (dired-kind-of-mode mode))
         (target (and (eq kind :symlink)
                      (with-noted-errors ()
                        (sb-posix:readlink (namestring path))))))
    (make-dired-entry
     :name name :path path :kind kind :mode mode
     :nlink (and stat (sb-posix:stat-nlink stat))
     :uid (and stat (sb-posix:stat-uid stat))
     :gid (and stat (sb-posix:stat-gid stat))
     :size (and stat (sb-posix:stat-size stat))
     :mtime (and stat (sb-posix:stat-mtime stat))
     :target target)))

(defun dired-list-directory (directory &key (dirs-first t) (sort-key :name)
                                         reverse (show-hidden t))
  "DIRECTORY 的条目向量，目录优先（DIRS-FIRST）后再按 SORT-KEY 排。"
  (let* ((root (uiop:ensure-directory-pathname directory))
         (files (uiop:directory-files root))
         (directories (uiop:subdirectories root))
         (entries '()))
    (flet ((skip-p (name)
             (or (member name '("." "..") :test #'string=)
                 (and (not show-hidden)
                      (plusp (length name))
                      (char= (char name 0) #\.)))))
      (dolist (path directories)
        (let ((name (dired-name-of-directory path)))
          (unless (skip-p name)
            (push (dired-entry-for-path path name) entries))))
      (dolist (path files)
        (let ((name (file-namestring path)))
          (unless (skip-p name)
            (push (dired-entry-for-path path) entries)))))
    (let ((entries (coerce (nreverse entries) 'vector)))
      (flet ((key (entry)
               (ecase sort-key
                 (:name (string-downcase (dired-entry-name entry)))
                 (:size (or (dired-entry-size entry) 0))
                 (:mtime (or (dired-entry-mtime entry) 0))))
             (less-p (a b)
               (if (numberp a)
                   (if reverse (> a b) (< a b))
                   (if reverse (string> a b) (string< a b)))))
        (stable-sort
         entries
         (lambda (left right)
           (let ((left-dir (eq :dir (dired-entry-kind left)))
                 (right-dir (eq :dir (dired-entry-kind right))))
             (cond ((and dirs-first left-dir (not right-dir)) t)
                   ((and dirs-first right-dir (not left-dir)) nil)
                   (t (less-p (key left) (key right)))))))))))

(defun dired-mode-string (mode)
  "权限串（drwxr-xr-x）；MODE 为 NIL 时给 \"??????????\"。"
  (if (null mode)
      "??????????"
      (let ((type (logand mode #o170000)))
        (coerce
         (list (case type
                 (#o040000 #\d)
                 (#o120000 #\l)
                 (#o100000 #\-)
                 (t #\?))
               (if (logtest mode #o400) #\r #\-)
               (if (logtest mode #o200) #\w #\-)
               (if (logtest mode #o100) #\x #\-)
               (if (logtest mode #o040) #\r #\-)
               (if (logtest mode #o020) #\w #\-)
               (if (logtest mode #o010) #\x #\-)
               (if (logtest mode #o004) #\r #\-)
               (if (logtest mode #o002) #\w #\-)
               (if (logtest mode #o001) #\x #\-))
         'string))))

(defun dired-format-mtime (seconds)
  "Unix 秒 -> \"YYYY-MM-DD HH:MM\"；没有给空串。"
  (if (null seconds)
      ""
      (multiple-value-bind (second minute hour day month year)
          (decode-universal-time (+ seconds 2208988800))
        (declare (ignore second))
        (format nil "~4,'0d-~2,'0d-~2,'0d ~2,'0d:~2,'0d"
                year month day hour minute))))

(defun dired-entry-line (entry &key details-p mark)
  "一行：标记列 + 类型字符 + 名字；DETAILS-P 时前面加权限/大小/时间。"
  (let* ((name (format nil "~a~a"
                       (dired-entry-name entry)
                       (if (eq (dired-entry-kind entry) :dir) "/" "")))
         (target (and (eq (dired-entry-kind entry) :symlink)
                      (dired-entry-target entry)))
         (prefix (if mark (format nil "~c " mark) "  ")))
    (if details-p
        (format nil "~a~a ~6@a ~16a ~a~@[ -> ~a~]"
                prefix
                (dired-mode-string (dired-entry-mode entry))
                (if (dired-entry-size entry)
                    (dired-entry-size entry)
                    "-")
                (dired-format-mtime (dired-entry-mtime entry))
                name target)
        (format nil "~a~c ~a~@[ -> ~a~]"
                prefix
                (case (dired-entry-kind entry)
                  (:dir #\d)
                  (:file #\-)
                  (:symlink #\l)
                  (t #\?))
                name target))))

(defstruct dired-document
  "一个目录的只读 document + 条目表：节点下标 -> 条目。MARKS 按名字记标记字符。"
  directory
  entries
  document
  (header-lines 3)
  (sort-key :name)
  (reverse nil)
  (details-p t)
  (show-hidden-p t)
  (marks (make-hash-table :test #'equal)))

(defun dired-sort-label (sort-key reverse)
  (format nil "~a~:[~; (reverse)~]" (string-downcase (symbol-name sort-key)) reverse))

(defun dired-document-nodes (directory entries sort-key reverse
                             details-p show-hidden-p marks)
  "标题两行 + 每条一行。节点布局：title, meta, line-break, (text, line-break)*."
  (let ((nodes '()))
    (flet ((text (string &rest attributes)
             (push (eikonal.document:make-text-run string :attributes attributes)
                   nodes))
           (newline ()
             (push (eikonal.document:make-line-break) nodes)))
      (text (format nil "  ~a" (namestring directory)) :bold t)
      (text (format nil "  排序：~a~a~a~a"
                    (dired-sort-label sort-key reverse)
                    (if details-p " · 详情" " · 简略")
                    (if show-hidden-p "" " · 隐藏 dotfiles")
                    (if (plusp (hash-table-count marks))
                        (format nil " · ~d 个标记" (hash-table-count marks))
                        "")))
      (newline)
      (loop for entry across entries
            for index from 0
            do (text (dired-entry-line entry :details-p details-p
                                       :mark (gethash (dired-entry-name entry)
                                                      marks)))
               (unless (= index (1- (length entries)))
                 (newline))))
    (nreverse nodes)))

(defun dired-build-document (directory &key (dirs-first t) (sort-key :name)
                                          reverse (details-p t)
                                          (show-hidden-p t)
                                          (marks nil marks-p))
  "列 DIRECTORY 造一个 DIRED-DOCUMENT（document + 条目表 + 显示状态）。"
  (let* ((root (uiop:ensure-directory-pathname directory))
         (entries (dired-list-directory root
                                        :dirs-first dirs-first
                                        :sort-key sort-key
                                        :reverse reverse
                                        :show-hidden show-hidden-p))
         (marks (or (and marks-p marks)
                    (make-hash-table :test #'equal))))
    ;; 目录变过：只保留还存在的条目的标记。
    (let ((stale '()))
      (maphash (lambda (name mark)
                 (declare (ignore mark))
                 (unless (find name entries
                               :key #'dired-entry-name :test #'string=)
                   (push name stale)))
               marks)
      (dolist (name stale) (remhash name marks)))
    (let ((document (eikonal.document:make-simple-document
                     :nodes (dired-document-nodes root entries sort-key reverse
                                                  details-p show-hidden-p marks))))
      (make-dired-document :directory root :entries entries :document document
                           :sort-key sort-key :reverse reverse
                           :details-p details-p :show-hidden-p show-hidden-p
                           :marks marks))))

(defun dired-entry-at-node (dired node-index)
  "节点下标 NODE-INDEX 对应的 DIRED-ENTRY；标题/空行给 NIL。"
  (let* ((header (dired-document-header-lines dired))
         (offset (- node-index header)))
    (when (and (>= offset 0) (evenp offset))
      (let ((index (/ offset 2)))
        (when (< index (length (dired-document-entries dired)))
          (aref (dired-document-entries dired) index))))))

(defun dired-delete-path (path)
  "删一个文件/符号链接；目录只删空的。回答 (values 成功 condition)。"
  (handler-case
      (progn
        (if (uiop:directory-pathname-p path)
            (uiop:delete-empty-directory path)
            (delete-file path))
        (values t nil))
    (error (condition) (values nil condition))))

(defun dired-execute-deletions (paths)
  "批量删除 PATHS，回答 (values 删除数 错误列表)；错误是 (path . condition)。"
  (let ((deleted 0)
        (errors '()))
    (dolist (path paths)
      (multiple-value-bind (ok condition) (dired-delete-path path)
        (if ok
            (incf deleted)
            (push (cons path condition) errors))))
    (values deleted (nreverse errors))))

(defun dired-target-pathname (path target)
  "TARGET 是目录时返回 TARGET 下的同名文件，否则就是 TARGET。"
  (if (uiop:directory-pathname-p target)
      (merge-pathnames (file-namestring path) target)
      target))

(defun dired-copy-path (path target)
  "把 PATH 复制到 TARGET；目标已存在或目录就报错。回答 (values 成功 condition)。"
  (handler-case
      (let ((to (dired-target-pathname path target)))
        (cond ((uiop:directory-pathname-p path)
               (error "复制目录尚未实现：~a" (file-namestring path)))
              ((probe-file to)
               (error "目标已存在：~a" to))
              (t (uiop:copy-file path to)
                 (values t nil))))
    (error (condition) (values nil condition))))

(defun dired-rename-path (path target)
  "把 PATH 改名/移动；TARGET 是目录时移进去，目标已存在就报错。"
  (handler-case
      (let ((to (dired-target-pathname path target)))
        (when (probe-file to)
          (error "目标已存在：~a" to))
        (rename-file path to)
        (values t nil))
    (error (condition) (values nil condition))))

(defun dired-copy-files (paths target)
  "批量复制，回答 (values 复制数 错误列表)。"
  (let ((copied 0) (errors '()))
    (dolist (path paths)
      (multiple-value-bind (ok condition) (dired-copy-path path target)
        (if ok (incf copied) (push (cons path condition) errors))))
    (values copied (nreverse errors))))

(defun dired-rename-files (paths target)
  "批量改名/移动，回答 (values 改名数 错误列表)。"
  (let ((renamed 0) (errors '()))
    (dolist (path paths)
      (multiple-value-bind (ok condition) (dired-rename-path path target)
        (if ok (incf renamed) (push (cons path condition) errors))))
    (values renamed (nreverse errors))))

(defun dired-marked-paths (dired mark &optional (all-p nil))
  "DIRED 里标记为 MARK 的路径；ALL-P 时包括所有标记（不看字符）。"
  (let ((paths '()))
    (loop for entry across (dired-document-entries dired)
          for entry-mark = (gethash (dired-entry-name entry)
                                    (dired-document-marks dired))
          when (if all-p entry-mark (eql entry-mark mark))
            do (push (dired-entry-path entry) paths))
    (nreverse paths)))

(defun dired-entry-node-index (dired entry-name)
  "名字为 ENTRY-NAME 的条目的节点下标；没有给 NIL。"
  (let ((index (position entry-name (dired-document-entries dired)
                         :key #'dired-entry-name :test #'string=)))
    (and index (+ (dired-document-header-lines dired) (* 2 index)))))
