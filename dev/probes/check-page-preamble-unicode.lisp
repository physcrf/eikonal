;;; check-page-preamble-unicode.lisp -- the preamble writer must use the same
;;; Unicode character form as the block writer: `#\σ` / `#\𝒞`, never SBCL's
;;; `#\GREEK_SMALL_LETTER_SIGMA` / `#\MATHEMATICAL_SCRIPT_CAPITAL_C` names.
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.page" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(let* ((fields (list :style :generic
                     :title "Core derivations"
                     :commands '((sgp (sub (accent :hat #\σ) #\+))
                                 (topc (sub #\T #\𝒞)))
                     :whitespace (list #\Space)))
       (text (with-output-to-string (stream)
               (eikonal.page:write-page-preamble
                stream :requires '("eikonal.math") :fields fields))))
  (check "sigma 写成字面 #\\σ" (search "#\\σ" text))
  (check "script C 写成字面 #\\𝒞" (search "#\\𝒞" text))
  (check "preamble 里没有 SBCL 字符名"
         (null (search "GREEK_SMALL_LETTER" text)))
  (check "空白字符仍写名字 #\\Space" (search "#\\Space" text))
  (let ((preamble (eikonal.page:read-page-preamble (read-from-string text))))
    (check "写回后读回命令不变"
           (equal (eikonal.page:page-preamble-field preamble :commands)
                  (getf fields :commands))
           (prin1-to-string
            (eikonal.page:page-preamble-field preamble :commands)))
    (check "读回 title/style 不变"
           (and (equal (eikonal.page:page-preamble-field preamble :title)
                       "Core derivations")
                (eq (eikonal.page:page-preamble-field preamble :style) :generic)))))

(format t "~&@@@ ~d/~d checks passed~%" (- *checks* *failures*) *checks*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
