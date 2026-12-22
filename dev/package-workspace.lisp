;;; 包工作区：发现与 eikonal 同级 checkout 的包仓库，并绑定包系统的查找路径。
;;;
;;; 这是开发辅助，不参与编辑器构建；默认不加载任何包。
(cl:in-package #:cl-user)

(defparameter *workspace-package-names*
  '("latex" "ebib" "pdf" "loom")
  "与 eikonal 同级 checkout 的包仓库名（不含 eikonal. 前缀）。

UD3 起 eikonal.eikon、eikonal.math 与 image/sketch 都已并入 core；
eikonal.markdown 也已在 core 仓的 code/markdown/；现在是
latex/ebib/pdf/loom 四个同级可安装包（P6 跨包联调的可选包）。")

(defparameter *workspace-root*
  ;; 在 load 时算好：*LOAD-TRUENAME* 只在加载期间有值。
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-parent-directory-pathname
    (uiop:pathname-directory-pathname *load-truename*)))
  "本 checkout 的上一级，即所有 eikonal.* checkout 所在目录。")

(defun workspace-root ()
  *workspace-root*)

(defun workspace-package-checkout (name)
  "NAME 包仓库目录；不存在返回 NIL。"
  (let ((directory (merge-pathnames (format nil "eikonal.~a/" name)
                                    (workspace-root))))
    (and (uiop:directory-exists-p directory) directory)))

(defun workspace-package-directories ()
  "所有存在的包仓库根；每个根自己带清单。"
  (loop for name in *workspace-package-names*
        for directory = (workspace-package-checkout name)
        when directory collect directory))

(defun workspace-package-archive ()
  "把同级包 checkout 当成一个目录归档。"
  (eikonal.package:make-package-archive
   "workspace"
   :locations (workspace-package-directories)
   :priority 30))

(defun load-workspace-package (name &key force)
  "在当前镜像里按开发 checkout 加载 NAME 包（不安装、不复制）。
调用前 EIKONAL.PACKAGE 必须已加载。"
  (let* ((directories (workspace-package-directories))
         (eikonal.package:*package-directories* directories)
         (eikonal.package:*package-archives*
           (list (workspace-package-archive))))
    (eikonal.package:package-initialize :force t)
    (eikonal.package:load-package name :force force)))
