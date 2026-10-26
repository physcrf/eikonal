;;; 包归档：本地目录归档、内置归档与 archive-contents.sexp 索引。
;;;
;;; Emacs 的包归档是 HTTP 上的 archive-contents + tar 文件；eikonal 第一阶段只支持
;;; **目录归档**：一个归档目录下有若干包目录，每个包目录带清单；如果归档根有
;;; archive-contents.sexp，就按索引读，否则扫描直接子目录。这样本地/内网/NFS 都能做
;;; 归档，也不需要为了装一个包引入 HTTP 客户端。
;;;
;;; 内置归档由 code/builtin-packages/ 与 code/themes/ 动态生成，不维护第二份索引。
(cl:in-package #:eikonal.package)

(defparameter *package-directory* nil
  "安装目录的覆盖值；NIL 表示 ~/.eikonal.d/packages/。测试/审计绑这个变量。")

(defun default-package-directory ()
  (merge-pathnames ".eikonal.d/packages/" (user-homedir-pathname)))

(defun package-directory ()
  "包安装目录：*PACKAGE-DIRECTORY* 或 ~/.eikonal.d/packages/。"
  (uiop:ensure-directory-pathname (or *package-directory*
                                      (default-package-directory))))

(defstruct (package-archive
             (:constructor make-package-archive
                 (name &key locations (priority 0))))
  "一个本地归档。LOCATIONS 可以是一个目录，也可以是多个根目录。"
  (name "local" :read-only t :type string)
  (locations '() :read-only t)
  (priority 0 :read-only t :type integer))

(defun %archive-locations (locations)
  (mapcar (lambda (location)
            (uiop:ensure-directory-pathname
             (uiop:parse-native-namestring (namestring location))))
          (if (listp locations) locations (list locations))))

(defun builtin-package-roots ()
  "随树发布的包根：代码目录下的 builtin-packages/ 与 themes/。

EIKONAL.PACKAGE 的源目录是 CODE/PACKAGE/，所以代码目录取它的上一级。"
  (let ((code (uiop:pathname-parent-directory-pathname
               (asdf:system-source-directory "eikonal.package"))))
    (list (merge-pathnames "builtin-packages/" code)
          (merge-pathnames "themes/" code))))

(defun user-archive-directories ()
  "~/.eikonal.d/archives/ 下的每个目录各算一个归档。"
  (let* ((root (merge-pathnames ".eikonal.d/archives/"
                                (user-homedir-pathname)))
         (archives '()))
    (when (uiop:directory-exists-p root)
      (dolist (directory (uiop:subdirectories root))
        (push (make-package-archive
               (string-downcase
                (car (last (pathname-directory directory))))
               :locations (list directory)
               :priority 10)
              archives)))
    (nreverse archives)))

(defun environment-archive-directories ()
  "EIKONAL_PACKAGE_ARCHIVE_PATH 里的目录，冒号分隔；每个目录一个归档。"
  (let ((value (uiop:getenv "EIKONAL_PACKAGE_ARCHIVE_PATH")))
    (if (and value (plusp (length value)))
        (loop for item in (uiop:split-string value :separator '(#\:))
              when (plusp (length item))
                collect (make-package-archive
                         "environment"
                         :locations (list (uiop:ensure-directory-pathname
                                           (uiop:parse-native-namestring item)))
                         :priority 20))
        '())))

(defparameter *package-archives* nil
  "归档列表；NIL 表示 DEFAULT-PACKAGE-ARCHIVES。")

(defun default-package-archives ()
  "内置归档 + 用户归档 + 环境变量归档，后者优先级更高。"
  (append (list (make-package-archive
                 "builtin"
                 :locations (builtin-package-roots)
                 :priority 0))
          (user-archive-directories)
          (environment-archive-directories)))

(defun package-archives ()
  (or *package-archives* (default-package-archives)))

;;; ---------------------------------------------------------------------------
;;; archive-contents.sexp
;;; ---------------------------------------------------------------------------

(defparameter +archive-contents-name+ "archive-contents.sexp")

(defun archive-contents-file (location)
  (merge-pathnames +archive-contents-name+ location))

(defun %descriptor-from-archive-entry (plist location archive builtin-p)
  "把索引里的一项 plist 变成描述符；有开发目录就优先读目录里的清单。"
  (let* ((name (string-downcase (string (or (getf plist :name)
                                            (error "归档项缺少 :NAME")))))
         (directory-name (or (getf plist :directory)
                             (format nil "~a-~a" name (getf plist :version))))
         (directory (merge-pathnames
                     (uiop:ensure-directory-pathname
                      (uiop:parse-native-namestring (namestring directory-name)))
                     location)))
    (or (package-dir-info directory :archive archive :builtin-p builtin-p)
        (%make-package-desc
         :name name
         :version (version-join (or (getf plist :version) "0.0.0"))
         :summary (or (getf plist :summary) (getf plist :description))
         :description (getf plist :description)
         :requires (normalize-requires (getf plist :requires))
         :systems (%string-list (getf plist :systems))
         :themes (%string-list (getf plist :themes))
         :modes (%string-list (getf plist :modes))
         :file-types (%string-list (getf plist :file-types))
         :kind (or (getf plist :kind)
                   (cond ((and (getf plist :systems) (getf plist :themes)) :bundle)
                         ((getf plist :systems) :runtime)
                         ((getf plist :themes) :theme)
                         (t :data)))
         :directory directory
         :archive archive
         :builtin-p builtin-p
         :source (archive-contents-file location)))))

(defun read-archive-contents (location &key archive builtin-p)
  "读一个归档位置：有 archive-contents.sexp 按索引，否则扫描直接子目录。"
  (let ((index (probe-file (archive-contents-file location))))
    (if index
        (let* ((contents (read-sexp-data index))
               (packages (getf contents :packages)))
          (unless packages
            (error "归档索引没有 :PACKAGES：~a" index))
          (loop for entry in packages
                collect (%descriptor-from-archive-entry
                         entry location archive builtin-p)))
        (let ((descriptors '()))
          ;; 归档根自己就是一个包目录的情况。
          (let ((self (package-dir-info location :archive archive
                                                 :builtin-p builtin-p)))
            (when self (push self descriptors)))
          (when (uiop:directory-exists-p location)
            (dolist (sub (uiop:subdirectories location))
              (let ((descriptor (package-dir-info sub :archive archive
                                                       :builtin-p builtin-p)))
                (when descriptor (push descriptor descriptors)))))
          (nreverse descriptors)))))

;;; ---------------------------------------------------------------------------
;;; 归档内容表
;;; ---------------------------------------------------------------------------

(defvar *package-archive-contents* (make-hash-table :test #'equalp)
  "包名 → 该名字在归档里的所有版本（高版本在前）。")

(defun archive-priority (archive-name)
  "归档的优先级；不在当前列表里按 0。"
  (or (loop for archive in (package-archives)
            when (string= archive-name (package-archive-name archive))
              return (package-archive-priority archive))
      0))

(defun %sort-descriptors (descriptors)
  (sort (copy-list descriptors)
        (lambda (left right)
          (cond ((version< (package-desc-version left)
                           (package-desc-version right))
                 nil)
                ((version< (package-desc-version right)
                           (package-desc-version left))
                 t)
                (t
                 ;; 同版本时高优先级归档（用户/环境）排在前面。
                 (> (archive-priority (package-desc-archive left))
                    (archive-priority (package-desc-archive right))))))))

(defun package-refresh-contents ()
  "重新扫描所有归档，填满 `*PACKAGE-ARCHIVE-CONTENTS*`；返回包描述符数量。"
  (let ((table (make-hash-table :test #'equalp))
        (count 0))
    (dolist (archive (package-archives))
      (dolist (location (%archive-locations (package-archive-locations archive)))
        (when (uiop:directory-exists-p location)
          (dolist (descriptor (read-archive-contents
                               location
                               :archive (package-archive-name archive)
                               :builtin-p (string= (package-archive-name archive)
                                                   "builtin")))
            (push descriptor (gethash (package-desc-name descriptor)
                                      table '()))
            (incf count)))))
    (maphash (lambda (name descriptors)
               (declare (ignore name))
               (setf descriptors (%sort-descriptors descriptors)))
             table)
    (setf *package-archive-contents* table)
    count))

(defun package-archive-contents (&optional name)
  "NAME 在归档里的版本列表（高版本在前）；不给 NAME 就返回整张表。"
  (if name
      (gethash (string-downcase (string name)) *package-archive-contents*)
      *package-archive-contents*))

(defun package-available-packages ()
  "每个包名取归档里最高的版本，按名字排序。"
  (sort (loop for descriptors being the hash-values of *package-archive-contents*
              collect (first descriptors))
        #'string-lessp :key #'package-desc-name))

(defun package-available-names ()
  (mapcar #'package-desc-name (package-available-packages)))

(defun package-available-package (name &optional requirement)
  "归档里满足 REQUIREMENT 的最高版本 NAME；没有就 NIL。"
  (let ((descriptors (package-archive-contents name)))
    (or (find-if (lambda (descriptor)
                   (version-requirement-satisfied-p
                    (package-desc-version descriptor)
                    requirement))
                 descriptors)
        (when descriptors
          (error 'package-version-error
                 :name name
                 :version (package-desc-version (first descriptors))
                 :requirement requirement)))))
