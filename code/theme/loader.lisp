;;; 主题文件的查找与列表。
;;;
;;; 查找路径按优先级：随树发布的 code/themes/、用户 ~/.eikonal.d/themes/、
;;; EIKONAL_THEME_PATH（冒号分隔）、已安装包目录 ~/.eikonal.d/packages/<name>-<version>/
;;; 及其 themes/ 子目录。后扫到的同名文件覆盖先扫到的 —— 用户主题因此能盖住内置主题。
;;;
;;; 主题文件是普通 Lisp：LOAD 进来，里面 deftheme + custom-theme-set-faces +
;;; provide-theme。和 Emacs 一样，主题是用户权限下的代码，不假装是纯数据。
(cl:in-package #:eikonal.theme)

(defun builtin-theme-directory ()
  "随树发布的主题目录（CODE/THEMES/）。

系统源目录是 CODE/THEME/，所以主题目录取它的上一级再拼 THEMES。"
  (merge-pathnames "themes/"
                   (uiop:pathname-parent-directory-pathname
                    (asdf:system-source-directory "eikonal.theme"))))

(defun custom-theme-directory ()
  "用户主题目录：~/.eikonal.d/themes/。"
  (merge-pathnames ".eikonal.d/themes/" (user-homedir-pathname)))

(defun environment-theme-directories ()
  "EIKONAL_THEME_PATH 里的目录，冒号分隔；空项跳过。"
  (let ((value (uiop:getenv "EIKONAL_THEME_PATH")))
    (when (and value (plusp (length value)))
      (loop for item in (uiop:split-string value :separator '(#\:))
            when (plusp (length item))
              collect (uiop:ensure-directory-pathname
                       (uiop:parse-native-namestring item))))))

(defun installed-package-directories ()
  "安装包目录下每个包目录，以及各自的 themes/ 子目录。

这里不依赖 EIKONAL.PACKAGE：主题加载器只要能看见包目录即可，这样包管理器没加载时
也能用已经装好的主题。包管理器已经加载时优先问它，于是测试/用户改了安装目录也能
跟着变。"
  (let* ((package (find-package '#:eikonal.package))
         (package-function (and package
                                (find-symbol "PACKAGE-DIRECTORY"
                                             "EIKONAL.PACKAGE")))
         (root (if (and package-function (fboundp package-function))
                   ; swallow-ok: 已安装包目录探测是可选的主题发现元数据回落
                   (ignore-errors (funcall package-function))
                   (merge-pathnames ".eikonal.d/packages/"
                                    (user-homedir-pathname))))
         (directories '()))
    (when (uiop:directory-exists-p root)
      (dolist (package (uiop:subdirectories root))
        (push package directories)
        (let ((themes (merge-pathnames "themes/" package)))
          (when (uiop:directory-exists-p themes)
            (push themes directories)))))
    (nreverse directories)))

(defparameter *theme-load-path* nil
  "THEME-LOAD-PATH 的覆盖值；NIL 表示按默认路径动态计算。")

(defun theme-load-path ()
  "主题查找路径，按优先级从低到高。"
  (or *theme-load-path*
      (remove-duplicates
       (append (list (builtin-theme-directory)
                     (custom-theme-directory))
               (environment-theme-directories)
               (installed-package-directories))
       :test #'equal :key #'namestring)))

(defun %theme-file-candidates (name)
  (let ((key (theme-key name)))
    (remove-duplicates
     (list (format nil "~a-theme.lisp" key)
           (format nil "~a.lisp" key))
     :test #'equal)))

(defun %probe-theme-file (directory candidate)
  (let ((path (merge-pathnames candidate directory)))
    (and (probe-file path) path)))

(defun %directory-theme-files (directory candidate)
  "在 DIRECTORY、它的直接子目录和子目录的 themes/ 里找 CANDIDATE。"
  (or (%probe-theme-file directory candidate)
      (when (uiop:directory-exists-p directory)
        (loop for sub in (uiop:subdirectories directory)
              for direct = (%probe-theme-file sub candidate)
              for nested = (%probe-theme-file
                            (merge-pathnames "themes/" sub) candidate)
              when (or direct nested)
                return (or direct nested)))))

(defun theme-file (name)
  "按名字找主题文件；没有就 NIL。"
  (let ((candidates (%theme-file-candidates name)))
    (dolist (directory (reverse (theme-load-path)) nil)
      (dolist (candidate candidates)
        (let ((path (%directory-theme-files directory candidate)))
          (when path (return-from theme-file path)))))))

(defun %theme-file-name (path)
  "从 <name>-theme.lisp 或 <name>.lisp 取出主题名。"
  (let* ((name (pathname-name path))
         (suffix "-theme"))
    (if (and (>= (length name) (length suffix))
             (string= suffix name :start2 (- (length name) (length suffix))))
        (subseq name 0 (- (length name) (length suffix)))
        name)))

(defun %theme-files-in-directory (directory)
  (let ((files '()))
    (when (uiop:directory-exists-p directory)
      (dolist (sub (cons directory (uiop:subdirectories directory)))
        (dolist (candidate (list sub (merge-pathnames "themes/" sub)))
          (when (uiop:directory-exists-p candidate)
            (setf files
                  (nconc files
                         (directory (merge-pathnames "*-theme.lisp" candidate))
                         ;; LOAD-THEME 也认 <name>.lisp；列表/补全要跟它一致。
                         (directory (merge-pathnames "*.lisp" candidate))))))))
    (remove-duplicates files :test #'equal)))

(defun available-theme-names ()
  "查找路径里能看见的主题名，包含已经加载但文件已不在的主题。"
  (let ((names (loop for directory in (theme-load-path)
                     append (loop for path in (%theme-files-in-directory directory)
                                  collect (%theme-file-name path)))))
    (dolist (theme (all-themes))
      (pushnew (theme-name theme) names :test #'equal))
    (sort (remove-duplicates names :test #'equal) #'string-lessp)))

;;; ---------------------------------------------------------------------------
;;; 主题元数据（主题也是包：有 eikonal-package.sexp 就读，没有就靠主题自己的文档）
;;; ---------------------------------------------------------------------------

(defun %theme-manifest-path (path)
  (let ((directory (uiop:pathname-directory-pathname path)))
    (or (probe-file (merge-pathnames "eikonal-package.sexp" directory))
        (let ((parent (uiop:pathname-parent-directory-pathname directory)))
          (unless (equal (namestring parent) (namestring directory))
            (probe-file (merge-pathnames "eikonal-package.sexp" parent)))))))

(defun read-theme-manifest (path)
  "读主题目录里的 eikonal-package.sexp；没有就 NIL。文件按数据读。"
  (let ((manifest (and path (%theme-manifest-path path))))
    (when manifest
      (with-open-file (stream manifest :direction :input
                                       :external-format :utf-8)
        (let ((*read-eval* nil)
              (*package* (find-package '#:keyword)))
          (read stream nil nil))))))

(defun theme-description (name)
  (let ((theme (find-theme name))
        (path (theme-file name)))
    (or (and theme (theme-documentation theme))
        (let ((manifest (read-theme-manifest path)))
          (and manifest (getf manifest :description)))
        "")))

(defun theme-version (name)
  (let ((manifest (read-theme-manifest (theme-file name))))
    (or (and manifest (getf manifest :version)) "-")))

(defun theme-summary-lines ()
  "一行一个主题的摘要，第一行是表头；给 M-x list-themes 和审计用。"
  (let ((lines (list (format nil "~a~20t~a~32t~a~48t~a"
                             "Name" "Version" "Status" "Description"))))
    (dolist (name (available-theme-names) (nreverse lines))
      (push (format nil "~a~20t~a~32t~a~48t~a"
                    name
                    (theme-version name)
                    (if (theme-enabled-p name) "enabled" "available")
                    (theme-description name))
            lines))))

(defun describe-theme-lines (name)
  "DESCRIBE-THEME 的文本行。"
  (let ((theme (find-theme name))
        (path (theme-file name)))
    (unless (or theme path)
      (error 'theme-not-found-error :name name))
    (list (format nil "Theme: ~a" (theme-key name))
          (format nil "Status: ~a" (if (theme-enabled-p name)
                                       "enabled"
                                       "available"))
          (format nil "Version: ~a" (theme-version name))
          (format nil "File: ~a" (if path (namestring path) "-"))
          (format nil "Faces: ~d"
                  (if theme
                      (hash-table-count (theme-face-settings theme))
                      0))
          (format nil "Variables: ~d"
                  (if theme
                      (length (theme-variable-settings theme))
                      0))
          ""
          (or (and theme (theme-documentation theme))
              (theme-description name)))))
