;;; check-math-svg-export.lisp --- formula glyph outlines in the SVG export path.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-math-svg-export.lisp
;;;
;;; The export layer records inline objects on an offscreen raster stream and
;;; then turns those output records into SVG.  A whole multi-contour formula
;;; glyph is recorded as EIKONAL.MATH's OUTLINE-CONTOURS-OUTPUT-RECORD; if the
;;; SVG emitter does not understand it, the page silently loses every formula
;;; glyph and leaves only rules.  This probe renders an AMS/\\mathbb formula
;;; and checks that the SVG contains the glyph paths and no failure comment.
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.export")
  (ql:quickload "eikonal.math" :silent t))

(defun export-formula-svg (formula path)
  (let* ((style (eikonal.clim:make-text-style :sans-serif :roman 26))
         (document (eikonal.eikon:make-eikon-document
                    :nodes (list (eikonal.document:make-block
                                  :paragraph
                                  (list (eikonal.document:make-inline-object
                                         (eikonal.math:make-math-formula
                                          (eikonal.math:latex-string->node formula)
                                          :style :display)))))))
         (device (eikonal.clim.raster-image:make-raster-device :width 32 :height 32))
         (stream (eikonal.clim:medium-sheet (eikonal.clim:device-medium device))))
    (unwind-protect
         (let ((pages (eikonal.export::document-pages
                       document
                       :page-size '(1000 842)
                       :margins '(200 20 20 20)
                       :stream stream
                       :style-context (eikonal.export::export-style-context
                                       stream :base-font-size 26))))
           (eikonal.export:render-page-svg (first pages) path
                                           :base-text-style style
                                           :text-as-paths t))
      (ignore-errors (eikonal.clim:device-end device)))))

(let* ((path (merge-pathnames "../../.scratch/check-math-svg-export.svg"
                              *load-truename*))
       (text (progn (export-formula-svg "\\mathbb{R}\\lesssim 1" path)
                    (uiop:read-file-string path :external-format :utf-8))))
  (check "formula SVG 含字形路径" (search "<path " text))
  (check "formula SVG 没有 inline-object 失败注释"
         (not (search "inline object failed" text)))
  (check "formula SVG 不是只有透明占位框" (> (length text) 5000))
  (format t "~&@@@ formula-svg-export：检查数 = ~d，失败数 = ~d~%"
          *checks* *failures*)
  (uiop:quit (if (zerop *failures*) 0 1)))
