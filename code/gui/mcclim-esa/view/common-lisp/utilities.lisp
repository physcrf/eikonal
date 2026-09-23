;;; common-lisp view 各命令共用的 with-current-cursor-and-cache 宏：拿当前窗格
;;; 对应分析器的缓存、更新它，再绑定当前光标。
(cl:in-package #:eikonal.clim.view.common.lisp)

(defmacro with-current-cursor-and-cache
    ((cursor-variable cache-variable) &body body)
  (let ((view-variable (gensym))
        (climacs-view-variable (gensym))
        (analyzer-variable (gensym)))
    `(let* ((,view-variable
              (eikonal.clim:stream-default-view (frame:current-window)))
            (,climacs-view-variable (clim-base:climacs-view ,view-variable))
            (,analyzer-variable (base:analyzer ,climacs-view-variable))
            (,cache-variable (ip:cache ,analyzer-variable)))
       (base:update-view ,climacs-view-variable)
       (clim-base:with-current-cursor (,cursor-variable)
         ,@body))))
