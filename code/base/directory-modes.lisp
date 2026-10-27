;;; 目录级模式覆盖（DIRECTORY-MODES）：项目目录里的 `.eikonal-modes`。
;;;
;;; 这是 Emacs `dir-locals` / Lem 项目配置在 eikonal 里的最小对应物：一个目录可以放一份
;;;
;;;   (:file-types (("foo" . my-mode))
;;;    :file-names (("Makefile" . makefile-mode))
;;;    :interpreters (("python3" . python-mode))
;;;    :mode fallback-mode)
;;;
;;; 文件按 Lisp 读，但 `*read-eval*` 关掉，`*package*` 绑到 KEYWORD：所以没写包名的
;;; `my-mode` 读成 `:MY-MODE`，再按名字 `FIND-MODE` —— 配置不必知道模式定义在哪个包。
;;;
;;; 匹配顺序（在一个目录内）：精确文件名 → 后缀 → shebang → `:mode` 兜底。从文件所在
;;; 目录往上找，**最近的目录先赢**；某个目录没有匹配就继续往上。整条查找在
;;; `FIND-MODE-FOR-PATHNAME` 里排在显式 `-*- mode:` 之后、全局关联之前。
(cl:in-package #:eikonal.base)

(defparameter +directory-modes-filename+ ".eikonal-modes"
  "目录级模式配置的文件名。")

(defun directory-modes-file (directory)
  "DIRECTORY 里的 `.eikonal-modes` 路径（不保证存在）。"
  (merge-pathnames +directory-modes-filename+
                   (uiop:ensure-directory-pathname directory)))

(defun %directory-modes-plist-p (value)
  (and (listp value)
       (loop for tail on value by #'cddr
             always (and (consp tail) (keywordp (car tail))))))

(defun read-directory-modes (file)
  "读 FILE 里的目录模式配置；读不了/形状不对就给 NIL 并 warning。

`*read-eval*` 关掉：这不是可执行配置文件，只是数据。"
  (handler-case
      (with-open-file (stream file :direction :input
                                   :external-format :utf-8
                                   :if-does-not-exist nil)
        (when stream
          (let ((*read-eval* nil)
                (*package* (find-package '#:keyword)))
            (let ((form (read stream nil nil)))
              (cond ((null form) nil)
                    ((%directory-modes-plist-p form) form)
                    (t (warn "~a：不是 (:KEY VALUE ...) 形式的目录模式配置，忽略。"
                             file)
                       nil))))))
    (error (condition)
      (warn "~a：读不了目录模式配置（~a），忽略。" file condition)
      nil)))

(defun %directory-mode-match (config pathname name lines)
  "在 CONFIG 里给 PATHNAME 找一个模式；没有就给 NIL。"
  (declare (ignore pathname))
  (flet ((resolve (designator) (%mode-designator-mode designator)))
    (or (loop for (file-name . designator) in (getf config :file-names)
              when (equal (%normalize-name file-name) (%normalize-name name))
                return (resolve designator))
        (let ((normalized (%normalize-name name))
              (best nil)
              (best-length -1))
          (dolist (pair (getf config :file-types) best)
            (let ((suffix (concatenate 'string "."
                                       (%normalize-type (car pair)))))
              (when (and (> (length suffix) best-length)
                         (%string-ends-with-p normalized suffix))
                (setf best pair
                      best-length (length suffix)))))
          (and best (resolve (cdr best))))
        (and lines
             (loop for line in lines
                   for program = (%shebang-program line)
                   when program
                     do (let ((designator
                                (cdr (assoc (%normalize-name program)
                                            (getf config :interpreters)
                                            :test #'equal))))
                          (when designator
                            (return (resolve designator))))))
        (resolve (getf config :mode)))))

(defun find-directory-mode-for-pathname (pathname &optional lines)
  "从 PATHNAME 所在目录往上找 `.eikonal-modes`，返回最近匹配到的模式对象。

LINES 是文件前缀（给 shebang 用）；不给就现读。目录本身不找，返回 NIL。"
  (when (uiop:directory-exists-p pathname)
    (return-from find-directory-mode-for-pathname nil))
  ;; 相对路径的 parent 会变成 (:relative :back :back …)，无限向上；先按当前
  ;; 工作目录锚成绝对路径，既符合“从文件所在目录往上找”的语义，也避免死循环。
  (let* ((pathname (let ((pathname (pathname pathname)))
                   (if (uiop:absolute-pathname-p pathname)
                       pathname
                       (merge-pathnames pathname (uiop:getcwd)))))
         (name (file-namestring pathname))
         (lines (or lines (%file-prefix-lines pathname)))
         (directory (uiop:pathname-directory-pathname pathname)))
    (loop
      (let* ((file (directory-modes-file directory))
             (config (and (probe-file file) (read-directory-modes file)))
             (mode (and config
                        (%directory-mode-match config pathname name lines))))
        (when mode (return mode)))
      (let ((parent (uiop:pathname-parent-directory-pathname directory)))
        (when (or (null parent) (equal parent directory))
          (return nil))
        (setf directory parent)))))

(defun all-directory-modes-files (directory)
  "DIRECTORY 及其祖先里的 `.eikonal-modes`，最近的在前；给诊断/审计用。"
  (let ((found '())
        (directory (uiop:ensure-directory-pathname directory)))
    (loop
      (let ((file (directory-modes-file directory)))
        (when (probe-file file) (push file found)))
      (let ((parent (uiop:pathname-parent-directory-pathname directory)))
        (when (or (null parent) (equal parent directory))
          (return (nreverse found)))
        (setf directory parent)))))
