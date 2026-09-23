;;; 审计 2：把 common-lisp-table / global-table 的实际按键绑定打出来。
;;;   sbcl --non-interactive --load check-keybindings.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "setup.lisp"
                       (merge-pathnames ".quicklisp/"
                                        (user-homedir-pathname))))

(defparameter *workspace* #p"/home/crf/.quicklisp/local-projects/")
(defparameter *fasl* (merge-pathnames "_second-climacs-fasl/" *workspace*))

(setf asdf:*user-cache* (merge-pathnames "user-cache/" *fasl*))
(asdf:initialize-output-translations
 `(:output-translations
   (,(merge-pathnames "**/*.*" *workspace*)
    ,(merge-pathnames "**/*.*" *fasl*))
   :inherit-configuration))
(asdf:initialize-source-registry
 `(:source-registry
   (:tree ,*workspace*)
   :inherit-configuration))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t))

(defun keystroke-string (keystroke)
  (let ((key (first keystroke))
        (mods (rest keystroke)))
    (format nil "~{~a~}~a"
            (mapcar (lambda (m) (case m
                                  (:control "C-") (:meta "M-") (:shift "S-")
                                  (:super "s-") (:hyper "h-") (t (string-downcase m))))
                    mods)
            (typecase key
              (character (if (member key '(#\Return #\Newline #\Tab #\Backspace #\Space #\Escape #\Rubout))
                             (string-capitalize
                              (substitute #\- #\Space (string-downcase (char-name key))))
                             (string key)))
              (t (string-downcase key))))))

(defun dump-table (name)
  (format t "~&@@@ ===== ~a =====" name)
  (let ((rows '()))
    (eikonal.clim:map-over-command-table-keystrokes
     (lambda (menu-name keystroke item)
       (declare (ignore menu-name))
       (push (cons (keystroke-string keystroke)
                   (or (ignore-errors (climi::command-menu-item-command-name item))
                       (princ-to-string item)))
             rows))
     (eikonal.clim:find-command-table name))
    (dolist (row (sort rows #'string< :key #'car))
      (format t "~&@@@   ~24a ~a~%" (car row) (cdr row)))))

(dump-table 'eikonal.clim.view.common.lisp::common-lisp-table)
(dump-table 'eikonal.esclados.standard.key.bindings::global-table)
(dump-table 'eikonal.clim.base::motion-table)

(format t "~&@@@ ===== com-insert-item 是否置脏标志 =====")
(format t "~&@@@ needs-saving 相关：~s~%"
        (let ((r '()))
          (do-symbols (s "EIKONAL.BASE")
            (when (search "NEEDS-SAVING" (symbol-name s)) (push (symbol-name s) r)))
          r))

(format t "~&@@@ DONE~%")
(finish-output)
