;;; A2：最小 Info 阅读器（`C-h i`）。
;;;
;;; 只做「找得到、读得了、能列出」三件事：扫描 Info 目录里的手册、把选中手
;;; 册的第一个节点渲染成只读 document；节点间跳转与索引下一轮再加。
;;; Info 文件的节点分隔符是 ^_（#\Sub）加一行 \x1f 标签，这里只把它们换成可读的
;;; 分隔线，正文原样显示。
(cl:in-package #:eikonal.editor.base)

(defparameter *info-directory-list* nil
  "Info 手册目录列表；NIL 表示按 `INFOPATH` 或系统默认。

测试直接绑它，不必改环境变量。")

(defparameter *info-window* nil
  "最近打开的 Info document 窗口；重复调用时复用。")

(defparameter *info-default-directories*
  '("/usr/share/info/" "/usr/local/share/info/" "/usr/share/doc/info/")
  "系统默认的 Info 目录（不存在的自动跳过）。")

(defun info-directories ()
  "这次要找的 Info 目录：显式绑定 → `INFOPATH` → 系统默认。"
  (or *info-directory-list*
      (let ((path (uiop:getenv "INFOPATH")))
        (when (and path (plusp (length path)))
          (loop for piece in (uiop:split-string path :separator '(#\:))
                when (plusp (length piece))
                  collect (uiop:ensure-directory-pathname piece))))
      *info-default-directories*))

(defun info-manual-files (&optional (directories (info-directories)))
  "DIRECTORIES 里的 Info 手册：((名字 . 路径) ...)，按名字排序。

只认未压缩的 `*.info`（`.gz` 需要解压库，下一轮再说）；`dir` 目录文件不算手册。"
  (let ((files '()))
    (dolist (directory directories)
      (let ((truename (ignore-errors (probe-file directory))))
        (when (and truename (uiop:directory-pathname-p truename))
          (dolist (path (ignore-errors
                          (directory (merge-pathnames "*.info" truename))))
            (let ((name (pathname-name path)))
              (unless (string= name "dir")
                (push (cons name path) files)))))))
    (sort files (lambda (a b) (string< (car a) (car b))))))

(defun info-file-text (path)
  "INFO 文件的正文：^_/\\x1f 节点标记换成可读的分隔线。"
  (let ((raw (uiop:read-file-string path :external-format :utf-8)))
    (with-output-to-string (out)
      (loop for line in (uiop:split-string raw :separator '(#\Newline))
            do (cond
                 ;; ^_ 开头是节点分隔（后面跟节点名）；换成一条分隔线。
                 ((and (> (length line) 0)
                       (char= (char line 0) (code-char 26)))
                  (format out "~%=== ~a ===~%"
                          (subseq line 1 (min (length line) 80))))
                 ;; \x1f 行是节点标签（含下一节点名字），先不显示。
                 ((and (> (length line) 0)
                       (char= (char line 0) (code-char 31)))
                  nil)
                 (t (write-string line out)
                    (terpri out)))))))

(defun info-listing-text (files)
  "FILES 的目录文本（给只读 document 用）。"
  (with-output-to-string (out)
    (format out "Info 手册（~d 本）~%~%" (length files))
    (dolist (entry files)
      (format out "  ~a~%" (car entry)))
    (format out "~%M-x info-open 手册名 打开一本。~%")))

(defun info-show-document (document &key (title "*Info*"))
  "把只读 DOCUMENT 开在 Info 窗口里（复用已开的窗口）。"
  (let ((frame *info-window*))
    (if (and frame
             (member (ignore-errors (eikonal.clim:frame-state frame))
                     '(:enabled :shrunk)))
        (progn
          (ignore-errors (eikonal.clim:raise-frame frame))
          frame)
        (setf *info-window*
              (open-read-only-document-session
               document :title title :command-table 'document-surface-table)))))

(defun info-show-listing (&optional (frame eikonal.clim:*application-frame*))
  "显示 Info 目录（手册列表）。"
  (declare (ignore frame))
  (let ((files (info-manual-files)))
    (if (null files)
        (mini:display-message "没有找到 Info 手册：看看 INFOPATH 或 /usr/share/info")
        (progn
          (info-show-document (eikonal.document:make-text-document
                               (info-listing-text files)))
          (mini:display-message "Info：~d 本手册" (length files))))))

(defun info-open-manual (name)
  "按名字（不带扩展名）打开一本 Info 手册；找不到报错。"
  (let ((entry (find name (info-manual-files) :key #'car :test #'string-equal)))
    (unless entry
      (error "没有这本 Info 手册：~a" name))
    (info-show-document (eikonal.document:make-text-document
                         (info-file-text (cdr entry)))
                        :title (format nil "*Info: ~a*" (car entry)))))

(eikonal.editor.base:define-command (com-info :name "Info manual list"
                                              :command-table global-table) ()
  "C-h i：列出 Info 手册。"
  (info-show-listing))

(eikonal.editor.base:define-user-command (info-open
                                          :name "Open an Info manual"
                                          :command-table global-table) ()
  "M-x info-open：问一本 Info 手册名并打开它的第一个节点。"
  (let ((name (read-minibuffer-line
               (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
               "Info manual: ")))
    (when (and name (plusp (length name)))
      (info-open-manual name))))

(tbl:set-key 'com-info 'global-table '((#\h :control) (#\i)))
