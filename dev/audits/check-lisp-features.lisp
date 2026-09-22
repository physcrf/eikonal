;;; 审计「Lisp 编辑」相关能力在已构建镜像里到底有没有：只加载、不开窗。
;;;   sbcl --non-interactive --load check-lisp-features.lisp

(load (merge-pathnames "setup.lisp"
                       (merge-pathnames ".quicklisp/"
                                        (user-homedir-pathname))))

(defparameter *workspace* #p"/home/crf/.quicklisp/local-projects/")
(defparameter *fasl* (merge-pathnames "_second-climacs-fasl/" *workspace*))

(setf asdf:*user-cache* (merge-pathnames "user-cache/" *fasl*))
(asdf:initialize-output-translations
 `(:output-translations
   (,(merge-pathnames "**/*.*" *workspace*)
    ,(merge-pathnames "**/*.*" *fasl*))
   :inherit-configuration))
(asdf:initialize-source-registry
 `(:source-registry
   (:tree ,*workspace*)
   :inherit-configuration))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "second-climacs-clim" :silent t))

(format t "~&@@@ quickload OK~%")

(defun audit-one (label form)
  (format t "~&@@@ ~a = ~s~%" label
          (handler-case (eval form) (error (c) (list :error (type-of c))))))

(format t "~&@@@ ===== 已加载的系统 =====")
(dolist (n '("second-climacs-clim"
            "second-climacs-syntax-common-lisp"
            "second-climacs-syntax-common-lisp-indentation"
            "second-climacs-buffer-compilation"))
  (let ((s (asdf:find-system n nil)))
    (format t "~&@@@   ~a: 存在=~a 已加载=~a~%" n (not (null s))
            (and s (asdf:component-loaded-p s)))))

(format t "~&@@@ ===== 缩进 =====")
(audit-one "fboundp indent-line" '(fboundp 'second-climacs-syntax-common-lisp:indent-line))
(audit-one "fboundp compute-form-indentation"
           '(fboundp 'second-climacs-syntax-common-lisp::compute-form-indentation))
(audit-one "fboundp com-indent-line (GUI)"
           '(fboundp 'second-climacs-clim-view-common-lisp::com-indent-line))

(format t "~&@@@ ===== 命令表 common-lisp-table 里有什么 =====")
(let ((names '()))
  (ignore-errors
   (clim:map-over-command-table-commands
    (lambda (name &rest args) (declare (ignore args)) (push name names))
    (clim:find-command-table 'second-climacs-clim-view-common-lisp::common-lisp-table)))
  (format t "~&@@@   共 ~a 个命令:~%@@@   ~s~%" (length names)
          (sort (mapcar #'string names) #'string<)))

(format t "~&@@@ ===== 求值 / 编译 / REPL / 撤销 =====")
(dolist (p '("COM-EVAL-DEFUN" "COM-EVAL-REGION" "COM-COMPILE-DEFUN" "COM-LOAD-FILE"
             "COM-SLIME" "COM-SWANK" "COM-EXTENDED-COMMAND" "COM-SWITCH-TO-BUFFER"
             "COM-UNDO" "COM-QUERY-REPLACE" "COM-ISEARCH-FORWARD-REGEXP"))
  (let ((found '()))
    (dolist (pkg '("SECOND-CLIMACS-CLIM-BASE" "SECOND-CLIMACS-CLIM-VIEW-COMMON-LISP"
                   "SECOND-CLIMACS-SYNTAX-COMMON-LISP" "TEXT.EDITING" "CLIM"))
      (multiple-value-bind (sym status) (find-symbol p pkg)
        (when (and sym status (fboundp sym)) (push (list pkg p) found))))
    (format t "~&@@@   ~a -> ~a~%" p (or found :none))))

(format t "~&@@@ ===== text.editing 的 undo/redo 符号 =====")
(dolist (n '("UNDO" "REDO" "SNAPSHOT" "HISTORY"))
  (multiple-value-bind (sym status) (find-symbol n "TEXT.EDITING")
    (format t "~&@@@   ~a -> ~a~%" n (if sym (list status) :none))))

(format t "~&@@@ ===== TEXT.EDITING/EXPRESSION 包导出 =====")
(audit-one "导出符号"
           '(let ((r '()))
              (do-external-symbols (s "TEXT.EDITING/EXPRESSION") (push (symbol-name s) r))
              (sort r #'string<)))

(format t "~&@@@ DONE~%")
(finish-output)
