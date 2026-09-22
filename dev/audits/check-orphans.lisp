;;; 审计 4：(a) 孤立的缩进系统还能不能编译加载；(b) 其余命令表的按键绑定。
;;;   sbcl --non-interactive --load check-orphans.lisp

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
  (ql:quickload "second-climacs-clim" :silent t))

(format t "~&@@@ ===== 孤立系统能否单独加载 =====")
(dolist (name '("second-climacs-syntax-common-lisp-indentation"
                "second-climacs-buffer-compilation"))
  (format t "~&@@@ ~a: ~a~%" name
          (handler-case (progn (asdf:load-system name)
                               (format nil "加载成功"))
            (error (c) (format nil "失败: ~a ~a" (type-of c)
                               (subseq (princ-to-string c) 0
                                       (min 200 (length (princ-to-string c)))))))))

(format t "~&@@@ indent-line 现在 = ~a~%"
        (fboundp 'second-climacs-syntax-common-lisp:indent-line))

(defun keystroke-string (keystroke)
  (format nil "~{~a~}~a"
          (mapcar (lambda (m) (case m
                                (:control "C-") (:meta "M-") (:shift "S-")
                                (:super "s-") (:hyper "h-") (t (string-downcase m))))
                  (rest keystroke))
          (let ((key (first keystroke)))
            (typecase key
              (character (if (member key '(#\Return #\Newline #\Tab #\Backspace
                                           #\Space #\Escape #\Rubout))
                             (string-capitalize
                              (substitute #\- #\Space (string-downcase (char-name key))))
                             (string key)))
              (t (string-downcase key))))))

(defun dump-table (name)
  (format t "~&@@@ ===== ~a =====" name)
  (let ((rows '()))
    (handler-case
        (clim:map-over-command-table-keystrokes
         (lambda (menu-name keystroke item)
           (declare (ignore menu-name))
           (push (cons (keystroke-string keystroke) (princ-to-string item)) rows))
         (clim:find-command-table name))
      (error (c) (format t "~&@@@   出错: ~a" c)))
    (dolist (row (sort rows #'string< :key #'car))
      (format t "~&@@@   ~24a ~a~%" (car row)
              (subseq (cdr row) 0 (min 70 (length (cdr row))))))))

(dolist (name '("second-climacs-clim-base::ascii-insert-table"
                "second-climacs-clim-base::delete-table"
                "second-climacs-clim-base::transform-table"
                "second-climacs-clim-base::paredit-table"
                "second-climacs-clim-base::search-table"
                "esclados-io::io-table"
                "second-climacs-clim-base::debug-table"))
  (dump-table name))

(format t "~&@@@ DONE~%")
(finish-output)
