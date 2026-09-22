;;; 验证「核心与语言扩展解耦」：
;;;   1. 只加载核心 -> 不应有任何 Common Lisp 分析/视图系统被拉进来；
;;;   2. 加载 second-climacs-extensions -> 扩展进入，并且立刻可用。
;;;   sbcl --non-interactive --load check-extensions.lisp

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
  (funcall (fdefinition (find-symbol "VIEW-CLASS" "SECOND-CLIMACS-BASE"))
           extension))

(defun report-state (label)
  (format t "~&@@@ ===== ~a =====" label)
  (dolist (name '("second-climacs-clim"
                  "second-climacs-syntax-fundamental"
                  "second-climacs-syntax-common-lisp"
                  "second-climacs-clim-common-lisp-view"
                  "second-climacs-extensions"))
    (format t "~&@@@   ~36a 已加载 = ~a~%" name (loaded-p name)))
  (format t "~&@@@   ~36a 存在 = ~a~%" "包 SECOND-CLIMACS-SYNTAX-COMMON-LISP"
          (not (null (find-package "SECOND-CLIMACS-SYNTAX-COMMON-LISP"))))
  (format t "~&@@@   ~36a = ~a~%" "view-class \"lisp\"" (base-view-class "lisp"))
  (format t "~&@@@   ~36a = ~a~%" "view-class \"asd\"" (base-view-class "asd")))

;;; --- 1. 只要核心 ---------------------------------------------------------
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "second-climacs-clim" :silent t))
(report-state "只加载核心 second-climacs-clim")

;;; --- 2. 核心在没有扩展时也能真的建视图、分析 -----------------------------
(let* ((buffer (second-climacs-base:make-empty-standard-buffer))
       (view (make-instance 'second-climacs-syntax-fundamental:view
                            :buffer buffer)))
  (second-climacs-base:update-view-from-analyzer
   view (second-climacs-base:analyzer view))
  (format t "~&@@@ 核心视图 = ~a，analyzer = ~a，行数 = ~a~%"
          (type-of view)
          (type-of (second-climacs-base:analyzer view))
          (cluffer:line-count buffer)))

;;; --- 3. 扩展进入 ---------------------------------------------------------
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "second-climacs-extensions" :silent t))
(report-state "加载 second-climacs-extensions 之后")

;;; --- 4. 扩展进入后，CL 视图确实能工作 -----------------------------------
(defparameter *file*
  #p"/home/crf/.quicklisp/local-projects/eikonal/Code/GUI/McCLIM-ESA/View/Fundamental/view.lisp")

(let* ((buffer (second-climacs-base:make-empty-standard-buffer)))
  (with-open-file (s *file*)
    (second-climacs-base:fill-buffer-from-stream (text.editing:point buffer) s))
  (let* ((view (make-instance (second-climacs-base:view-class "lisp")
                              :buffer buffer))
         (analyzer (second-climacs-base:analyzer view))
         (cache (incrementalist:cache analyzer)))
    (incrementalist:update analyzer)
    (format t "~&@@@ 扩展视图 = ~a，cache 行数 = ~a，总宽 = ~a~%"
            (type-of view) (incrementalist:line-count cache)
            (incrementalist:total-width cache))
    (let ((wads 0)
          (misspelled 0))
      (labels ((walk (wad)
                 (incf wads)
                 (when (and (typep wad 'incrementalist:word-wad)
                            (incrementalist:misspelled wad))
                   (incf misspelled))
                 (dolist (child (incrementalist:children wad)) (walk child))))
        (let ((wad (second-climacs-syntax-common-lisp:first-top-level-wad cache)))
          (loop while wad do (walk wad)
                           (setf wad (incrementalist:right-sibling wad)))))
      (format t "~&@@@ 扩展解析结果: wad 数 = ~a, 拼写标记 = ~a~%"
              wads misspelled))))

(format t "~&@@@ DONE~%")
(finish-output)
