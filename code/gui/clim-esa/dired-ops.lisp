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
  "一个目录的只读 document + 条目表。MARKS 按名字记标记字符。

ENTRY-SPANS 是「第 i 个条目占哪个节点、哪段字符」的向量；紧凑网格一行放多个
条目，一条行文本节点里用偏移区分，所以不再是「节点 -> 条目」的一对一映射。"
  directory
  entries
  document
  entry-spans
  (columns 1)
  (header-lines 1)
  (sort-key :name)
  (reverse nil)
  (details-p t)
  (show-hidden-p t)
  (marks (make-hash-table :test #'equal)))

(defun dired-sort-label (sort-key reverse)
  (format nil "~a~:[~; (reverse)~]" (string-downcase (symbol-name sort-key)) reverse))

(defun dired-display-width (string)
  "近似显示宽度：CJK 算 2 列，其余 1 列。紧凑网格用它对齐。"
  (loop for char across string
        sum (if (>= (char-code char) #x2E80) 2 1)))

(defun dired-compact-name (entry marks)
  "紧凑单元格的（前缀, 名字）：标记字符 + 名字，目录补 `/`。"
  (let ((mark (gethash (dired-entry-name entry) marks)))
    (values (if mark (format nil "~c " mark) "")
            (format nil "~a~a"
                    (dired-entry-name entry)
                    (if (eq (dired-entry-kind entry) :dir) "/" "")))))

(defun dired-compact-cell-width (entries marks)
  "紧凑网格一格的字符宽：最长「前缀 + 名字」+ 2，夹在 10–28 之间。

上限 28 是为了不被一个超长文件名（例如 .deb）把整页压成两列；更长的名字在格子里
截断成 `…`，完整名字在下半页的选中详情里。"
  (let ((max 8))
    (loop for entry across entries
          do (multiple-value-bind (prefix name)
                 (dired-compact-name entry marks)
               (setf max (max max (+ (dired-display-width prefix)
                                     (dired-display-width name))))))
    (max 10 (min 28 (+ max 2)))))

(defun dired-truncate-to-width (string width)
  "把 STRING 截到显示宽 WIDTH 以内；截过就补一个 `…`（只补一个）。"
  (let* ((truncated (> (dired-display-width string) width))
         ;; 截断时预留一列给省略号；不预留的话递归补省略号会补出一长串。
         (limit (if truncated (max 0 (1- width)) width))
         (out (make-string-output-stream))
         (used 0))
    (loop for char across string
          for char-width = (if (>= (char-code char) #x2E80) 2 1)
          while (<= (+ used char-width) limit)
          do (write-char char out)
             (incf used char-width))
    (let ((result (get-output-stream-string out)))
      (if truncated
          (concatenate 'string result "…")
          result))))

(defparameter +dired-row-display-width+ 96
  "dired 列表行卡片的最小统一显示列宽；紧凑网格本来也按 96 列排。")

(defun dired-row-padded (text width)
  "把 TEXT 补到显示宽 WIDTH；用 NBSP 防止行尾空白被排版裁掉。"
  (let ((current (dired-display-width text)))
    (if (< current width)
        (concatenate 'string text
                     (make-string (- width current)
                                  :initial-element (code-char #x00A0)))
        text)))

(defun dired-name-hidden-p (name)
  (and (plusp (length name)) (char= (char name 0) #\.)))

(defun dired-strong-style ()
  (eikonal.rich-text:content-face-text-style :strong))

(defun dired-muted-ink ()
  (eikonal.rich-text:content-face-ink :mode-line-inactive eikonal.clim:+gray40+))

(defun dired-accent-ink ()
  (eikonal.rich-text:content-face-ink :link eikonal.clim:+blue+))

(defun dired-mark-ink (mark)
  (case mark
    (#\D (eikonal.rich-text:content-face-ink :error eikonal.clim:+red+))
    (#\* (eikonal.rich-text:content-face-ink :warning eikonal.clim:+blue+))
    (t (dired-muted-ink))))

(defun dired-name-attributes (entry hidden-p)
  "目录强调、符号链接/隐藏文件弱化；返回可叠在行底色上的属性。"
  (cond
    ((eq (dired-entry-kind entry) :dir)
     (list :text-style (dired-strong-style) :ink (dired-accent-ink)))
    ((eq (dired-entry-kind entry) :symlink)
     (list :ink (dired-accent-ink)))
    (hidden-p (list :ink (dired-muted-ink)))
    (t nil)))

(defun dired-pieces->line (pieces)
  "把 (:text ... :attrs ...) 片段拼成 (values TEXT SPANS)。"
  (let ((column 0)
        (out (make-string-output-stream))
        (spans '()))
    (dolist (piece pieces)
      (let* ((text (or (getf piece :text) ""))
             (attributes (getf piece :attrs))
             (start column)
             (end (+ column (length text))))
        (write-string text out)
        (when attributes
          (push (list start end attributes) spans))
        (setf column end)))
    (values (get-output-stream-string out) (nreverse spans))))

(defun dired-details-row (entry marks)
  "详情模式的一条：返回 (values TEXT SPANS)。"
  (let* ((name (dired-entry-name entry))
         (mark (gethash name marks))
         (hidden (dired-name-hidden-p name))
         (name-text (format nil "~a~a"
                            name
                            (if (eq (dired-entry-kind entry) :dir) "/" "")))
         (target (and (eq (dired-entry-kind entry) :symlink)
                      (dired-entry-target entry)))
         (muted (list :ink (dired-muted-ink)))
         (mark-attrs (and mark (list :ink (dired-mark-ink mark))))
         (pieces
           (remove
            nil
            (list
             (list :text (if mark (format nil "~c " mark) "  ")
                   :attrs mark-attrs)
             (list :text (dired-mode-string (dired-entry-mode entry))
                   :attrs muted)
             (list :text " " :attrs muted)
             (list :text (if (dired-entry-size entry)
                             (format nil "~6@a" (dired-entry-size entry))
                             "     -")
                   :attrs muted)
             (list :text " " :attrs muted)
             (list :text (dired-format-mtime (dired-entry-mtime entry))
                   :attrs muted)
             (list :text " " :attrs muted)
             (list :text name-text
                   :attrs (dired-name-attributes entry hidden))
             (and target (list :text " -> " :attrs muted))
             (and target (list :text target
                               :attrs (list :ink (dired-accent-ink))))))))
    (dired-pieces->line pieces)))

(defun dired-compact-row (entries row columns entry-count marks cell)
  "紧凑网格的一整行：返回 (values TEXT SPANS ENTRIES-INFO)。"
  (let ((out (make-string-output-stream))
        (spans '())
        (entries-info '())
        (offset 0))
    (loop for column below columns
          for index = (+ (* row columns) column)
          while (< index entry-count)
          do (let* ((entry (aref entries index))
                    (mark (gethash (dired-entry-name entry) marks))
                    (hidden (dired-name-hidden-p (dired-entry-name entry)))
                    (name-attrs (dired-name-attributes entry hidden)))
               (multiple-value-bind (prefix name)
                   (dired-compact-name entry marks)
                 (let* ((label (concatenate 'string prefix name))
                        (label (if (> (dired-display-width label) (1- cell))
                                   (dired-truncate-to-width label (1- cell))
                                   label))
                        (pad (max 1 (- cell (dired-display-width label))))
                        (cell-text (concatenate 'string label
                                                (make-string pad
                                                             :initial-element #\Space)))
                        (start offset)
                        (end (+ offset (length cell-text)))
                        (name-start (+ start (length prefix)))
                        (name-end (+ start (length label))))
                   (when mark
                     (push (list start (1+ start)
                                 (list :ink (dired-mark-ink mark)))
                           spans))
                   (when (and name-attrs (< name-start name-end))
                     (push (list name-start name-end name-attrs) spans))
                   (write-string cell-text out)
                   (push (list index start end) entries-info)
                   (setf offset end)))))
    (values (get-output-stream-string out)
            (nreverse spans)
            (nreverse entries-info))))

(defun dired-header-node (directory entry-count sort-key reverse
                          details-p show-hidden-p marks)
  "dired 顶部的现代标题卡：标题 + 路径 + 统计/排序 chips。"
  (let* ((name (dired-name-of-directory directory))
         (path (namestring directory))
         (children
           (remove
            nil
            (list
             (doc:make-text-run name :attributes '(:face :strong))
             (doc:make-text-run (format nil "  ~a" path)
                                :attributes '(:face :shadow))
             (doc:make-line-break)
             (doc:make-text-run (format nil " ~d 项 " entry-count)
                                :attributes '(:face :list-chip))
             (doc:make-text-run "   ")
             (doc:make-text-run
              (format nil " 排序 ~a " (dired-sort-label sort-key reverse))
              :attributes '(:face :list-chip-muted))
             (doc:make-text-run "   ")
             (doc:make-text-run (format nil " ~a " (if details-p "详情" "紧凑"))
                                :attributes '(:face :list-chip-muted))
             (doc:make-text-run "   ")
             (doc:make-text-run
              (format nil " ~a " (if show-hidden-p "显示隐藏" "隐藏 dotfiles"))
              :attributes '(:face :list-chip-muted))
             (when (plusp (hash-table-count marks))
               (doc:make-text-run "   "))
             (when (plusp (hash-table-count marks))
               (doc:make-text-run
                (format nil " ~d 标记 " (hash-table-count marks))
                :attributes '(:face :list-chip)))))))
    (doc:make-block
     :card children
     :attributes
     (list :stretch t
           :padding (design-px base:+space-3+)
           :row-gap (design-px base:+space-1+)
           :decorations
           (list :radius (design-px base:+radius-bubble+)
                 :fill-face :choice-card
                 :border-face :choice-card-border)))))

(defun dired-row-node-attributes ()
  (list :face :surface-1
        :background-radius (design-px base:+radius-card+)))

(defun dired-document-nodes (directory entries sort-key reverse
                             details-p show-hidden-p marks)
  "造 DIRED 的节点，返回 (values NODES ENTRY-SPANS ANNOTATIONS COLUMNS)。

标题是一张卡片；每个视觉行是一条带圆角底色的 text-run。详情模式一行一条，紧凑
模式一行多条，条目映射到「节点 + 字符区间」，光标靠偏移找回条目。"
  (let* ((entry-count (length entries))
         (cell (and (not details-p) (dired-compact-cell-width entries marks)))
         (columns (if details-p
                      1
                      (max 1 (min 8 (floor 96 (max 1 cell))))))
         (rows (ceiling entry-count (max 1 columns)))
         (row-specs
           (if details-p
               (loop for entry across entries
                     for index from 0
                     collect (multiple-value-bind (text spans)
                                 (dired-details-row entry marks)
                               (list :text text :spans spans
                                     :entries (list (list index 0 (length text))))))
               (loop for row below rows
                     collect (multiple-value-bind (text spans entries-info)
                                 (dired-compact-row entries row columns
                                                    entry-count marks cell)
                               (list :text text :spans spans
                                     :entries entries-info)))))
         (target-width
           (max +dired-row-display-width+
                (reduce #'max
                        (mapcar (lambda (spec)
                                  (dired-display-width (getf spec :text)))
                                row-specs)
                        :initial-value 0)))
         (nodes '())
         (node-index 0)
         (entry-spans (make-array entry-count :initial-element nil))
         (annotations '()))
    (labels ((add (node)
               (prog1 node-index
                 (push node nodes)
                 (incf node-index))))
      (add (dired-header-node directory entry-count sort-key reverse
                              details-p show-hidden-p marks))
      (add (doc:make-line-break))
      (dolist (spec row-specs)
        (let* ((text (dired-row-padded (getf spec :text) target-width))
               (node (doc:make-text-run text
                                        :attributes (dired-row-node-attributes)))
               (index (add node)))
          (dolist (entry-info (getf spec :entries))
            (destructuring-bind (entry-index start end) entry-info
              (setf (aref entry-spans entry-index)
                    (list :node index :start start :end end))))
          (dolist (span (getf spec :spans))
            (destructuring-bind (start end attrs) span
              (push (doc:make-annotation
                     (doc:make-document-position index start)
                     (doc:make-document-position index end)
                     attrs)
                    annotations)))
          (add (doc:make-line-break))))
      (values (nreverse nodes)
              entry-spans
              (nreverse annotations)
              columns))))

(defun dired-build-document (directory &key (dirs-first t) (sort-key :name)
                                          reverse (details-p nil)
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
    (multiple-value-bind (nodes entry-spans annotations columns)
        (dired-document-nodes root entries sort-key reverse
                              details-p show-hidden-p marks)
      (let ((document (doc:make-simple-document :nodes nodes
                                                :annotations annotations)))
        (make-dired-document :directory root :entries entries :document document
                             :entry-spans entry-spans
                             :columns columns
                             :sort-key sort-key :reverse reverse
                             :details-p details-p :show-hidden-p show-hidden-p
                             :marks marks)))))

(defun dired-entry-at-position (dired node-index offset)
  "节点 NODE-INDEX 的 OFFSET 处对应的 DIRED-ENTRY 与 span；表头/补白给 NIL。"
  (let ((spans (dired-document-entry-spans dired))
        (entries (dired-document-entries dired)))
    (flet ((at (index span)
             (return-from dired-entry-at-position
               (values (aref entries index) span))))
      ;; 紧凑网格里一个条目格子的尾正好是下一个格子的头：先认「头正好等于
      ;; 光标」的条目，否则会永远停在前一个条目的尾巴上。
      (loop for span across spans
            for index from 0
            when (and (= node-index (getf span :node))
                      (= offset (getf span :start)))
              do (at index span))
      (loop for span across spans
            for index from 0
            when (and (= node-index (getf span :node))
                      (< (getf span :start) offset)
                      (< offset (getf span :end)))
              do (at index span))
      (loop for span across spans
            for index from 0
            when (and (= node-index (getf span :node))
                      (= offset (getf span :end)))
              do (at index span)))
    (values nil nil)))

(defun dired-entry-at-node (dired node-index)
  "兼容旧调用：取该节点 0 偏移处的条目。"
  (dired-entry-at-position dired node-index 0))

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

(defun dired-entry-position (dired entry-name)
  "名字为 ENTRY-NAME 的条目的 (:NODE N :START S :END E)；没有给 NIL。"
  (let* ((index (position entry-name (dired-document-entries dired)
                          :key #'dired-entry-name :test #'string=))
         (spans (dired-document-entry-spans dired)))
    (and index spans (< index (length spans))
         (aref spans index))))

(defun dired-update-selection-annotation (dired caret)
  "按 CARET 在当前行上铺/挪一条选中底色；返回 document。

 选中底色只改背景，不动文字 span，条目自己的名字/元数据样式仍保留。"
  (let* ((document (dired-document-document dired))
         (node (and caret (doc:document-position-index caret)))
         (offset (and caret (doc:document-position-offset caret)))
         (span nil)
         (kept (remove-if
                (lambda (annotation)
                  (getf (doc:annotation-attributes annotation)
                        :dired-selection))
                (doc:document-annotations document))))
    (when node
      (setf span (nth-value 1 (dired-entry-at-position dired node offset))))
    (let ((selection
            (when span
              (let* ((row-node (getf span :node))
                     (start (getf span :start))
                     (end (getf span :end))
                     (background
                       (or (eikonal.rich-text:content-face-background
                            :choice-selected nil)
                           (eikonal.clim:make-gray-color 0.94))))
                (doc:make-annotation
                 (doc:make-document-position row-node start)
                 (doc:make-document-position row-node end)
                 (list :background-ink background
                       :dired-selection t))))))
      (doc:document-replace-annotations
       document (if selection (cons selection kept) kept)))
    document))
