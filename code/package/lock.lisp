;;; 2026-11-02 LF1：本文件保留锁数据、时间/序列化与读写；
;;; 比较/报告/启动检查见 LOCK-VERIFY.LISP。
;;; 包锁文件：把当前已安装的包写成可读的 package-lock.sexp，并在启动时核对。
;;;
;;; 锁文件不是第二个安装数据库：安装状态仍以 <package-directory>/<name>-<version>/
;;; 目录为准。它只是一份「这次装了什么」的快照，用来发现版本/依赖漂移、缺包和
;;; 被禁用的包。第一版不参与依赖求解，也不把版本钉死；解析器仍按归档选版本。
;;;
;;; 格式（记录按包名排序，每条至少 name/version/systems/requires）：
;;;
;;;   (:format 1
;;;    :generated "2026-10-28T19:00:00+08:00"
;;;    :packages
;;;    ((:name "app" :version "1.0.0"
;;;      :systems ("eikonal.app")
;;;      :requires (("base" ">=1.0")))
;;;     ...))
;;;
;;; 写文件用同目录临时文件 + rename；写一半不会覆盖旧锁。安装/升级/删除成功后
;;; 自动刷新；启动时只报告，不阻断。
(cl:in-package #:eikonal.package)

(defparameter +package-lock-name+ "package-lock.sexp")

(defparameter +package-lock-format+ 1)

(defparameter *package-lock-clock* #'get-universal-time
  "生成锁文件时间戳用的时钟；审计绑成固定值，才能比较两次写的字节是否稳定。")

;;; ---------------------------------------------------------------------------
;;; 锁数据
;;; ---------------------------------------------------------------------------

(defstruct (package-lock-entry
             (:constructor %make-package-lock-entry
                 (&key name version systems requires)))
  "锁文件里的一条记录：名字、版本、系统与依赖。"
  (name "" :read-only t :type string)
  (version "0.0.0" :read-only t :type string)
  (systems '() :read-only t)
  (requires '() :read-only t))

(defstruct (package-lock
             (:constructor %make-package-lock
                 (&key (format +package-lock-format+) generated entries)))
  "一份读完的锁文件；ENTRIES 保持文件里的顺序。"
  (format +package-lock-format+ :read-only t)
  (generated nil :read-only t)
  (entries '() :read-only t))

(defstruct (package-lock-issue
             (:constructor %make-package-lock-issue
                 (&key kind name detail)))
  "一条锁检查发现的问题；KIND 是关键字，DETAIL 是给人看的说明。"
  (kind :unknown :read-only t)
  (name "" :read-only t :type string)
  (detail nil :read-only t))

(defstruct (package-lock-report
             (:constructor %make-package-lock-report
                 (&key (status :missing) file generated issues entries)))
  "一次锁检查的结果：STATUS 是 :OK / :MISSING / :STALE / :INVALID。"
  (status :missing :read-only t)
  (file nil :read-only t)
  (generated nil :read-only t)
  (issues '() :read-only t)
  (entries '() :read-only t))

(define-condition package-lock-error (error)
  ((file :initarg :file :reader package-lock-error-file)
   (reason :initarg :reason :reader package-lock-error-reason))
  (:report (lambda (condition stream)
             (format stream "包锁文件 ~a 无效：~a"
                     (package-lock-error-file condition)
                     (package-lock-error-reason condition)))))

(defun package-lock-file ()
  "锁文件位置：<package-directory>/package-lock.sexp。"
  (merge-pathnames +package-lock-name+ (package-directory)))

;;; ---------------------------------------------------------------------------
;;; 时间与序列化
;;; ---------------------------------------------------------------------------

(defun %lock-timezone-offset-string (zone)
  "把 CL 的时区（格林尼治以西的小时数）写成 +HH:MM/-HH:MM。"
  (let* ((minutes (round (* 60 (- zone))))
         (sign (if (minusp minutes) "-" "+"))
         (minutes (abs minutes)))
    (format nil "~a~2,'0d:~2,'0d" sign (floor minutes 60) (mod minutes 60))))

(defun %lock-timestamp (&optional (universal-time (funcall *package-lock-clock*)))
  "生成本地时间戳，带时区偏移，便于人读和跨机器比较。"
  (multiple-value-bind (second minute hour date month year day daylight-p zone)
      (decode-universal-time universal-time)
    (declare (ignore day daylight-p))
    (format nil "~4,'0d-~2,'0d-~2,'0dT~2,'0d:~2,'0d:~2,'0d~a"
            year month date hour minute second
            (%lock-timezone-offset-string zone))))

(defun %lock-entry-requirement-form (requirement)
  "依赖写成 (name) 或 (name \"constraint\")；读回时仍走 NORMALIZE-REQUIREMENT。"
  (let ((version (normalize-version-requirement
                  (package-requirement-version requirement))))
    (if version
        (list (package-requirement-name requirement) version)
        (list (package-requirement-name requirement)))))

(defun %lock-form (entries generated)
  `(:format ,+package-lock-format+
    :generated ,generated
    :packages
    ,(mapcar (lambda (entry)
               `(:name ,(package-lock-entry-name entry)
                 :version ,(package-lock-entry-version entry)
                 :systems (,@(package-lock-entry-systems entry))
                 :requires (,@(mapcar #'%lock-entry-requirement-form
                                      (package-lock-entry-requires entry)))))
             entries)))

(defun %write-sexp-data-atomically (pathname data &key before-rename)
  "把 DATA 写成 SEXP 到 PATHNAME：同目录临时文件 + rename。

BEFORE-RENAME 是给审计用的失败注入点；它抛错时临时文件会被删掉，旧文件原样保留。"
  (let* ((pathname (pathname pathname))
         (temporary (merge-pathnames
                     (format nil ".~a-~a-~a.tmp"
                             (pathname-name pathname)
                             (get-universal-time)
                             (random 1000000))
                     (uiop:pathname-directory-pathname pathname)))
         (complete nil))
    (ensure-directories-exist pathname)
    (unwind-protect
         (progn
           (with-open-file (stream temporary :direction :output
                                             :if-exists :supersede
                                             :if-does-not-exist :create
                                             :external-format :utf-8)
             (let ((*print-pretty* t)
                   (*print-circle* nil)
                   (*print-case* :downcase))
               (prin1 data stream)
               (terpri stream)))
           (when before-rename
             (funcall before-rename temporary))
           (uiop:rename-file-overwriting-target temporary pathname)
           (setf complete t)
           pathname)
      (unless complete
        (when (probe-file temporary)
          ; swallow-ok: 原子写失败后的临时文件清理
          (ignore-errors (delete-file temporary)))))))

;;; ---------------------------------------------------------------------------
;;; 读
;;; ---------------------------------------------------------------------------

(defun %parse-lock-entry (item file)
  (unless (and (listp item) (keywordp (first item)))
    (error 'package-lock-error :file file :reason "包记录必须是 plist"))
  (let ((name (getf item :name))
        (version (getf item :version))
        (systems (getf item :systems))
        (requires (getf item :requires)))
    (unless (or (stringp name) (symbolp name))
      (error 'package-lock-error :file file :reason "包记录缺少字符串 :NAME"))
    (unless (or (stringp version) (integerp version) (listp version))
      (error 'package-lock-error :file file
             :reason (format nil "包 ~a 缺少 :VERSION" name)))
    (unless (or (null systems) (listp systems))
      (error 'package-lock-error :file file
             :reason (format nil "包 ~a 的 :SYSTEMS 不是列表" name)))
    (unless (or (null requires) (listp requires))
      (error 'package-lock-error :file file
             :reason (format nil "包 ~a 的 :REQUIRES 不是列表" name)))
    (handler-case
        (%make-package-lock-entry
         :name (string-downcase (string name))
         :version (version-join version)
         :systems (mapcar (lambda (system) (string system)) systems)
         :requires (normalize-requires requires))
      (error (condition)
        (error 'package-lock-error :file file
               :reason (format nil "包 ~a 的记录无效：~a" name condition))))))

(defun %parse-lock-entries (items file)
  (let ((entries '())
        (seen (make-hash-table :test #'equal)))
    (dolist (item items (nreverse entries))
      (let ((entry (%parse-lock-entry item file)))
        (when (gethash (package-lock-entry-name entry) seen)
          (error 'package-lock-error :file file
                 :reason (format nil "包 ~a 有重复记录"
                                 (package-lock-entry-name entry))))
        (setf (gethash (package-lock-entry-name entry) seen) t)
        (push entry entries)))))

(defun package-read-lock (&optional (file (package-lock-file)))
  "读 FILE 里的锁文件；不存在或格式不对时抛 PACKAGE-LOCK-ERROR。"
  (let ((path (probe-file file)))
    (unless path
      (error 'package-lock-error :file file :reason "文件不存在"))
    (handler-case
        (let ((form (read-sexp-data path
                                    :package (find-package '#:cl-user))))
          (unless (and (listp form) (keywordp (first form)))
            (error 'package-lock-error :file file :reason "顶层必须是 plist"))
          (let ((format (getf form :format))
                (generated (getf form :generated))
                (packages (getf form :packages)))
            (unless (eql format +package-lock-format+)
              (error 'package-lock-error :file file
                     :reason (format nil "不支持的 :FORMAT ~s（期望 ~a）"
                                     format +package-lock-format+)))
            (unless (stringp generated)
              (error 'package-lock-error :file file
                     :reason "缺少字符串 :GENERATED"))
            (unless (listp packages)
              (error 'package-lock-error :file file
                     :reason "缺少列表 :PACKAGES"))
            (%make-package-lock
             :format format
             :generated generated
             :entries (%parse-lock-entries packages file))))
      (package-lock-error (condition)
        (error condition))
      (error (condition)
        (error 'package-lock-error :file file
               :reason (princ-to-string condition))))))

;;; ---------------------------------------------------------------------------
;;; 写
;;; ---------------------------------------------------------------------------

(defun %lock-entry-from-descriptor (descriptor)
  (%make-package-lock-entry
   :name (package-desc-name descriptor)
   :version (package-desc-version descriptor)
   :systems (copy-list (package-desc-systems descriptor))
   :requires (copy-list (package-desc-requires descriptor))))

(defun %sorted-lock-entries (entries)
  (sort (copy-list entries) #'string-lessp :key #'package-lock-entry-name))

(defun package-write-lock (&key (file (package-lock-file)))
  "把当前已安装包写成锁文件，返回路径。

记录按包名排序；写临时文件再 rename，旧锁不会被写一半。安装目录为空时也写一份
:PACKAGES NIL 的锁，表示「这里确实检查过」。"
  (package-initialize)
  (let* ((entries (%sorted-lock-entries
                   (mapcar #'%lock-entry-from-descriptor
                           (package-installed-packages))))
         (form (%lock-form entries (%lock-timestamp))))
    (%write-sexp-data-atomically file form)
    file))

