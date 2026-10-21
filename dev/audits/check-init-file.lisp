;;; 审计：用户初始化文件（~/.eikonal.d/config.lisp，像 .emacs）。
;;;
;;; 验的是启动时读初始化文件这条路：
;;;
;;;   * INIT-FILE-PATHNAME 就是 ~/.eikonal.d/config.lisp，旧位置仍作为兜底；
;;;   * LOAD-INIT-FILE 真的把文件当 Lisp 跑（副作用看得见），并返回读了的路径；
;;;   * 读的时候 *PACKAGE* 绑在 CL-USER；
;;;   * 文件不存在给 NIL，什么都不做；
;;;   * 文件报错不把编辑器挡在门外（报告后返回路径，不往上传）；
;;;   * run.sh 不再 shell-source 它（里面已经是 Lisp）。
;;;
;;;   sbcl --non-interactive --load check-init-file.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (label ok &optional detail)
  (incf *checks*)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *failures*)))

;;; 临时初始化文件里的副作用落在这些全局上；文件在 CL-USER 包里读，所以这些名字直接可见。
(defvar *init-check-marker* nil)
(defvar *init-check-package* nil)

(defun write-temp-init (name content)
  "把初始化文件 CONTENT 写进临时目录，返回路径。"
  (let ((pathname (merge-pathnames name (uiop:temporary-directory))))
    (with-open-file (stream pathname :direction :output
                                     :if-exists :supersede
                                     :if-does-not-exist :create)
      (write-string content stream))
    pathname))

;;; ---------------------------------------------------------------------------
;;; 1. 路径
;;; ---------------------------------------------------------------------------

(check "初始化文件首选路径就是 ~/.eikonal.d/config.lisp"
       (equal (eikonal.editor.base:init-file-pathname)
              (merge-pathnames ".eikonal.d/config.lisp" (user-homedir-pathname))))

(check "旧的首选路径 ~/.eikonalrc 仍保留兜底"
       (equal (eikonal.editor.base::old-init-file-pathname)
              (merge-pathnames ".eikonalrc" (user-homedir-pathname))))

(check "更旧的 XDG 路径 ~/.config/eikonal/init.lisp 仍保留兜底"
       (equal (eikonal.editor.base::legacy-init-file-pathname)
              (uiop:xdg-config-home "eikonal" "init.lisp")))

;;; ---------------------------------------------------------------------------
;;; 2. 真的当 Lisp 跑：设环境变量 + 两个只有 CL-USER 里看得见的副作用
;;; ---------------------------------------------------------------------------

(let* ((pathname
         (write-temp-init
          "eikonal-init-check-ok.lisp"
          "(cl:setf (uiop:getenv \"EIKONAL-INIT-CHECK\") \"yes\")
(cl:setf *init-check-marker* t)
(cl:setf *init-check-package* cl:*package*)
"))
       (result (eikonal.editor.base:load-init-file :pathname pathname)))
  (check "LOAD-INIT-FILE 返回读了的路径" (equal result pathname)
         (format nil "~s" result))
  (check "文件里的 Lisp 真的跑了（marker）" (and *init-check-marker* t))
  (check "初始化文件能设环境变量" (string= (uiop:getenv "EIKONAL-INIT-CHECK") "yes"))
  (check "读的时候 *PACKAGE* 绑在 CL-USER"
         (eq *init-check-package* (find-package :cl-user))
         (format nil "~s" *init-check-package*)))

;;; ---------------------------------------------------------------------------
;;; 3. 文件不存在：什么都不做、给 NIL
;;; ---------------------------------------------------------------------------

(let ((missing (merge-pathnames "eikonal-init-check-missing.lisp"
                                (uiop:temporary-directory))))
  (when (probe-file missing) (delete-file missing))
  (check "文件不存在给 NIL"
         (null (eikonal.editor.base:load-init-file :pathname missing))))

;;; ---------------------------------------------------------------------------
;;; 4. 文件报错：报告后继续（返回路径，不往上传）
;;; ---------------------------------------------------------------------------

(let* ((pathname (write-temp-init "eikonal-init-check-broken.lisp"
                                  "(cl:error \"审计故意扔的错\")"))
       (result (eikonal.editor.base:load-init-file :pathname pathname)))
  (check "初始化文件报错不挡启动（返回路径）" (equal result pathname)))

;;; ---------------------------------------------------------------------------
;;; 5. run.sh 不再 source 它
;;; ---------------------------------------------------------------------------

(let* ((run-sh (merge-pathnames "../../run.sh" *load-truename*))
       (text (with-open-file (stream run-sh)
               (let ((string (make-string (file-length stream))))
                 (read-sequence string stream)
                 string))))
  (check "run.sh 不再 source .eikonalrc"
         (not (search ". \"$HOME/.eikonalrc\"" text)))
  (check "run.sh 说明它现在是 Lisp 初始化文件"
         (and (search "load-init" text :test #'char-equal) t)))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
