;;; PS1.1 探针：autosave 的 headless 往返（写快照 → 读回 → 上限 → 坏快照 → 权限）。
;;;
;;;   sbcl --non-interactive --load dev/checks/check-autosave-roundtrip.lisp
;;;
;;; 不开窗口：只调 autosave 的纯函数，并把 EIKONAL_AUTOSAVE_DIR 指到临时目录。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

(defparameter *old-autosave-dir* (uiop:getenv "EIKONAL_AUTOSAVE_DIR"))
(defparameter *dir* (merge-pathnames "eikonal-autosave-check/"
                                     (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)
(setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR") (namestring *dir*))

(defun autosave-fn (name)
  (symbol-function (find-symbol name "EIKONAL.EDITOR.BASE")))

(defmacro autosave (name &rest arguments)
  `(funcall (autosave-fn ,name) ,@arguments))

(unwind-protect
     (progn
       ;; --- 1. 写 → 读 ------------------------------------------------------
       (let* ((source #P"/tmp/eikonal-ps1-source.txt")
              (file (autosave "AUTOSAVE-WRITE-SNAPSHOT"
                              "hello 世界" :text source 7 :write-time 12345))
              (read-back (autosave "AUTOSAVE-READ-FILE" file)))
         (check "写快照返回 .autosave 文件"
                (and (search ".autosave" (namestring file)) t))
         (check "读回正文/格式/路径/写盘时间"
                (and (string= "hello 世界" (getf read-back :text))
                     (eq :text (getf read-back :format))
                     (string= (namestring source)
                              (namestring (getf read-back :path)))
                     (= 12345 (getf read-back :write-time))))
         (check "autosave-files 列出这一份"
                (member file (autosave "AUTOSAVE-FILES") :test #'equal))
         (check "目录权限 0700"
                (= #o700 (logand #o777
                                 (sb-posix:stat-mode
                                  (sb-posix:stat
                                   (namestring (autosave "AUTOSAVE-DIRECTORY")))))))
         (check "快照文件权限 0600"
                (= #o600 (logand #o777
                                 (sb-posix:stat-mode
                                  (sb-posix:stat (namestring file)))))))
       ;; --- 2. 超过上限 ------------------------------------------------------
       (check "默认上限是 24,000,000 字符"
              (= 24000000
                 (symbol-value (find-symbol "+AUTOSAVE-MAX-CHARACTERS+"
                                            "EIKONAL.EDITOR.BASE"))))
       ;; 动态绑定小上限：与真实 24M 走同一行守卫，探针因此秒级。
       (let ((result (let ((eikonal.editor.base::+autosave-max-characters+ 4))
                       (handler-case
                           (autosave "AUTOSAVE-WRITE-SNAPSHOT"
                                     "toolong" :text #P"/tmp/eikonal-ps1-big.txt" 1)
                         (error (condition) condition)))))
         (check "超限被拒绝（条件而不是写半份）" (typep result 'error)))
       ;; --- 3. 坏快照走 :discard ---------------------------------------------
       (let* ((bad (merge-pathnames "broken-0000.autosave"
                                    (autosave "AUTOSAVE-DIRECTORY")))
              (condition nil)
              (entries nil))
         (ensure-directories-exist bad)
         (with-open-file (out bad :direction :output :if-exists :supersede)
           (write-string "not a snapshot" out))
         (setf condition
               (handler-case (autosave "AUTOSAVE-ENTRIES")
                 (error (caught) caught)))
         (check "坏快照让 autosave-entries 报条件" (typep condition 'error))
         (handler-bind ((error (lambda (caught)
                                 (declare (ignore caught))
                                 (invoke-restart :discard))))
           (setf entries (autosave "AUTOSAVE-ENTRIES")))
         (check "选 :discard 后跳过坏份并删除它（好快照还在）"
                (and (= 1 (length entries)) (not (probe-file bad)))))
       ;; --- 4. 保存后删快照：不存在时是静默 no-op ---------------------------
       (let ((before (eikonal.conditions:noted-error-count)))
         (autosave "AUTOSAVE-FORGET-SAVED-BUFFER" nil
                   #P"/tmp/eikonal-ps1-never-snapshotted.lisp")
         (check "删不存在的快照不报错（刚打开就保存的路径）"
                (= before (eikonal.conditions:noted-error-count))))
       (report-audit :label "autosave 往返"))
  (if *old-autosave-dir*
      (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR") *old-autosave-dir*)
      (sb-posix:unsetenv "EIKONAL_AUTOSAVE_DIR"))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))

(unless *check-runner-active*
  (uiop:quit (if (zerop *failures*) 0 1)))
