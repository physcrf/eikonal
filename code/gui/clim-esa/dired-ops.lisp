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
         (stat (ignore-errors (sb-posix:lstat (namestring path))))
         (mode (and stat (sb-posix:stat-mode stat)))
         (kind (dired-kind-of-mode mode))
         (target (and (eq kind :symlink)
                      (ignore-errors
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
                                         reverse)
  "DIRECTORY 的条目向量，目录优先（DIRS-FIRST）后再按 SORT-KEY 排。"
  (let* ((root (uiop:ensure-directory-pathname directory))
         (files (uiop:directory-files root))
         (directories (uiop:subdirectories root))
         (entries '()))
    (dolist (path directories)
      (let ((name (dired-name-of-directory path)))
        (unless (member name '("." "..") :test #'string=)
          (push (dired-entry-for-path path name) entries))))
    (dolist (path files)
      (push (dired-entry-for-path path) entries))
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

(defun dired-entry-line (entry)
  "一行：类型字符 + 名字（目录带 /，链接带 -> target）。"
  (format nil "~c ~a~a~@[ -> ~a~]"
          (case (dired-entry-kind entry)
            (:dir #\d)
            (:file #\-)
            (:symlink #\l)
            (t #\?))
          (dired-entry-name entry)
          (if (eq (dired-entry-kind entry) :dir) "/" "")
          (and (eq (dired-entry-kind entry) :symlink)
               (dired-entry-target entry))))

(defstruct dired-document
  "一个目录的只读 document + 条目表：节点下标 -> 条目。"
  directory
  entries
  document
  (header-lines 3))

(defun dired-document-nodes (directory entries)
  "标题两行 + 每条一行。节点布局：title, line-break, line-break, (text, line-break)*."
  (let ((nodes '()))
    (flet ((text (string &rest attributes)
             (push (eikonal.document:make-text-run string :attributes attributes)
                   nodes))
           (newline ()
             (push (eikonal.document:make-line-break) nodes)))
      (text (format nil "  ~a" (namestring directory)) :bold t)
      (newline)
      (newline)
      (loop for entry across entries
            for index from 0
            do (text (dired-entry-line entry))
               (unless (= index (1- (length entries)))
                 (newline))))
    (nreverse nodes)))

(defun dired-build-document (directory &key (dirs-first t) (sort-key :name)
                                          reverse)
  "列 DIRECTORY 造一个 DIRED-DOCUMENT（document + 条目表）。"
  (let* ((root (uiop:ensure-directory-pathname directory))
         (entries (dired-list-directory root
                                        :dirs-first dirs-first
                                        :sort-key sort-key
                                        :reverse reverse))
         (document (eikonal.document:make-simple-document
                    :nodes (dired-document-nodes root entries))))
    (make-dired-document :directory root :entries entries :document document)))

(defun dired-entry-at-node (dired node-index)
  "节点下标 NODE-INDEX 对应的 DIRED-ENTRY；标题/空行给 NIL。"
  (let* ((header (dired-document-header-lines dired))
         (offset (- node-index header)))
    (when (and (>= offset 0) (evenp offset))
      (let ((index (/ offset 2)))
        (when (< index (length (dired-document-entries dired)))
          (aref (dired-document-entries dired) index))))))
