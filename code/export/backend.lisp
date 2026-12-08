;;;; 后端协议与登记表。
;;;;
;;;; 一个后端只回答两件事：把一页写到文件、把一个文档（多页/单文件）写到目录。
;;;; 页面模型与排版在上游共用，后端不重新排版外观。
(cl:in-package #:eikonal.export)

(defclass export-backend ()
  ((name :initarg :name :reader export-backend-name))
  (:documentation "文件格式后端；NAME 是 :PNG / :SVG / :LATEX 这样的关键字。"))

;;; ---------------------------------------------------------------------------
;;; 导出 painter 不记 presentation
;;; ---------------------------------------------------------------------------
;;;
;;; GUI 的 presentation 钩子（eikonal.editor.base/typeset-hooks.lisp）特化在
;;; TYPESET-PAINTER 上——那是 GUI 唯一的 painter 类。导出后端的 painter 是它的子类，
;;; 于是也命中那三条方法，而它们要读 TYPESET-PAINTER-STREAM；SVG painter 只带画布，
;;; 那个槽是 unbound，导出当场崩（2026-11-27）。导出的是文件，没有可点击的
;;; presentation，所以这里给导出 painter 更具体的空方法。

(defclass export-painter () ()
  (:documentation "导出后端 painter 的共同标记类：presentation 钩子一律不记。"))

(defmethod tsclim:note-typeset-text-presentation
    ((painter export-painter) box x1 y1 x2 y2)
  (declare (ignore painter box x1 y1 x2 y2))
  nil)

(defmethod tsclim:note-typeset-object-presentation
    ((painter export-painter) box x1 y1 x2 y2)
  (declare (ignore painter box x1 y1 x2 y2))
  nil)

(defmethod tsclim:note-typeset-block-presentation
    ((painter export-painter) box x y width height)
  (declare (ignore painter box x y width height))
  nil)

(defgeneric backend-page (backend page pathname &key &allow-other-keys)
  (:documentation "把一页写成 PATHNAME；返回写出的 pathname。"))

(defgeneric backend-document (backend pages directory
                              &key document basename &allow-other-keys)
  (:documentation
   "把 PAGES（已选中的页）写进 DIRECTORY；默认每页一个文件。

单文件格式（LaTeX）特化这个方法，自己决定文件名。返回写出的 pathname 列表。")
  (:method ((backend export-backend) pages directory
            &key document basename dpi scale background base-text-style
              &allow-other-keys)
    (declare (ignore document))
    ;; DPI / SCALE / BACKGROUND 必须转给 BACKEND-PAGE：默认方法以前把它们丢了，
    ;; 于是 `export-document :dpi 72`、`:scale 2` 全部无效，PNG 永远是 96 dpi
    ;; 那一档（2026-11-27 对比 SVG 时才发现）。
    (let* ((extension (string-downcase (symbol-name (export-backend-name backend))))
           (total (length pages))
           (pathnames '()))
      (dolist (page pages (nreverse pathnames))
        (let ((pathname (export-page-filename directory basename
                                              (page-index page) extension total)))
          (push (backend-page backend page pathname
                              :base-text-style base-text-style
                              :dpi dpi :scale scale :background background)
                pathnames))))))

(defun register-export-backend (backend)
  "登记 BACKEND；同名后端替换旧的。返回 BACKEND。"
  (setf (gethash (export-backend-name backend) *export-backends*) backend)
  backend)

(defun find-export-backend (format &key (errorp t))
  "按 FORMAT 找后端；没有且 ERRORP 时发 EXPORT-UNSUPPORTED-FORMAT。"
  (let* ((format (normalize-export-format format))
         (backend (gethash format *export-backends*)))
    (cond (backend backend)
          (errorp (error 'export-unsupported-format :format format))
          (t nil))))

(defun render-page-to-file (backend page pathname &rest options)
  (apply #'backend-page backend page pathname options))

(defun export-page-filename (directory basename index extension total)
  "`<directory>/<basename>-<page>.<extension>`；页码补零到总页数的宽度。"
  (let* ((basename (or basename "page"))
         (width (max 1 (length (princ-to-string (max 1 total)))))
         (padded (format nil "~v,'0d" width index))
         (name (format nil "~a-~a.~a" basename padded extension))
         (pathname (merge-pathnames name (uiop:ensure-directory-pathname directory))))
    (ensure-directories-exist pathname)
    pathname))
