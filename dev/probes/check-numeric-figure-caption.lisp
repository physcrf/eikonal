;;; check-numeric-figure-caption.lisp --- APS 图题注 FIG. 1. ，正文 xref 只要数字。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-numeric-figure-caption.lisp
;;;
;;; numeric style（PRB/PRL 这类数字引用论文）的图号应是裸数字：页面正文自己写
;;; "Fig. " 再接 xref（与 LaTeX \ref 一致），题注前缀则是 APS 的 "FIG. 1."。
;;; 以前图号一律是 generic 的 "图 ~d"：题注写成 "图 1"，正文写成 "Fig. 图 1"。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.image")
  (asdf:load-system "eikonal.eikon.generic"))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defun probe-document (style-name)
  (let* ((figure (eikonal.eikon:make-figure "missing.png"
                                            :caption "Spacetime network"
                                            :label "fig/bands"))
         (document (eikonal.eikon:make-eikon-document
                    :nodes (list (eikonal.document:make-inline-object figure))
                    :style (eikonal.eikon:find-eikon-style style-name)
                    :style-name style-name))
         (index (eikonal.eikon:eikon-cross-reference-index document))
         (entry (eikonal.eikon:cross-reference-entry-by-label index "fig/bands")))
    (list document figure entry)))

(let* ((parts (probe-document "numeric"))
       (document (first parts))
       (figure (second parts))
       (entry (third parts)))
  (check "numeric 图号是裸数字 1"
         (equal (eikonal.eikon:cross-reference-entry-number entry) "1")
         (format nil "~s" (eikonal.eikon:cross-reference-entry-number entry)))
  (check "numeric 正文 xref 只显示 1（正文已写 Fig. ）"
         (equal (eikonal.eikon:cross-reference-display-text
                 (eikonal.eikon:cross-reference "fig/bands") :document document)
                "1")
         (format nil "~s" (eikonal.eikon:cross-reference-display-text
                           (eikonal.eikon:cross-reference "fig/bands")
                           :document document)))
  (check "numeric 题注开头是 FIG. 1."
         (equal (eikonal.eikon:figure-resolved-caption figure :document document)
                "FIG. 1.  Spacetime network")
         (format nil "~s" (eikonal.eikon:figure-resolved-caption
                           figure :document document))))

(let* ((parts (probe-document "generic"))
       (document (first parts))
       (figure (second parts)))
  (check "generic 题注仍是 图 1（中文文档不变）"
         (equal (eikonal.eikon:figure-resolved-caption figure :document document)
                "图 1  Spacetime network")
         (format nil "~s" (eikonal.eikon:figure-resolved-caption
                           figure :document document))))

(format t "~&@@@ ~a/~a checks passed~%" (- *checks* *failures*) *checks*)
(uiop:quit (if (zerop *failures*) 0 1))
