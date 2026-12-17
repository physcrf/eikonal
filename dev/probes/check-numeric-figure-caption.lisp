;;; check-numeric-figure-caption.lisp --- APS 图/表题注 FIG. 1. / TABLE I.，正文 xref 只要编号。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-numeric-figure-caption.lisp
;;;
;;; numeric style（REVTeX aps/prb 这类数字引用论文）的图/表编号应是裸值：页面正文
;;; 自己写 "Fig. " / "Table " 再接 xref（与 \ref 一致）。以前图/表号一律是 generic
;;; 的 "图 ~d" / "表 ~d"：题注写成 "图 1" / "表 1"，正文写成 "Fig. 图 1"。
;;; 题注前缀由 style 的 :CAPTION-FORMAT 给出：FIG. 1. / TABLE I.；表号是罗马数字。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.image")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.export/latex"))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defparameter *asset*
  (namestring (merge-pathnames
               "../../code/gui/clim-esa/chat/assets/running-whale.png"
               *load-truename*)))

(defun write-page (name style)
  (let ((path (merge-pathnames
               (format nil "eikonal-caption-probe-~a.eikon" name)
               (uiop:temporary-directory))))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :if-does-not-exist :create
                              :external-format :utf-8)
      (format out "(preamble :version 1 :requires (\"eikonal.math\" \"eikonal.eikon\") :style :~(~a~))~%"
              style)
      (format out "(document~%")
      (format out "  (block :heading (list \"Introduction\") :attributes (list :heading-level 1))~%")
      (format out "  (figure ~s :caption \"Spacetime network\" :label \"fig/bands\")~%"
              *asset*)
      (format out "  (block :table (list \"rows\") :attributes (list :caption \"Parameters\" :label \"tab/p\"))~%")
      (format out "  (xref \"fig/bands\")~%")
      (format out "  (xref \"tab/p\")~%")
      (format out ")~%"))
    path))

(defun layout-has-text-p (document needle)
  (let ((layout nil))
    (eikonal.clim.raster-image:with-output-to-rgba-pattern
        (stream :width 500 :height 400)
      (let ((metrics (eikonal.editor.base:make-clim-metrics stream)))
        (setf layout (eikonal.typesetting:typeset-document document metrics :width 500))))
    (let ((text
            (with-output-to-string (out)
              (labels ((emit (box)
                         (cond
                           ((typep box 'eikonal.typesetting:text-box)
                            (write-string (eikonal.typesetting:text-box-string box) out)
                            (write-char #\Space out))
                           ((typep box 'eikonal.typesetting:block-box)
                            (mapc #'emit (eikonal.typesetting:vbox-children box)))
                           ((typep box 'eikonal.typesetting:line-box)
                            (mapc #'emit (eikonal.typesetting:line-box-boxes box))))))
                (mapc #'emit (coerce (eikonal.typesetting:layout-lines layout) 'list))))))
      (and (search needle text) t))))

(let* ((document (eikonal.eikon:eikon-document-load
                  (write-page "numeric" "numeric")))
       (index (eikonal.eikon:eikon-cross-reference-index document))
       (fig-entry (eikonal.eikon:cross-reference-entry-by-label index "fig/bands"))
       (tab-entry (eikonal.eikon:cross-reference-entry-by-label index "tab/p"))
       (figure (eikonal.eikon:cross-reference-entry-object fig-entry)))
  (check "numeric 图号是裸数字 1"
         (equal (eikonal.eikon:cross-reference-entry-number fig-entry) "1")
         (format nil "~s" (eikonal.eikon:cross-reference-entry-number fig-entry)))
  (check "numeric 表号是罗马数字 I"
         (equal (eikonal.eikon:cross-reference-entry-number tab-entry) "I")
         (format nil "~s" (eikonal.eikon:cross-reference-entry-number tab-entry)))
  (check "numeric 正文图 xref 只显示 1（正文已写 Fig. ）"
         (equal (eikonal.eikon:cross-reference-display-text
                 (eikonal.eikon:cross-reference "fig/bands") :document document)
                "1")
         (format nil "~s" (eikonal.eikon:cross-reference-display-text
                           (eikonal.eikon:cross-reference "fig/bands")
                           :document document)))
  (check "numeric 正文表 xref 只显示 I（正文已写 Table ）"
         (equal (eikonal.eikon:cross-reference-display-text
                 (eikonal.eikon:cross-reference "tab/p") :document document)
                "I")
         (format nil "~s" (eikonal.eikon:cross-reference-display-text
                           (eikonal.eikon:cross-reference "tab/p")
                           :document document)))
  (check "numeric 图题注开头是 FIG. 1."
         (equal (eikonal.eikon:figure-resolved-caption figure :document document)
                "FIG. 1.  Spacetime network")
         (format nil "~s" (eikonal.eikon:figure-resolved-caption
                           figure :document document)))
  (check "numeric 版面表题注含 TABLE I."
         (layout-has-text-p document "TABLE I.")
         nil)
  ;; 图是 inline object：版面不把它拆成 text-box，题注由 typeset 写入 figure 的
  ;; display-caption 再交给 DRAW-INLINE-OBJECT 画。
  (layout-has-text-p document "FIG.")
  (check "numeric 版面图题注是 FIG. 1.  Spacetime network"
         (equal (eikonal.eikon:figure-display-caption figure)
                "FIG. 1.  Spacetime network")
         (format nil "~s" (eikonal.eikon:figure-display-caption figure)))
  ;; 导出的 LaTeX 用 \caption*{前缀 题注}，前缀也要走 :CAPTION-FORMAT。
  (let* ((out (merge-pathnames "eikonal-caption-probe-export/"
                               (uiop:temporary-directory)))
         (tex (with-open-file (in (first (eikonal.eikon:eikon-export-latex
                                          document out :basename "probe"))
                                  :external-format :utf-8)
                (with-output-to-string (s)
                  (loop for line = (read-line in nil) while line
                        do (write-line line s))))))
    (check "numeric 导出的图题注是 FIG. 1."
           (and (search "FIG. 1." tex) t)
           nil)
    (check "numeric 导出的表题注是 TABLE I."
           (and (search "TABLE I." tex) t)
           nil)))

(let* ((document (eikonal.eikon:eikon-document-load
                  (write-page "generic" "generic")))
       (index (eikonal.eikon:eikon-cross-reference-index document))
       (fig-entry (eikonal.eikon:cross-reference-entry-by-label index "fig/bands"))
       (figure (eikonal.eikon:cross-reference-entry-object fig-entry)))
  (check "generic 图题注仍是 图 1（中文文档不变）"
         (equal (eikonal.eikon:figure-resolved-caption figure :document document)
                "图 1  Spacetime network")
         (format nil "~s" (eikonal.eikon:figure-resolved-caption
                           figure :document document)))
  (check "generic 表题注仍是 表 1（中文文档不变）"
         (layout-has-text-p document "表 1")
         nil))

(format t "~&@@@ ~a/~a checks passed~%" (- *checks* *failures*) *checks*)
(uiop:quit (if (zerop *failures*) 0 1))
