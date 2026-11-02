;;; 审计：布局从 document 节点来，不从 Cluffer 行来（目标 A / P3）。
;;;
;;;   sbcl --non-interactive --load check-layout-authority.lisp
;;;
;;; 静态验：
;;;   * typesetting 只依赖 eikonal.document，不依赖 cluffer；
;;;   * 编辑面与只读 document 窗口都调 TYPESET-DOCUMENT；
;;;   * code/ 里没有旧的 LAYOUT-DOCUMENT / DRAW-DOCUMENT 调用；
;;;   * line view 走只读 session（它是 source view，不是第二个编辑器）。
;;;
;;; 软换行（Cluffer 每行一个 line-break 节点）仍是已知的粒度问题，不在本审计里假装
;;; 解决；见 document-contract.md §6。
(cl:in-package #:cl-user)

(load (merge-pathnames "audit-support.lisp" *load-truename*))

(defparameter *root* (truename (merge-pathnames "../.." *load-truename*)))

(defun file-text (path)
  (with-open-file (stream path :external-format :utf-8)
    (with-output-to-string (out)
      (loop for line = (read-line stream nil nil)
            while line
            do (write-string line out)
               (terpri out)))))

(defun file-contains-p (path needle)
  (search needle (file-text path)))

(defun has-legacy-layout-call-p (path)
  "真正的旧布局调用；排除同名的 SLOT 定义（`(layout-document :initform ...)`）。"
  (with-open-file (stream path :external-format :utf-8)
    (loop for line = (read-line stream nil nil)
          while line
          for code = (subseq line 0 (or (position #\; line) (length line)))
          thereis (and (not (search ":initform" code))
                       (or (search "(layout-document " code)
                           (search "(draw-document " code)
                           (search "(eikonal.editor.base::layout-document " code)
                           (search "(eikonal.editor.base::draw-document " code))))))

(let* ((asd (merge-pathnames "code/typesetting/eikonal.typesetting.asd" *root*))
       (surface (merge-pathnames "code/gui/clim-esa/document-surface-layout.lisp" *root*))
       (window (merge-pathnames "code/gui/clim-esa/document-window.lisp" *root*))
       (engine (merge-pathnames "code/typesetting/engine-document.lisp" *root*))
       (main (merge-pathnames "code/gui/clim-esa/main-surface.lisp" *root*))
       (legacy
         (loop for path in (directory (merge-pathnames "code/**/*.lisp" *root*))
               when (has-legacy-layout-call-p path)
                 collect (enough-namestring path *root*))))
  (check "typesetting 依赖 eikonal.document"
         (file-contains-p asd "eikonal.document"))
  (check "typesetting 不依赖 cluffer"
         (not (file-contains-p asd "cluffer")))
  (check "编辑面用 typeset-document"
         (file-contains-p surface "(eikonal.typesetting:typeset-document"))
  (check "document 窗口用 typeset-document"
         (file-contains-p window "(eikonal.typesetting:typeset-document"))
  (check "typesetting 从 document 取节点"
         (file-contains-p engine "document-nodes"))
  (check "没有旧 layout-document / draw-document 调用"
         (null legacy)
         (format nil "~{~a~^, ~}" legacy))
  (check "line view 走只读 session"
         (file-contains-p main "make-read-only-session")))

(unless (report-audit :label "布局权威检查")
  (sb-ext:exit :code 1))
(format t "~&@@@ LAYOUT-AUTHORITY-OK~%")
(finish-output)
