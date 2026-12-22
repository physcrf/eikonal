;;; 包列表 / 描述文本：给 M-x list-packages 与审计共用，不碰界面。
(cl:in-package #:eikonal.package)

(defun package-status-string (name)
  "NAME 的状态：newer / installed / builtin / available / unknown。"
  (let ((installed (gethash (string-downcase (string name)) *package-alist*))
        (available (package-available-package name)))
    (cond
      ((and installed available
            (version< (package-desc-version installed)
                      (package-desc-version available)))
       "newer")
      (installed "installed")
      ((and available (package-desc-builtin-p available)) "builtin")
      (available "available")
      (t "unknown"))))

(defun package-names ()
  "已安装与归档里出现过的所有包名，按名字排序。"
  (package-initialize)
  (when (zerop (hash-table-count (package-archive-contents)))
    ; swallow-ok: package-refresh-contents 是可选的包目录刷新；失败时用现有目录信息
    (ignore-errors (package-refresh-contents)))
  (sort (remove-duplicates
         (append (package-installed-names)
                 (package-available-names))
         :test #'equal)
        #'string-lessp))

(defun package-summary-lines ()
  "一行一个包的摘要，第一行是表头；给 M-x list-packages 和审计用。"
  (package-initialize)
  (when (zerop (hash-table-count (package-archive-contents)))
    ; swallow-ok: package-refresh-contents 是可选的包目录刷新；失败时用现有目录信息
    (ignore-errors (package-refresh-contents)))
  (let ((lines (list (format nil "~a~18t~a~30t~a~44t~a~56t~a~68t~a"
                             "Name" "Version" "Status" "Runtime"
                             "Kind" "Summary"))))
    (dolist (name (package-names) (nreverse lines))
      (let* ((installed (gethash name *package-alist*))
             (available (package-available-package name))
             (descriptor (or installed available))
             (mark (if (member name *package-selected-packages* :test #'equal)
                       "*"
                       " ")))
        (push (format nil "~a~a~18t~a~30t~a~44t~a~56t~a~68t~a"
                      mark
                      name
                      (if descriptor (package-desc-version descriptor) "-")
                      (package-status-string name)
                      (or (package-runtime-status name) "-")
                      (if descriptor
                          (string-downcase
                           (string (package-desc-kind descriptor)))
                          "-")
                      (or (and descriptor (package-desc-summary descriptor)) ""))
              lines)))))

(defun %requirements-string (descriptor)
  (if (package-desc-requires descriptor)
      (format nil "~{~a~^, ~}"
              (mapcar (lambda (requirement)
                        (if (package-requirement-version requirement)
                            (format nil "~a ~a"
                                    (package-requirement-name requirement)
                                    (package-requirement-version requirement))
                            (package-requirement-name requirement)))
                      (package-desc-requires descriptor)))
      "-"))

(defun describe-package-lines (name)
  "DESCRIBE-PACKAGE 的文本行。"
  (package-initialize)
  (when (zerop (hash-table-count (package-archive-contents)))
    ; swallow-ok: package-refresh-contents 是可选的包目录刷新；失败时用现有目录信息
    (ignore-errors (package-refresh-contents)))
  (let* ((name (string-downcase (string name)))
         (installed (gethash name *package-alist*))
         (available (package-available-package name))
         (descriptor (or installed available)))
    (unless descriptor
      (error 'package-not-found-error :name name))
    (append
     (list (format nil "Package: ~a" name)
           (format nil "Version: ~a" (package-desc-version descriptor))
           (format nil "Status: ~a" (package-status-string name))
           (format nil "Kind: ~a"
                   (string-downcase (string (package-desc-kind descriptor))))
           (format nil "Selected: ~a"
                   (if (member name *package-selected-packages* :test #'equal)
                       "yes"
                       "no"))
           (format nil "Archive: ~a" (or (package-desc-archive descriptor) "-"))
           (format nil "Directory: ~a"
                   (if (package-desc-directory descriptor)
                       (namestring (package-desc-directory descriptor))
                       "-"))
           (format nil "Requires: ~a" (%requirements-string descriptor))
           (format nil "Systems: ~{~a~^, ~}"
                   (or (package-desc-systems descriptor) '("-")))
           (format nil "Themes: ~{~a~^, ~}"
                   (or (package-desc-themes descriptor) '("-")))
           (format nil "Modes: ~{~a~^, ~}"
                   (or (package-desc-modes descriptor) '("-")))
           (format nil "File types: ~{~a~^, ~}"
                   (or (package-desc-file-types descriptor) '("-")))
           "")
     (list (or (package-desc-description descriptor)
               (package-desc-summary descriptor)
               "")))))

;;; ---------------------------------------------------------------------------
;;; 推荐包集
;;; ---------------------------------------------------------------------------

(defparameter *recommended-packages*
  '("latex" "ebib" "pdf")
  "默认推荐安装的运行时包；eikonal.markdown/eikon/math/image/sketch 已并入 core。")

(defun install-recommended-packages (&key force)
  "安装推荐包集；返回实际处理的包名。"
  (package-initialize)
  (prog1 (copy-list *recommended-packages*)
    (dolist (name *recommended-packages*)
      (package-install name :force force))))
