;;; 审计：dired 的文件系统层与 document 构造（P0，无窗口）。
;;;
;;;   sbcl --non-interactive --load check-dired.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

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
                  (and (equal "d sub/" (eikonal.editor.base::dired-entry-line sub-entry))
                       (equal "l link -> a.txt"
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
    (ignore-errors (uiop:delete-directory-tree root :validate t)))))

(unless (report-audit :label "检查") (uiop:quit 1))
(format t "@@@ DIRED-OK~%")
(finish-output)
