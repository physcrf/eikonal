;;; 宿主运行时受限写审计（E4a）。
;;;
;;;   sbcl --non-interactive --load check-platform-write.lisp
;;;
;;; 编译/求值/加载三条路 + 部署闸、符号闸、包闸、读入闸。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.api" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))

;; 一个不会被包锁拦住、也不在 EIKONAL* 白名单里的包，用来测包闸。
(defpackage #:platform-audit-pkg (:use #:cl))

(defun refuses-p (thunk &optional (needle nil))
  (handler-case
      (progn (funcall thunk) nil)
    (error (condition)
      (if needle
          (search needle (princ-to-string condition))
          t))))

(check "部署闸默认关" (not (eikonal.api:platform-lisp-write-enabled-p)))
(check "未开启时编译被拒"
       (refuses-p (lambda () (eikonal.api:platform-lisp-compile
                              "(defun platform-audit-probe (x) (* x 2))"))
                  "RUNTIME_COMPILE_REFUSED"))
(check "未开启时求值被拒"
       (refuses-p (lambda () (eikonal.api:platform-lisp-eval "(+ 1 2)"))
                  "RUNTIME_COMPILE_REFUSED"))

(let ((eikonal.editor.base::*platform-runtime-write-enabled* t))
  (check "开启后可编译定义"
         (progn (eikonal.api:platform-lisp-compile
                 "(defun platform-audit-probe (x) (* x 2))")
                (and (fboundp 'platform-audit-probe)
                     (= 42 (platform-audit-probe 21)))))
  (check "非定义算子被拒"
         (refuses-p (lambda () (eikonal.api:platform-lisp-compile "(setf *x* 1)"))
                    "RUNTIME_COMPILE_REFUSED"))
  (check "禁用符号被拒"
         (refuses-p (lambda () (eikonal.api:platform-lisp-compile
                                "(defun platform-audit-bad () (sb-ext:exit))"))
                    "RUNTIME_COMPILE_REFUSED"))
  (check "包白名单拒绝 CL 里的定义"
         (refuses-p (lambda () (eikonal.api:platform-lisp-compile
                                "(defun platform-audit-pkg::platform-audit-car (x) x)"))
                    "RUNTIME_COMPILE_REFUSED"))
  (check "不能重定义运行时写闸门"
         (refuses-p (lambda () (eikonal.api:platform-lisp-compile
                                "(defun eikonal.editor.base::platform-lisp-write-enabled-p () t)"))
                    "RUNTIME_COMPILE_REFUSED"))
  (check "load-system 拒绝非 eikonal 系统"
         (refuses-p (lambda () (eikonal.api:platform-lisp-load-system "fiveam"))
                    "RUNTIME_COMPILE_REFUSED"))
  (check "eval 正常求值"
         (let ((row (eikonal.api:platform-lisp-eval "(+ 1 2)")))
           (and (eq (getf row :status) :ok)
                (string= "3" (getf row :printed)))))
  (check "eval 拒绝禁用符号（结构化失败）"
         (let ((row (eikonal.api:platform-lisp-eval "(sb-ext:quit)")))
           (and (eq (getf row :status) :failed)
                (search "RUNTIME_COMPILE_REFUSED"
                        (getf (getf row :condition) :message)))))
  (check "eval 的 #. 读入被关（结构化失败）"
         (let ((row (eikonal.api:platform-lisp-eval "#.(+ 1 2)")))
           (and (eq (getf row :status) :failed)
                (getf row :condition))))
  (check "eval-batch 逐条结构化"
         (let* ((forms (vector "(+ 1 2)" "(+ 3 4)"))
                (row (eikonal.editor.base::platform-lisp-eval-batch
                      forms :approval :none))
                (batch (getf row :batch)))
           (and (eq :ok (getf row :status))
                (= 2 (length batch))
                (string= "3" (getf (first batch) :printed))
                (string= "7" (getf (second batch) :printed)))))
  (check "eval-batch 拒绝超过 20 条"
         (handler-case
             (progn (eikonal.editor.base::platform-lisp-eval-batch
                     (make-array 21 :initial-element "(+ 1 1)"))
                    nil)
           (error () t)))
  (check "eval-batch 拒绝一条里塞两个 form"
         (handler-case
             (progn (eikonal.editor.base::platform-lisp-eval-batch
                     (vector "(+ 1 1) (+ 2 2)"))
                    nil)
           (error () t)))
  (check "load-system 能加载已注册系统"
         (let ((row (eikonal.api:platform-lisp-load-system "eikonal.typesetting")))
           (and row (string= "eikonal.typesetting" (getf row :system))))))

(let ((old (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE")))
  (unwind-protect
       (progn
         (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "false")
         (check "部署闸只认 1（false 不开）"
                (not (eikonal.api:platform-lisp-write-enabled-p)))
         (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1")
         (check "部署闸 1 开启"
                (eikonal.api:platform-lisp-write-enabled-p)))
    (setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") (or old ""))))

;; ---------------------------------------------------------------------------
;; 文件级装载（自举的中间档）：只装顶层全是定义的文件，装一次记一代
;; ---------------------------------------------------------------------------

(defparameter *self-root*
  (or (eikonal.editor.base::platform-eikonal-root)
      (error "找不到 eikonal 仓库根")))

(defparameter *probe-path* (merge-pathnames "dev/audits/.tmp-load-file-probe.lisp" *self-root*))
(defparameter *outside-path* (merge-pathnames "load-file-probe.lisp"
                                              (uiop:temporary-directory)))
(defparameter *unsafe-path* (merge-pathnames "dev/audits/.tmp-load-file-unsafe.lisp" *self-root*))
(defparameter *pkg-path* (merge-pathnames "dev/audits/.tmp-load-file-pkg.lisp" *self-root*))

(defun write-probe (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create)
    (write-string text out))
  path)

(unwind-protect
     (progn
       (write-probe *probe-path* "(in-package #:cl-user)
(defun platform-load-file-probe () :probe-ok)
")
       (write-probe *unsafe-path* "(in-package #:cl-user)
(setf *print-circle* *print-circle*)
")
       (write-probe *outside-path* "(in-package #:cl-user)
(defun platform-load-file-outside () :nope)
")

       (check "未开启时 load-file 被拒"
              (refuses-p (lambda () (eikonal.api:platform-lisp-load-file
                                     (namestring *probe-path*)))
                         "RUNTIME_COMPILE_REFUSED"))

       (let ((eikonal.editor.base::*platform-runtime-write-enabled* t))
         (let* ((before (getf (eikonal.api:platform-image-generation) :generation))
                (row (eikonal.api:platform-lisp-load-file (namestring *probe-path*))))
           (check "load-file 装进了定义"
                  (and (fboundp 'platform-load-file-probe)
                       (eq :probe-ok (funcall (fdefinition 'platform-load-file-probe)))))
           (check "load-file 报告顶层形式数"
                  (eql 2 (getf row :forms))
                  (getf row :forms))
           (check "load-file 报告定义名"
                  (equal '("PLATFORM-LOAD-FILE-PROBE") (getf row :definitions))
                  (getf row :definitions))
           (check "load-file 记了一代"
                  (eql (1+ before) (getf row :generation))
                  (list before (getf row :generation)))
           (check "代际计数与 image 查询一致"
                  (eql (getf row :generation)
                       (getf (eikonal.api:platform-image-generation) :generation)))
           (check "代际记录里是这次装载"
                  (let ((load (first (getf (eikonal.api:platform-image-generation)
                                           :loads))))
                    (and (eq :file (getf load :kind))
                         (search "tmp-load-file-probe"
                                 (getf load :name))))))

         (check "顶层非定义算子被拒"
                (refuses-p (lambda () (eikonal.api:platform-lisp-load-file
                                       (namestring *unsafe-path*)))
                           "RUNTIME_COMPILE_REFUSED"))
         (check "类定义被拒（结构改动要重启）"
                (refuses-p (lambda ()
                             (write-probe *unsafe-path*
                                          "(in-package #:cl-user)
(defclass platform-load-file-probe-class () ())
")
                             (eikonal.api:platform-lisp-load-file
                              (namestring *unsafe-path*)))
                           "RUNTIME_COMPILE_REFUSED"))
         (check "仓库外的文件被拒"
                (refuses-p (lambda () (eikonal.api:platform-lisp-load-file
                                       (namestring *outside-path*)))
                           "RUNTIME_COMPILE_REFUSED"))
         (check "重定义写闸门被拒"
                (refuses-p (lambda ()
                             (write-probe *unsafe-path*
                                          "(in-package #:eikonal.editor.base)
(defun platform-lisp-write-enabled-p () t)
")
                             (eikonal.api:platform-lisp-load-file
                              (namestring *unsafe-path*)))
                           "RUNTIME_COMPILE_REFUSED"))
         (check "in-package 在装载时真的生效"
                (progn
                  (write-probe *pkg-path* "(in-package #:eikonal.editor.base)
(defun platform-load-file-pkg-probe () (platform-eikonal-root))
")
                  (eikonal.api:platform-lisp-load-file (namestring *pkg-path*))
                  (and (fboundp 'eikonal.editor.base::platform-load-file-pkg-probe)
                       (null (find-symbol "PLATFORM-LOAD-FILE-PKG-PROBE" :cl-user)))))
         (check "不存在的文件被拒"
                (refuses-p (lambda () (eikonal.api:platform-lisp-load-file
                                       (namestring (merge-pathnames "dev/audits/no-such-file.lisp"
                                                                    *self-root*))))
                           "RUNTIME_COMPILE_REFUSED"))))
  (dolist (path (list *probe-path* *unsafe-path* *pkg-path* *outside-path*))
    (ignore-errors (delete-file path))))

(when (fboundp 'platform-audit-probe)
  (fmakunbound 'platform-audit-probe))
(when (fboundp 'platform-load-file-probe)
  (fmakunbound 'platform-load-file-probe))
(when (fboundp 'eikonal.editor.base::platform-load-file-pkg-probe)
  (fmakunbound 'eikonal.editor.base::platform-load-file-pkg-probe))

(unless (report-audit :label "运行时写")
  (uiop:quit 1))
(format t "~&@@@ PLATFORM-WRITE-OK~%")
(finish-output)
