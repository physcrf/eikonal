;;;; mnsymbol-parse-commands.lisp -- parse LaTeX command samples into eikonal
;;;; font/family/code nodes.  Authored for the MF1 MnSymbol mapping; see
;;;; dev/tools/mnsymbol-command-list.py and dev/tools/mnsymbol-cm-map.py.
;;;;
;;;; Input:  key<TAB>latex-command, one per line (MN_COMMAND_IN)
;;;; Output: key<TAB>style<TAB>index<TAB>font<TAB>family<TAB>code
;;;;         or key<TAB>style<TAB>ERROR<TAB>message (MN_COMMAND_OUT)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.math" :silent t))

(defun walk-box (node collect)
  (let ((type (eikonal.math.typesetting:n-type node)))
    (cond
      ((member type '(:char :wide-char))
       (let ((font (eikonal.math.typesetting:n-font node)))
         (setf collect
               (append collect
                       (list (list
                              (eikonal.math.typesetting:math-font-name font)
                              (eikonal.math.typesetting:math-font-family font)
                              (eikonal.math.typesetting:n-character node)))))))
      (t
       (let ((child (eikonal.math.typesetting:n-list node)))
         (loop while child
               do (setf collect (walk-box child collect)
                        child (eikonal.math.typesetting:n-link child)))))
      ))
  collect)

(defparameter *input*
  (or (uiop:getenv "MN_COMMAND_IN") ".scratch/mnsymbol-commands.tsv"))
(defparameter *output*
  (or (uiop:getenv "MN_COMMAND_OUT") ".scratch/mnsymbol-command-codes.tsv"))

(with-open-file (in *input* :direction :input)
  (with-open-file (out *output* :direction :output :if-exists :supersede)
    (loop for line = (read-line in nil nil)
          while line
          do (let* ((tab (position #\Tab line))
                    (key (subseq line 0 tab))
                    (command (subseq line (1+ tab))))
               (dolist (style '(:display :inline))
                 (handler-case
                     (let* ((node (eikonal.math:latex-string->node command))
                            (formula (eikonal.math:make-math-formula node :style style))
                            (box (eikonal.math::formula-box formula))
                            (nodes (walk-box box nil))
                            (index 0))
                       (if (null nodes)
                           (format out "~a~c~a~cERROR~cno char nodes~%"
                                   key #\Tab style #\Tab #\Tab)
                           (dolist (node nodes)
                             (destructuring-bind (font family code) node
                               (format out "~a~c~a~c~d~c~a~c~d~c~d~%"
                                       key #\Tab style #\Tab index #\Tab
                                       font #\Tab family #\Tab code))
                             (incf index))))
                   (error (condition)
                     (format out "~a~c~a~cERROR~c~a~%"
                             key #\Tab style #\Tab #\Tab
                             (princ-to-string condition)))))))))
(format t "~&@@@ parsed ~a~%" *output*)
(uiop:quit 0)
