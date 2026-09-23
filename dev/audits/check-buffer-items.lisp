;;; 审计 6：缓冲区能不能放非字符 item，渲染层能不能画。
;;;   sbcl --non-interactive --load check-buffer-items.lisp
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

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (cursor (eikonal.text.editing:point buffer)))
  ;; 先放字符，再放一个非字符 item
  (dolist (item (list #\H #\i 42))
    (handler-case (eikonal.cluffer:insert-item cursor item)
      (error (c) (format t "~&@@@ insert-item ~s 失败: ~a~%" item (type-of c)))))
  (format t "~&@@@ 行内容 = ~s~%"
          (eikonal.cluffer:items (eikonal.cluffer:find-line buffer 0)))
  (format t "~&@@@ 元素类型 = ~s~%"
          (array-element-type (eikonal.cluffer:items (eikonal.cluffer:find-line buffer 0))))

  (let* ((view (make-instance 'eikonal.syntax.fundamental:view
                              :buffer buffer))
         (analyzer (eikonal.base:analyzer view)))
    ;; 分析器（不涉及绘制）能不能处理
    (handler-case
        (progn
          (eikonal.base:update-view-from-analyzer view analyzer)
          (format t "~&@@@ fundamental 分析器: OK~%")
          (let* ((entry (first (eikonal.syntax.fundamental:prefix analyzer)))
                 (contents (eikonal.syntax.fundamental:contents entry)))
            (format t "~&@@@ 分析器里的 contents = ~s~%" contents)
            ;; 渲染层做的第一件事（View/fundamental/view.lisp:82）
            (format t "~&@@@ 渲染层的 (coerce contents 'string) -> ~a~%"
                    (handler-case (progn (coerce contents 'string) :ok)
                      (error (c) (list :error (type-of c)))))))
      (error (c) (format t "~&@@@ fundamental 分析器失败: ~a ~a~%" (type-of c) c)))))

(format t "~&@@@ DONE~%")
(finish-output)
