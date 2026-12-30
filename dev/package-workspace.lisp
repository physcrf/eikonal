;;; 包工作区：发现与 eikonal 同级 checkout 的包仓库，并绑定包系统的查找路径。
;;;
;;; 这是开发辅助，不参与编辑器构建；默认不加载任何包。
;;;
;;; 包位置只在 dev/package-locations.tsv 维护一份（shell/python 工具读同一份表）：
;;; archive 行是归档/可安装集合（pdf/ebib/latex/loom），runtime 行是只作为运行时包
;;; 的 wiki/rag。knowledge 子包（ebib/wiki/rag）在 eikonal.knowledge/ 下一层。
(cl:in-package #:cl-user)

(defparameter *workspace-root*
  ;; 在 load 时算好：*LOAD-TRUENAME* 只在加载期间有值。
  (uiop:pathname-parent-directory-pathname
   (uiop:pathname-parent-directory-pathname
    (uiop:pathname-directory-pathname *load-truename*)))
  "本 checkout 的上一级，即所有 eikonal.* checkout 所在目录。")

(defparameter *workspace-package-locations-file*
  (merge-pathnames "package-locations.tsv"
                   (uiop:pathname-directory-pathname *load-truename*))
  "包位置表：name、相对 workspace 根的目录、archive/runtime 角色。")

(defun read-workspace-package-locations ()
  "读 `*workspace-package-locations-file*`；每行返回 (NAME RELATIVE ROLE)。"
  (with-open-file (in *workspace-package-locations-file* :external-format :utf-8)
    (loop for line = (read-line in nil nil)
          while line
          when (and (plusp (length line))
                    (not (char= (char line 0) #\#)))
            collect (let ((fields (uiop:split-string line :separator '(#\Tab))))
                      (list (first fields) (second fields) (third fields))))))

(defparameter *workspace-package-locations*
  (read-workspace-package-locations)
  "所有运行时包：((NAME RELATIVE ROLE) ...)，顺序与 package-locations.tsv 一致。")

(defparameter *workspace-package-names*
  (loop for (name relative role) in *workspace-package-locations*
        when (and role (string= role "archive"))
          collect name)
  "归档/可安装集合的仓库名（不含 eikonal. 前缀）。

UD3 起 eikonal.eikon、eikonal.math 与 image/sketch 都已并入 core；
eikonal.markdown 也已在 core 仓的 code/markdown/；现在是
latex/ebib/pdf/loom 四个可安装包（P6 跨包联调的可选包）。
ebib 的 checkout 在 eikonal.knowledge/ 下，目录来自 package-locations.tsv。")

(defun workspace-root ()
  *workspace-root*)

(defun workspace-package-checkout (name)
  "NAME 包仓库目录（位置来自 package-locations.tsv）；不存在返回 NIL。
NAME 也接受 runtime 行的 wiki/rag。"
  (let ((relative (second (assoc name *workspace-package-locations*
                                 :test #'string=))))
    (when relative
      (let ((directory (merge-pathnames (concatenate 'string relative "/")
                                        (workspace-root))))
        (and (uiop:directory-exists-p directory) directory)))))

(defun workspace-package-directories ()
  "归档/可安装集合中所有存在的包仓库根；每个根自己带清单。"
  (loop for name in *workspace-package-names*
        for directory = (workspace-package-checkout name)
        when directory collect directory))

(defun workspace-package-archive ()
  "把归档/可安装集合的同级包 checkout 当成一个目录归档。"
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
