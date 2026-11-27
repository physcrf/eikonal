;;;; 依赖审计：基础系统不加载 editor/eikon/latex/math。
(in-package #:eikonal.export.tests)

(defun direct-dep-names (system)
  "SYSTEM 的直接依赖名（字符串）；忽略 :FEATURE/:VERSION 包装。"
  (loop for dependency in (asdf:system-depends-on (asdf:find-system system))
        for name = (cond ((stringp dependency) dependency)
                         ((and (consp dependency)
                               (stringp (second dependency)))
                          (second dependency)))
        when name collect name))

(defun system-closure (system &optional (seen '()))
  "SYSTEM 的递归依赖系统名（字符串），去重。"
  (let ((name (asdf:component-name (asdf:find-system system))))
    (if (member name seen :test #'string=)
        seen
        (let ((seen (cons name seen)))
          (dolist (dependency (direct-dep-names system))
            (when (asdf:find-system dependency nil)
              (setf seen (system-closure dependency seen))))
          seen))))

(defun dependency-tests ()
  (format t "~&--- dependencies ---%")
  (let ((closure (system-closure "eikonal.export")))
    (dolist (forbidden '("eikonal.editor" "eikonal.eikon" "eikonal.latex"
                         "eikonal.math" "eikonal.image" "eikonal.api"))
      (check (format nil "基础系统不依赖 ~a" forbidden)
             (not (member forbidden closure :test #'string=))
             (format nil "closure=~s" closure)))
    (check "基础系统依赖共享绘制层 eikonal.typesetting.clim"
           (member "eikonal.typesetting.clim" closure :test #'string=)))
  (let ((latex-closure (system-closure "eikonal.export/latex")))
    (check "LaTeX 后端单独成系统"
           (member "eikonal.export/latex" latex-closure :test #'string=))
    (check "LaTeX 后端依赖 eikonal.eikon 的语义投影"
           (member "eikonal.eikon" latex-closure :test #'string=))))
