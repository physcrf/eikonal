;;; 验证「核心与语言扩展解耦」：
;;;   1. 只加载核心 -> 不应有任何 Common Lisp 分析/视图系统被拉进来；
;;;   2. 加载 second-climacs-extensions -> 扩展进入，并且立刻可用。
;;;   sbcl --non-interactive --load check-extensions.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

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

(defun loaded-p (name)
  (let ((system (asdf:find-system name nil)))
    (and system (asdf:component-loaded-p system))))

;;; 这些包在核心加载前还不存在，所以按名字在运行时查找，避免读时依赖。
(defun base-view-class (extension)
  (funcall (fdefinition (find-symbol "VIEW-CLASS" "EIKONAL.BASE"))
           extension))

(defun report-state (label)
  (format t "~&@@@ ===== ~a =====" label)
  (dolist (name '("eikonal.clim"
                  "eikonal.syntax.fundamental"
                  "eikonal.syntax.common.lisp"
                  "eikonal.clim.common.lisp.view"
                  "eikonal.extensions"))
    (format t "~&@@@   ~36a 已加载 = ~a~%" name (loaded-p name)))
  (format t "~&@@@   ~36a 存在 = ~a~%" "包 SECOND-CLIMACS-SYNTAX-COMMON-LISP"
          (not (null (find-package "EIKONAL.SYNTAX.COMMON.LISP"))))
  (format t "~&@@@   ~36a = ~a~%" "view-class \"lisp\"" (base-view-class "lisp"))
  (format t "~&@@@   ~36a = ~a~%" "view-class \"asd\"" (base-view-class "asd")))

;;; --- 1. 只要核心 ---------------------------------------------------------
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))
(report-state "只加载核心 second-climacs-clim")

;;; --- 2. 核心在没有扩展时也能真的建视图、分析 -----------------------------
(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (view (make-instance 'eikonal.syntax.fundamental:view
                            :buffer buffer)))
  (eikonal.base:update-view-from-analyzer
   view (eikonal.base:analyzer view))
  (format t "~&@@@ 核心视图 = ~a，analyzer = ~a，行数 = ~a~%"
          (type-of view)
          (type-of (eikonal.base:analyzer view))
          (eikonal.cluffer:line-count buffer)))

;;; --- 3. 扩展进入 ---------------------------------------------------------
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.extensions" :silent t))
(report-state "加载 second-climacs-extensions 之后")

;;; --- 4. 扩展进入后，CL 视图确实能工作 -----------------------------------
(defparameter *file*
  #p"/home/crf/.quicklisp/local-projects/eikonal/code/gui/mcclim-esa/view/fundamental/view.lisp")

(let* ((buffer (eikonal.base:make-empty-standard-buffer)))
  (with-open-file (s *file*)
    (eikonal.base:fill-buffer-from-stream (eikonal.text.editing:point buffer) s))
  (let* ((view (make-instance (eikonal.base:view-class "lisp")
                              :buffer buffer))
         (analyzer (eikonal.base:analyzer view))
         (cache (eikonal.incrementalist:cache analyzer)))
    (eikonal.incrementalist:update analyzer)
    (format t "~&@@@ 扩展视图 = ~a，cache 行数 = ~a，总宽 = ~a~%"
            (type-of view) (eikonal.incrementalist:line-count cache)
            (eikonal.incrementalist:total-width cache))
    (let ((wads 0)
          (misspelled 0))
      (labels ((walk (wad)
                 (incf wads)
                 (when (and (typep wad 'eikonal.incrementalist:word-wad)
                            (eikonal.incrementalist:misspelled wad))
                   (incf misspelled))
                 (dolist (child (eikonal.incrementalist:children wad)) (walk child))))
        (let ((wad (eikonal.syntax.common.lisp:first-top-level-wad cache)))
          (loop while wad do (walk wad)
                           (setf wad (eikonal.incrementalist:right-sibling wad)))))
      (format t "~&@@@ 扩展解析结果: wad 数 = ~a, 拼写标记 = ~a~%"
              wads misspelled))))

(format t "~&@@@ DONE~%")
(finish-output)
