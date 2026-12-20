;;; 禁用/启用状态的落盘。
;;; 运行时表见 REGISTRY.LISP。
(cl:in-package #:eikonal.package)

;;; ---------------------------------------------------------------------------
;;; 禁用状态落盘
;;; ---------------------------------------------------------------------------

(defun runtime-package-state-disabled-p (name)
  "NAME 是否在状态文件里被标成禁用。"
  (member (string-downcase (string name)) *disabled-runtime-packages*
          :test #'string=))

(defun %read-runtime-package-state (file)
  (when (probe-file file)
    (handler-case
        (with-open-file (in file :direction :input :if-does-not-exist nil)
          (when in
            (let ((*read-eval* nil))
              (read in nil nil))))
      (error () nil))))

(defun load-runtime-package-state (&key (file *runtime-package-state-file*))
  "读 FILE 里的禁用包名；返回禁用列表。坏文件当空表。"
  (let* ((state (%read-runtime-package-state file))
         (names (and (listp state)
                     (mapcar (lambda (name) (string-downcase (string name)))
                             (getf state :disabled)))))
    (setf *disabled-runtime-packages* (remove-duplicates names :test #'string=))
    (dolist (descriptor (all-runtime-packages))
      (when (runtime-package-state-disabled-p
             (package-desc-name descriptor))
        (setf (package-desc-enabled-p descriptor) nil
              (package-desc-status descriptor) :disabled)))
    *disabled-runtime-packages*))

(defun save-runtime-package-state (&key (file *runtime-package-state-file*))
  "把禁用列表写回 FILE；临时文件 + rename，写一半不会留下坏文件。"
  (ensure-directories-exist file)
  (let ((temporary (merge-pathnames
                    (format nil ".runtime-packages-~a.tmp" (random 1000000))
                    (uiop:pathname-directory-pathname file))))
    (with-open-file (out temporary :direction :output
                                  :if-exists :supersede
                                  :if-does-not-exist :create)
      (let ((*print-pretty* t))
        (prin1 `(:format 1 :disabled
                 ,(sort (copy-list *disabled-runtime-packages*) #'string<))
               out)
        (terpri out)))
    (uiop:rename-file-overwriting-target temporary file)
    file))

(defun %note-runtime-package-disabled (name &key (disabled t))
  "更新内存状态并落盘；DISABLED 为 NIL 表示重新启用。"
  (let ((key (string-downcase (string name))))
    (if disabled
        (pushnew key *disabled-runtime-packages* :test #'string=)
        (setf *disabled-runtime-packages*
              (remove key *disabled-runtime-packages* :test #'string=)))
    ; swallow-ok: 禁用/启用状态已在内存更新；状态文件落盘是可选持久化
    (ignore-errors (save-runtime-package-state))
    key))

