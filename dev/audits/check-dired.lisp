;;; 审计：dired 的文件系统层与 document 构造（P0，无窗口）。
;;;
;;;   sbcl --non-interactive --load check-dired.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun wait-for-dired-pane (frame)
  (wait-until
   (lambda ()
     (let ((pane (eikonal.editor.base:document-surface-pane-of-frame frame)))
       (and pane
            (plusp (eikonal.editor.base:document-surface-content-height pane))))))
  (eikonal.editor.base:document-surface-pane-of-frame frame))

(defun write-file (path string)
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create)
    (write-string string out))
  path)

(let* ((root (merge-pathnames (format nil "eikonal-dired-~d/"
                                      (get-universal-time))
                              (uiop:temporary-directory)))
       (a (merge-pathnames "a.txt" root))
       (b (merge-pathnames "b.txt" root))
       (hidden (merge-pathnames ".hidden" root))
       (sub (merge-pathnames "sub/" root))
       (link (merge-pathnames "link" root)))
  (ignore-errors (uiop:delete-directory-tree root :validate t))
  (ensure-directories-exist root)
  (write-file a "aaa")
  (write-file b "bbbbb")
  (write-file hidden "h")
  (ensure-directories-exist sub)
  (ignore-errors (sb-posix:symlink "a.txt" (namestring link)))
  (unwind-protect
       (let* ((entries (eikonal.editor.base::dired-list-directory root))
              (names (map 'list #'eikonal.editor.base::dired-entry-name entries))
              (kinds (map 'list #'eikonal.editor.base::dired-entry-kind entries)))
         (check "目录列在文件前面"
                (eq (first kinds) :dir)
                (format nil "~s" kinds))
         (check "dotfile 也被列出"
                (member ".hidden" names :test #'string=)
                (format nil "~s" names))
         (check "按名字排序"
                (equal (remove "sub" (copy-list names) :test #'string=)
                       '(".hidden" "a.txt" "b.txt" "link"))
                (format nil "~s" names))
         (check "文件大小来自 lstat"
                (= 5 (eikonal.editor.base::dired-entry-size
                      (find "b.txt" entries
                            :key #'eikonal.editor.base::dired-entry-name
                            :test #'string=))))
         (check "符号链接认出目标"
                (let ((entry (find "link" entries
                                   :key #'eikonal.editor.base::dired-entry-name
                                   :test #'string=)))
                  (and (eq :symlink (eikonal.editor.base::dired-entry-kind entry))
                       (equal "a.txt" (eikonal.editor.base::dired-entry-target entry)))))
         (check "目录行带斜杠、链接行带箭头"
                (let ((sub-entry (find "sub" entries
                                       :key #'eikonal.editor.base::dired-entry-name
                                       :test #'string=))
                      (link-entry (find "link" entries
                                        :key #'eikonal.editor.base::dired-entry-name
                                        :test #'string=)))
                  (and (search "d sub/"
                               (eikonal.editor.base::dired-entry-line sub-entry))
                       (search "l link -> a.txt"
                               (eikonal.editor.base::dired-entry-line link-entry)))))
         (let* ((dired (eikonal.editor.base::dired-build-document root))
                (document (eikonal.editor.base::dired-document-document dired))
                (count (eikonal.document:document-node-count document)))
           (check "dired document 节点数 = 标题 3 + 每条 2 - 1"
                  (= count (+ 3 (1- (* 2 (length entries)))))
                  (format nil "~d nodes, ~d entries" count (length entries)))
           (check "第一个条目在标题之后的偶数节点"
                  (equal (eikonal.editor.base::dired-entry-name
                          (eikonal.editor.base::dired-entry-at-node dired 3))
                         (eikonal.editor.base::dired-entry-name
                          (aref entries 0))))
           (check "标题行不是条目"
                  (null (eikonal.editor.base::dired-entry-at-node dired 0)))
           (check "最后一个条目节点也能对上"
                  (let ((last-node (+ 3 (* 2 (1- (length entries))))))
                    (equal (eikonal.editor.base::dired-entry-name
                            (eikonal.editor.base::dired-entry-at-node
                             dired last-node))
                           (eikonal.editor.base::dired-entry-name
                            (aref entries (1- (length entries))))))))
         (let* ((by-size (eikonal.editor.base::dired-list-directory
                          root :sort-key :size))
                (sizes (map 'list (lambda (entry)
                                    (eikonal.editor.base::dired-entry-size entry))
                            by-size)))
           (check "按大小排序（目录在前，文件按 size）"
                  (let ((files (remove-if-not
                                (lambda (entry)
                                  (eq :file (eikonal.editor.base::dired-entry-kind
                                             entry)))
                                (coerce by-size 'list))))
                    (equal '(1 3 5)
                           (mapcar #'eikonal.editor.base::dired-entry-size
                                   files)))
                  (format nil "~s" sizes)))
         (check "反向名字排序"
                (let* ((reverse (eikonal.editor.base::dired-list-directory
                                 root :reverse t))
                       (names (map 'list #'eikonal.editor.base::dired-entry-name
                                   reverse)))
                  (and (eq :dir (eikonal.editor.base::dired-entry-kind
                                 (aref reverse 0)))
                       (string= "sub" (first names)))))
         (let* ((no-hidden (eikonal.editor.base::dired-list-directory
                            root :show-hidden nil))
                (names (map 'list #'eikonal.editor.base::dired-entry-name
                            no-hidden)))
           (check "隐藏 dotfiles 开关"
                  (not (member ".hidden" names :test #'string=))
                  (format nil "~s" names)))
         (check "details 行包含权限/大小/时间"
                (let* ((entry (find "a.txt" entries
                                    :key #'eikonal.editor.base::dired-entry-name
                                    :test #'string=))
                       (line (eikonal.editor.base::dired-entry-line
                              entry :details-p t)))
                  (and (search "rw" line)
                       (search "2026" line)
                       (search "a.txt" line))))
         (check "简略行不带权限串"
                (let* ((entry (find "a.txt" entries
                                    :key #'eikonal.editor.base::dired-entry-name
                                    :test #'string=))
                       (line (eikonal.editor.base::dired-entry-line
                              entry :details-p nil)))
                  (and (search "- a.txt" line)
                       (not (search "drw" line)))))
    (ignore-errors (uiop:delete-directory-tree root :validate t)))))

;;; P2：标记与删除。
(let* ((root (merge-pathnames "eikonal-dired-mark/" (uiop:temporary-directory))))
  (ignore-errors (uiop:delete-directory-tree root :validate t))
  (ensure-directories-exist root)
  (write-file (merge-pathnames "a.txt" root) "a")
  (write-file (merge-pathnames "b.txt" root) "b")
  (ensure-directories-exist (merge-pathnames "sub/" root))
  (write-file (merge-pathnames "sub/x.txt" root) "x")
  (unwind-protect
       (let* ((marks (make-hash-table :test #'equal))
              (dired nil))
         (setf (gethash "a.txt" marks) #\*)
         (setf (gethash "b.txt" marks) #\D)
         (setf dired (eikonal.editor.base::dired-build-document
                      root :marks marks))
         (check "标记列出现在行首"
                (let* ((document (eikonal.editor.base::dired-document-document dired))
                       (nodes (eikonal.document:document-nodes document))
                       (line (find-if (lambda (node)
                                        (and (eq :text (eikonal.document:node-kind node))
                                             (search "a.txt"
                                                     (eikonal.document:node-text node))))
                                      nodes))
                       (text (and line (eikonal.document:node-text line))))
                  (and text
                       (>= (length text) 2)
                       (char= #\* (char text 0))
                       (char= #\Space (char text 1)))))
         (check "按字符收集标记路径"
                (let ((starred (eikonal.editor.base::dired-marked-paths dired #\*))
                      (flagged (eikonal.editor.base::dired-marked-paths dired #\D)))
                  (and (= 1 (length starred))
                       (search "a.txt" (namestring (first starred)))
                       (= 1 (length flagged))
                       (search "b.txt" (namestring (first flagged))))))
         (let ((paths (eikonal.editor.base::dired-marked-paths dired #\D)))
           (multiple-value-bind (deleted errors)
               (eikonal.editor.base::dired-execute-deletions paths)
             (check "批量删除删掉文件"
                    (and (= 1 deleted) (null errors)
                         (not (probe-file (merge-pathnames "b.txt" root)))))
             (check "删除后标记随目录重建被清掉"
                    (let ((fresh (eikonal.editor.base::dired-build-document
                                  root :marks marks)))
                      (null (eikonal.editor.base::dired-marked-paths fresh #\D))))))
         (check "非空目录删除失败并进错误列表"
                (multiple-value-bind (deleted errors)
                    (eikonal.editor.base::dired-execute-deletions
                     (list (merge-pathnames "sub/" root)))
                  (and (zerop deleted) (= 1 (length errors))))))
    (ignore-errors (uiop:delete-directory-tree root :validate t))))

(let* ((root (merge-pathnames "eikonal-dired-copy/" (uiop:temporary-directory))))
  (ignore-errors (uiop:delete-directory-tree root :validate t))
  (ensure-directories-exist root)
  (write-file (merge-pathnames "a.txt" root) "a")
  (ensure-directories-exist (merge-pathnames "sub/" root))
  (unwind-protect
       (let ((a (merge-pathnames "a.txt" root))
             (sub (merge-pathnames "sub/" root)))
         (multiple-value-bind (copied errors)
             (eikonal.editor.base::dired-copy-files (list a) sub)
           (check "复制到目标目录"
                  (and (= 1 copied) (null errors)
                       (probe-file (merge-pathnames "a.txt" sub)))))
         (multiple-value-bind (copied errors)
             (eikonal.editor.base::dired-copy-files (list a) sub)
           (check "目标已存在时复制失败并汇总"
                  (and (zerop copied) (= 1 (length errors)))))
         (multiple-value-bind (renamed errors)
             (eikonal.editor.base::dired-rename-files
              (list a) (merge-pathnames "renamed.txt" root))
           (check "改名文件"
                  (and (= 1 renamed) (null errors)
                       (not (probe-file a))
                       (probe-file (merge-pathnames "renamed.txt" root)))))
         (ensure-directories-exist (merge-pathnames "newdir/" root))
         (check "建目录"
                (uiop:directory-exists-p (merge-pathnames "newdir/" root))))
    (ignore-errors (uiop:delete-directory-tree root :validate t))))

;;; dired-jump 的目标计算与全局键。
(let ((file (make-pathname :name "x" :type "txt" :directory '(:absolute "tmp" "sub")))
      (dir (make-pathname :directory '(:absolute "tmp" "sub") :name nil :type nil)))
  (multiple-value-bind (directory caret-on)
      (eikonal.editor.base::dired-jump-target file)
    (check "dired-jump 从文件落到父目录与该文件"
           (and (equal (namestring directory) "/tmp/sub/")
                (equal caret-on "x.txt"))))
  (multiple-value-bind (directory caret-on)
      (eikonal.editor.base::dired-jump-target dir)
    (check "dired-jump 从目录落到该目录"
           (and (equal (namestring directory) "/tmp/sub/")
                (null caret-on))))
  (check "dired-jump 没路径给 NIL"
         (multiple-value-bind (directory caret-on)
             (eikonal.editor.base::dired-jump-target nil)
           (and (null directory) (null caret-on)))))

;;; 命令表与 frame（需要 SDL 离屏）。
(let ((table (eikonal.clim:find-command-table
              'eikonal.editor.base::dired-table :errorp nil)))
  (check "dired 命令表存在" (not (null table)))
  (check "RET 绑到 visit"
         (eq 'eikonal.editor.base::com-dired-visit
             (first (eikonal.clim:lookup-keystroke-command-item
                     '(#\Return) table))))
  (check "n/p 绑到下一条/上一条"
         (and (eq 'eikonal.editor.base::com-dired-next
                  (first (eikonal.clim:lookup-keystroke-command-item
                          '(#\n) table)))
              (eq 'eikonal.editor.base::com-dired-previous
                  (first (eikonal.clim:lookup-keystroke-command-item
                          '(#\p) table))))))

(let* ((root (merge-pathnames "eikonal-dired-ui/" (uiop:temporary-directory))))
  (ignore-errors (uiop:delete-directory-tree root :validate t))
  (ensure-directories-exist root)
  (write-file (merge-pathnames "a.txt" root) "a")
  (ensure-directories-exist (merge-pathnames "sub/" root))
  (unwind-protect
       (let* ((frame (eikonal.editor.base::open-dired root))
              (pane (wait-for-dired-pane frame)))
         (check "dired frame 打开并画出内容" (and frame pane))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::com-dired-next)
           (check "n 从标题移到第一条"
                  (let ((caret (eikonal.editor.base:document-surface-caret pane)))
                    (= 3 (eikonal.document:document-position-index caret))))
           (eikonal.editor.base::com-dired-next)
           (check "再按 n 到下一条"
                  (let ((caret (eikonal.editor.base:document-surface-caret pane)))
                    (= 5 (eikonal.document:document-position-index caret))))
           (eikonal.editor.base::com-dired-refresh)
           (let* ((session (eikonal.editor.base:document-surface-session pane))
                  (document (and session
                                 (eikonal.base:session-document session))))
             (check "g 重列后仍是 2 条（节点数 6）"
                    (and document
                         (= 6 (eikonal.document:document-node-count document)))))
           (eikonal.editor.base::com-dired-sort)
           (check "s 轮换到按 size 排序"
                  (eq :size (eikonal.editor.base::dired-document-sort-key
                             (eikonal.editor.base::dired-current))))
           (eikonal.editor.base::com-dired-reverse-sort)
           (check "S 反向"
                  (eikonal.editor.base::dired-document-reverse
                   (eikonal.editor.base::dired-current)))
           (eikonal.editor.base::com-dired-toggle-details)
           (check "( 切到简略"
                  (not (eikonal.editor.base::dired-document-details-p
                        (eikonal.editor.base::dired-current))))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)
    (ignore-errors (uiop:delete-directory-tree root :validate t))))

(let* ((root (merge-pathnames "eikonal-dired-open/" (uiop:temporary-directory)))
       (frame nil))
  (ignore-errors (uiop:delete-directory-tree root :validate t))
  (ensure-directories-exist root)
  (unwind-protect
       (progn
         (setf frame (eikonal.editor.base::open-path (namestring root)))
         (check "open-path 对目录开 dired"
                (let* ((session (and frame
                                     (eikonal.editor.base:document-editor-session
                                      frame)))
                       (document (and session
                                      (eikonal.base:session-document session))))
                  (and document
                       (eikonal.editor.base::dired-of-document document)))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)
    (ignore-errors (uiop:delete-directory-tree root :validate t))))


;;; ---------------------------------------------------------------------------
;;; 主 frame 里的 dired 临时页：按键必须落到 dired-table
;;; ---------------------------------------------------------------------------
;;;
;;; 2026-11-16 回归：dired-mode 起初没有 :command-table，而按键分派只读
;;; FIND-APPLICABLE-COMMAND-TABLE → FOCUS-TARGET，不读 FRAME-COMMAND-TABLE。
;;; 页面于是落到 MAIN-LINE-VIEW-TABLE：RET / s / q / n 全无绑定 —— 只查表对象
;;; 的审计（上面那些）看不见，必须按「页面 + applicable table」验。
(defun page-keystroke-command (table keystroke &key (depth 0))
  "TABLE（含继承）里 KEYSTROKE 绑的命令名；只看 :COMMAND 项。"
  (let ((found nil)
        (tbl (eikonal.clim:find-command-table table)))
    (when (and tbl (< depth 8))
      (eikonal.clim:map-over-command-table-keystrokes
       (lambda (menu-name keystroke* item)
         (declare (ignore menu-name))
         (when (equal keystroke keystroke*)
           (setf found (and (eq (eikonal.clim:command-menu-item-type item) :command)
                            (first (eikonal.clim:command-menu-item-value item))))))
       tbl)
      (or found
          (loop for parent in (ignore-errors
                                (eikonal.clim:command-table-inherit-from tbl))
                thereis (page-keystroke-command parent keystroke
                                                :depth (1+ depth)))))))

(let* ((root (merge-pathnames "eikonal-dired-page/"
                              (uiop:temporary-directory)))
       (file (merge-pathnames "note.txt" root))
       (frame nil))
  (ignore-errors (uiop:delete-directory-tree root :validate t))
  (ensure-directories-exist root)
  (write-file file "hello")
  (unwind-protect
       (progn
         (setf frame (eikonal.clim:make-application-frame
                      'eikonal.editor.base::eikonal))
         (eikonal.clim.sys:make-process
          (lambda () (eikonal.clim:run-frame-top-level frame))
          :name "dired page audit")
         (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes frame))))
         (wait-until (lambda ()
                       (member (ignore-errors (eikonal.clim:frame-state frame))
                               '(:enabled :shrunk)))
                     :seconds 15)
         (sleep 0.3)
         (let ((eikonal.clim:*application-frame* frame))
           ;; 默认是「只聊天」；dired 页从这里打开，关闭时得快照还原。
           (eikonal.editor.base::set-editor-visible frame nil)
           (eikonal.editor.base::open-path (namestring root))
           (sleep 0.3)
           (let* ((table (eikonal.esclados.frame:find-applicable-command-table
                          frame))
                  (name (eikonal.clim::command-table-name table)))
             (check "主 frame 的 dired 页：applicable table 是 dired-table"
                    (eq name 'eikonal.editor.base::dired-table)
                    (format nil "table=~s" name))
             (check "页面里 RET 绑到 com-dired-visit"
                    (eq (page-keystroke-command table '(#\Return))
                        'eikonal.editor.base::com-dired-visit)
                    (format nil "RET=~s"
                            (page-keystroke-command table '(#\Return))))
             (check "页面里 s / q 落在 dired 命令上"
                    (and (eq (page-keystroke-command table '(#\s))
                             'eikonal.editor.base::com-dired-sort)
                         (eq (page-keystroke-command table '(#\q))
                             'eikonal.editor.base::com-dired-quit))
                    (format nil "s=~s q=~s"
                            (page-keystroke-command table '(#\s))
                            (page-keystroke-command table '(#\q)))))
           ;; 从临时页里打开一个**文件**：先关页（快照 = 只聊天）再放编辑区；
           ;; 顺序反了，文件会装进看不见的窗格。
           (eikonal.editor.base::open-path (namestring file))
           (sleep 0.2)
           (check "从 dired 页打开文件后：临时页关掉、编辑区可见"
                  (and (not (eikonal.editor.base::temporary-document-open-p frame))
                       (eikonal.editor.base::frame-editor-visible-p frame))
                  (format nil "page=~s editor=~s"
                          (eikonal.editor.base::temporary-document-open-p frame)
                          (eikonal.editor.base::frame-editor-visible-p frame)))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)
    (ignore-errors (uiop:delete-directory-tree root :validate t))))

(unless (report-audit :label "检查") (uiop:quit 1))
(format t "@@@ DIRED-OK~%")
(finish-output)
