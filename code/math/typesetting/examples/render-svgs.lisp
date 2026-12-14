;;;; render-svgs.lisp — render representative formulas to SVG files
;;;;
;;;; Usage:  sbcl --non-interactive --load examples/render-svgs.lisp
;;;;
;;;; Each formula is compiled to a TeX mlist and typeset by mlist_to_hlist;
;;;; the boxes are then emitted as SVG by render.lisp. Output goes to
;;;; examples/output/<name>.svg plus an index.html gallery.

(in-package :cl-user)

(require :asdf)
(asdf:load-system :eikonal.math)
(asdf:load-system :eikonal.math/typesetting-tests)

(in-package :eikonal.math.typesetting.tests)

(defparameter *output-dir*
  (merge-pathnames "output/"
                   (make-pathname :directory
                                  (pathname-directory *load-truename*))))

(defun ensure-output-dir ()
  (ensure-directories-exist *output-dir*))

(defun f-char (family code) (tree-char family code))

(defparameter *formulas*
  `((:char-x              . ,(lambda () (typeset-tree (f-char 1 120))))
    (:superscript         . ,(lambda () (typeset-tree
                                         (make-superscript-tree (f-char 1 120)
                                                                (f-char 0 50)))))
    (:subscript           . ,(lambda () (typeset-tree
                                         (make-subscript-tree (f-char 1 120)
                                                              (f-char 0 50)))))
    (:both-scripts        . ,(lambda () (typeset-tree
                                         (make-subscript-tree
                                          (make-superscript-tree (f-char 1 120)
                                                                 (f-char 0 50))
                                          (f-char 0 49)))))
    (:fraction            . ,(lambda () (typeset-tree
                                         (make-fraction-tree (f-char 0 49)
                                                             (f-char 0 50)))))
    (:nested-fraction     . ,(lambda () (typeset-tree
                                         (make-fraction-tree
                                          (make-fraction-tree (f-char 0 49)
                                                              (f-char 0 50))
                                          (f-char 0 51)))))
    (:radical             . ,(lambda () (typeset-tree (make-radical-tree (f-char 1 120)))))
    (:frac-sqrt           . ,(lambda () (typeset-tree
                                         (make-fraction-tree
                                          (make-radical-tree (f-char 1 120))
                                          (f-char 0 50)))))
    (:nested-superscript  . ,(lambda () (typeset-tree
                                         (make-superscript-tree
                                          (f-char 1 120)
                                          (make-superscript-tree (f-char 1 121)
                                                                 (f-char 0 50))))))
    (:overline            . ,(lambda () (typeset-tree (make-over-tree (f-char 1 120)))))
    (:under-rule          . ,(lambda () (typeset-tree (make-under-tree (f-char 1 120)))))
    ;; \tilde uses cmr10 (family 0) char 126 (tenrm ~), not the cmsy tilde.
    (:accent              . ,(lambda () (typeset-tree
                                         (make-accent-tree (mc 0 126) (f-char 1 120)))))
    (:delimited           . ,(lambda () (typeset-tree
                                         (make-delimited-tree (f-char 0 40)
                                                              (f-char 1 120)
                                                              (f-char 0 41)))))
    (:matrix-2x2          . ,(lambda () (typeset-tree
                                         (make-matrix-tree
                                          (list (list (f-char 1 97) (f-char 1 98))
                                                (list (f-char 1 99) (f-char 1 100)))))))
    (:binomial            . ,(lambda () (typeset-tree
                                         (make-binomial-tree (f-char 1 110)
                                                             (f-char 1 107)))))
    (:spacing-ord-bin-ord . ,(lambda ()
                               (typeset-mlist
                                ;; TeX: letters are cmmi (italic); '-' is the
                                ;; cmsy10 minus (slot 0), not the cmr hyphen.
                                (nl (char-noad 1 97)
                                    (bin-noad (make-math-char-field (mc 2 0)))
                                    (char-noad 1 98)))))
    (:op-limits-scripts   . ,(lambda ()
                               (typeset-mlist
                                (op-noad (make-math-char-field (mc 3 88))
                                         :subtype :limits
                                         :supscr (make-sub-mlist-field (char-noad 1 110))
                                         :subscr (make-sub-mlist-field (char-noad 0 48))))))
    ;; --- extended gallery (mirrors the snapshots added for these) ---------
    (:continued-fraction  . ,(lambda ()
                               (typeset-tree
                                (make-fraction-tree
                                 (f-char 0 49)
                                 (make-fraction-tree
                                  (f-char 0 49)
                                  (make-fraction-tree (f-char 0 49) (f-char 0 50)))))))
    (:nested-radical      . ,(lambda ()
                               (typeset-tree
                                (make-radical-tree
                                 (make-radical-tree (make-radical-tree (f-char 1 120)))))))
    (:accent-hat          . ,(lambda ()
                               (typeset-tree (make-accent-tree (mc 0 94) (f-char 1 120)))))
    (:superscripts-deep   . ,(lambda ()
                               (typeset-tree
                                (make-superscript-tree
                                 (f-char 1 120)
                                 (make-superscript-tree
                                  (f-char 1 121)
                                  (make-superscript-tree (f-char 1 122) (f-char 0 50)))))))
    (:sqrt-compound       . ,(lambda ()
                               (typeset-mlist
                                (mseq (mradical
                                       (mseq (math-tree-to-mlist
                                              (make-superscript-tree (f-char 1 98) (f-char 0 50)))
                                             (mbin 2 0) (mchr 0 52) (mchr 1 97) (mchr 1 99)))))))
    (:integral            . ,(lambda ()
                               (typeset-mlist
                                (mseq (mop 3 82 :limits :nolimits
                                           :sup (mseq (mchr 0 49)) :sub (mseq (mchr 0 48)))
                                      (math-tree-to-mlist
                                       (make-superscript-tree (f-char 1 120) (f-char 0 50)))
                                      (mchr 1 100) (mchr 1 120)))))
    (:left-fraction       . ,(lambda ()
                               (typeset-tree
                                (make-delimited-tree
                                 (f-char 0 40)
                                 (make-fraction-tree (f-char 0 49) (f-char 0 50))
                                 (f-char 0 41)))))
    (:left-fraction-nested . ,(lambda ()
                                (typeset-tree
                                 (make-delimited-tree
                                  (f-char 0 40)
                                  (make-fraction-tree
                                   (make-fraction-tree (f-char 0 49) (f-char 0 50))
                                   (make-fraction-tree (f-char 0 51) (f-char 0 52)))
                                  (f-char 0 41)))))
    (:sum-fraction        . ,(lambda ()
                               (typeset-mlist
                                (mseq (mop 3 88
                                           :sup (mseq (mchr 1 110))
                                           :sub (mseq (mchr 1 105) (mrel 0 61) (mchr 0 49)))
                                      (mfrac (mseq (mchr 0 49))
                                             (mseq (math-tree-to-mlist
                                                    (make-superscript-tree (f-char 1 105)
                                                                           (f-char 0 50)))))))))
    (:quadratic           . ,(lambda ()
                               (typeset-mlist
                                (mseq (mchr 1 120) (mrel 0 61)
                                      (mfrac (mseq (mbin 2 0) (mchr 1 98) (mbin 2 6)
                                                   (mradical
                                                    (mseq (math-tree-to-mlist
                                                           (make-superscript-tree (f-char 1 98)
                                                                                  (f-char 0 50)))
                                                          (mbin 2 0) (mchr 0 52) (mchr 1 97)
                                                          (mchr 1 99))))
                                             (mseq (mchr 0 50) (mchr 1 97)))))))
    ;; --- Greek gallery: uppercase is cmr (upright), lowercase is cmmi ------
    (:greek-alphabet      . ,(lambda ()
                               (typeset-mlist
                                (apply #'mseq
                                       (append
                                        (loop for c from 0 to 10 collect (mchr 0 c))
                                        (loop for c from 11 to 33 collect (mchr 1 c)))))))
    (:greek-alpha-plus-beta . ,(lambda ()
                                 (typeset-mlist
                                  (mseq (mchr 1 11) (mbin 0 43) (mchr 1 12)))))
    (:greek-pi-over-two   . ,(lambda ()
                               (typeset-tree
                                (make-fraction-tree (f-char 1 25) (f-char 0 50)))))
    (:greek-sqrt-alpha    . ,(lambda ()
                               (typeset-tree (make-radical-tree (f-char 1 11)))))
    (:greek-gamma-function . ,(lambda ()
                                (typeset-mlist
                                 (mseq (mchr 0 0)
                                       (open-noad (make-math-char-field (mc 0 40)))
                                       (mfrac (mseq (mchr 1 110)) (mseq (mchr 0 50)))
                                       (close-noad (make-math-char-field (mc 0 41)))))))
    (:greek-euler-pi      . ,(lambda ()
                               (let ((e (math-tree-to-mlist (f-char 1 101))))
                                 (setf (n-supscr e)
                                       (make-sub-mlist-field
                                        (mseq (mchr 1 105) (mchr 1 25))))
                                 (typeset-mlist (mseq e (mbin 0 43) (mchr 0 49)
                                                      (mrel 0 61) (mchr 0 48))))))
    ;; --- Greek formulas: TeX-verified geometry in test/greek-formulas.lisp --
    (:greek-trig         . ,(lambda ()
                              (typeset-mlist
                               (mseq (mrm-operator "sin" :sup (mseq (mchr 0 50)))
                                     (mchr 1 18) (mbin 0 43)
                                     (mrm-operator "cos" :sup (mseq (mchr 0 50)))
                                     (mchr 1 18) (mrel 0 61) (mchr 0 49)))))
    (:greek-euler-trig   . ,(lambda ()
                              (typeset-mlist
                               (mseq (mrm-operator "cos") (mchr 1 18) (mbin 0 43)
                                     (mchr 1 105) (mrm-operator "sin") (mchr 1 18)
                                     (mrel 0 61)
                                     (msup (f-char 1 101) (mseq (mchr 1 105) (mchr 1 18)))))))
    (:greek-discriminant . ,(lambda ()
                              (typeset-mlist
                               (mseq (mchr 0 1) (mrel 0 61)
                                     (msup (f-char 1 12) (mseq (mchr 0 50)))
                                     (mbin 2 0) (mchr 0 52) (mchr 1 11) (mchr 1 13)))))
    (:greek-golden-ratio . ,(lambda ()
                              (typeset-mlist
                               (mseq (mchr 1 39) (mrel 0 61)
                                     (mfrac (mseq (mchr 0 49) (mbin 0 43)
                                                  (mradical (mseq (mchr 0 53))))
                                            (mseq (mchr 0 50)))))))
    (:greek-binomial-sum . ,(lambda ()
                              (typeset-mlist
                               (mseq (mop 3 88 :sup (mseq (mchr 1 110))
                                               :sub (mseq (mchr 1 107) (mrel 0 61) (mchr 0 48)))
                                     (math-tree-to-mlist (make-binomial-tree (f-char 1 110)
                                                                              (f-char 1 107)))
                                     (msup (f-char 1 11) (mseq (mchr 1 107)))
                                     (msup (f-char 1 12)
                                           (mseq (mchr 1 110) (mbin 2 0) (mchr 1 107)))))))
    (:greek-standard-deviation . ,(lambda ()
                                    (typeset-mlist
                                     (mseq (mchr 1 27) (mrel 0 61)
                                           (mradical
                                            (mseq (mfrac (mseq (mchr 0 49)) (mseq (mchr 1 110)))
                                                  (mop 3 88 :sup (mseq (mchr 1 110))
                                                          :sub (mseq (mchr 1 105) (mrel 0 61)
                                                                     (mchr 0 49)))
                                                  (mopen-paren)
                                                  (msub (f-char 1 120) (mseq (mchr 1 105)))
                                                  (mbin 2 0) (mchr 1 22)
                                                  (mnoad-sup (mclose-paren) (mseq (mchr 0 50)))))))))
    (:greek-gamma-integral . ,(lambda ()
                                (typeset-mlist
                                 (mseq (mchr 0 0)
                                       (mopen-paren) (mchr 1 122) (mclose-paren)
                                       (mrel 0 61)
                                       (mop 3 82 :limits :nolimits
                                               :sub (mseq (mchr 0 48))
                                               :sup (mseq (mchr 2 49)))
                                       (msup (f-char 1 116)
                                             (mseq (mchr 1 122) (mbin 2 0) (mchr 0 49)))
                                       (msup (f-char 1 101) (mseq (mbin 2 0) (mchr 1 116)))
                                       (mchr 1 100) (mchr 1 116)))))
    (:greek-wave          . ,(lambda ()
                               (typeset-mlist
                                (mseq (mchr 1 32)
                                      (mopen-paren) (mchr 1 120) (mclose-paren)
                                      (mrel 0 61) (mchr 1 65)
                                      (mrm-operator "sin")
                                      (mopen-paren) (mchr 1 107) (mchr 1 120)
                                      (mbin 0 43) (mchr 1 39) (mclose-paren)))))
    (:greek-omega-frequency . ,(lambda ()
                                 (typeset-mlist
                                  (mseq (mchr 1 33) (mrel 0 61)
                                        (mradical
                                         (mseq (mfrac (mseq (mchr 1 107))
                                                      (mseq (mchr 1 109)))))))))
    (:greek-pi-squared-sixth . ,(lambda ()
                                  (typeset-mlist
                                   (mseq (mop 3 88 :sup (mseq (mchr 2 49))
                                                   :sub (mseq (mchr 1 110) (mrel 0 61)
                                                              (mchr 0 49)))
                                         (mfrac (mseq (mchr 0 49))
                                                (mseq (msup (f-char 1 110) (mseq (mchr 0 50)))))
                                         (mrel 0 61)
                                         (mfrac (mseq (msup (f-char 1 25) (mseq (mchr 0 50))))
                                                (mseq (mchr 0 54)))))))))

(defun build-svg (name)
  (render-to-svg (funcall (cdr (assoc name *formulas*)))
                 :fonts (fonts-default)))

(defun write-svg (name svg)
  (let ((path (make-pathname :name (string-downcase (symbol-name name))
                             :type "svg"
                             :defaults *output-dir*)))
    (with-open-file (s path :direction :output
                       :if-exists :supersede :if-does-not-exist :create
                       :external-format :utf-8)
      (write-string svg s))
    path))

(defun write-index (names)
  (let ((path (make-pathname :name "index" :type "html" :defaults *output-dir*)))
    (with-open-file (s path :direction :output
                       :if-exists :supersede :if-does-not-exist :create
                       :external-format :utf-8)
      (format s "<!DOCTYPE html>~%<html><head><meta charset=\"utf-8\">~%")
      (format s "<title>typesetting 代表公式 SVG 预览</title>~%")
      (format s "<style>~%")
      (format s "body{font-family:system-ui,sans-serif;margin:2em;background:#fafafa}~%")
      (format s "h1{font-size:1.4em}~%")
      (format s ".grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(260px,1fr));gap:1em}~%")
      (format s ".card{background:#fff;border:1px solid #ddd;border-radius:6px;padding:1em}~%")
      (format s ".card h3{font-size:0.95em;margin:0 0 0.6em;font-family:monospace}~%")
      (format s ".card img{max-width:100%;height:auto;display:block;background:#fff}~%")
      (format s "</style></head><body>~%")
      (format s "<h1>typesetting 代表公式 SVG 预览</h1>~%")
      (format s "<p>共 ~a 个公式。源见 <code>examples/render-svgs.lisp</code>，几何快照见 <code>test/snapshots.lisp</code>。</p>~%"
              (length names))
      (format s "<div class=\"grid\">~%")
      (dolist (name names)
        (let ((n (string-downcase (symbol-name name))))
          (format s "<div class=\"card\"><h3>~a</h3><img src=\"~a.svg\" alt=\"~a\"></div>~%"
                  n n n)))
      (format s "</div></body></html>~%"))
    path))

(defun main ()
  (ensure-output-dir)
  (format t "~&;; render SVG → ~a~%" *output-dir*)
  (let (names)
    (dolist (entry *formulas*)
      (let* ((name (car entry))
             (svg (build-svg name))
             (path (write-svg name svg)))
        (push name names)
        (format t "  ~a → ~a~%" name (file-namestring path))))
    (let ((ordered (reverse names)))
      (format t ";; index → ~a~%"
              (file-namestring (write-index ordered)))
      (format t "~&;; done: ~a SVG files + index.html~%" (length ordered)))))

(main)
(uiop:quit 0)
