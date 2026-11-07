;;; grouped-audits.lisp --- 在一个镜像里顺序跑一组审计（Cut 3b）。
;;;
;;; 背景：每个审计都是一个独立脚本，自己 bootstrap + quickload。126 个审计要
;;; 各起一次 SBCL、各加载一次 eikonal 闭包，光启动就占了大半门禁时间。
;;;
;;; 这个 runner 只做一件事：加载一次闭包，然后顺序 load 组内的审计文件。
;;;
;;;   EIKONAL_GROUP_FILES="check-a.lisp check-b.lisp" \
;;;     sbcl --non-interactive --load grouped-audits.lisp
;;;
;;; 每个审计结束打印一行
;;;
;;;   @@@ GROUP-RESULT <名字> <exit>
;;;
;;; 审计里的 `(sb-ext:exit ...)` / `(uiop:quit ...)` 被换成本组的 throw：
;;; 一个审计的失败只结束它自己，不带走后面的审计。
;;;
;;; 约束（见 dev/README.md「分组审计」）：
;;;   - 组内审计必须能接受同一个镜像：不能断言「某个系统没有加载」；
;;;   - 组内审计共享 `*checks*` 计数器，runner 在每个审计前清零；
;;;   - SDL/CLIM 的 teardown 崩溃会带走整组，所以带窗口的审计不进组。

(cl:in-package #:cl-user)

(load (merge-pathnames "bootstrap.lisp" *load-truename*))

(defparameter *group-audit-directory*
  (merge-pathnames "audits/" (uiop:pathname-directory-pathname *load-truename*))
  "审计文件所在目录（本 runner 在 dev/，审计在 dev/audits/）。")

(defvar *group-status* 0)
(defvar *group-current* nil)
(defvar *group-results* '())
(defvar *group-real-exit* (symbol-function 'sb-ext:exit))

(defun group-exit (&key code &allow-other-keys)
  "审计里的 exit：记下状态并回到 runner，不结束进程。"
  (setf *group-status* (or code 0))
  (throw 'group-audit-done nil))

;; 只在 runner 进程里解锁：审计的退出要变成组内 throw，不能带走后面的审计。
(sb-ext:unlock-package '#:sb-ext)
(setf (symbol-function 'sb-ext:exit) #'group-exit)

;; UIOP 的 quit/exit 在部分 SBCL 版本里是独立函数，不走 SB-EXT:EXIT。
(dolist (name '("QUIT" "EXIT"))
  (let ((symbol (find-symbol name '#:uiop)))
    (when (and symbol (fboundp symbol))
      (setf (symbol-function symbol)
            (lambda (&optional (code 0))
              (group-exit :code code))))))

(defun group-arg-files ()
  (let ((value (uiop:getenv "EIKONAL_GROUP_FILES")))
    (when (and value (plusp (length value)))
      (remove "" (uiop:split-string value :separator '(#\space #\newline))
              :test #'string=))))

(let ((files (group-arg-files)))
  (unless files
    (format *error-output* "~&grouped-audits: EIKONAL_GROUP_FILES 为空~%")
    (funcall *group-real-exit* :code 2))
  ;; 外层的 catch 吸收「审计之外」的 throw（例如 --disable-debugger 的退出路径），
  ;; 那种情况按整组失败处理，而不是让 SBCL 进调试器。
  (catch 'group-audit-done
    (dolist (file files)
      (setf *group-current* file
            *group-status* 0)
      (when (boundp '*checks*) (setf *checks* 0))
      (when (boundp '*failures*) (setf *failures* 0))
      (format t "~&@@@ GROUP-START ~a~%" file)
      (finish-output)
      (let ((started (get-internal-real-time)))
        (catch 'group-audit-done
        (handler-case
            (load (merge-pathnames file *group-audit-directory*))
          (error (error)
            (format t "~&@@@ 出错 ~a: ~a~%" file error)
            (setf *group-status* 1))))
        (push (list file *group-status*) *group-results*)
        (format t "~&@@@ GROUP-RESULT ~a ~d ~d ~d ~d~%"
                file *group-status*
                (if (boundp '*checks*) *checks* 0)
                (if (boundp '*failures*) *failures* 0)
                (round (* 1000 (- (get-internal-real-time) started))
                       internal-time-units-per-second))
        (finish-output))))
  (let ((failed (remove-if (lambda (entry) (zerop (second entry))) *group-results*)))
    (format t "~&@@@ GROUP-SUMMARY 审计 ~d，失败 ~d~%"
            (length *group-results*) (length failed))
    (finish-output)
    (funcall *group-real-exit* :code (if failed 1 0))))
