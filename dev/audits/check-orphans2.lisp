;;; 审计 4b：加载孤立缩进系统后，缩进是否真的会算出来；并 dump 其余命令表。
;;;   sbcl --non-interactive --load check-orphans2.lisp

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
  (ql:quickload "second-climacs-clim" :silent t)
  (asdf:load-system "second-climacs-syntax-common-lisp-indentation"))

(format t "~&@@@ 缩进系统已加载，indent-line = ~a~%"
        (fboundp 'second-climacs-syntax-common-lisp:indent-line))

(defparameter *file*
  #p"/home/crf/.quicklisp/local-projects/eikonal/Code/GUI/McCLIM-ESA/View/Fundamental/view.lisp")

(defparameter *buffer*
  (let ((buffer (second-climacs-base:make-empty-standard-buffer)))
    (with-open-file (s *file*)
      (second-climacs-base:fill-buffer-from-stream
       (text.editing:point buffer) s))
    buffer))

(defparameter *view*
  (make-instance 'second-climacs-syntax-common-lisp:view :buffer *buffer*))
(defparameter *analyzer* (second-climacs-base:analyzer *view*))
(defparameter *cache* (incrementalist:cache *analyzer*))

(incrementalist:update *analyzer*)

(defparameter *stats* (list :wads 0 :indent-set 0))
(defun walk (wad)
  (incf (getf *stats* :wads))
  (when (incrementalist:indentation wad) (incf (getf *stats* :indent-set)))
  (dolist (child (ignore-errors (incrementalist:children wad))) (walk child)))
(let ((wad (second-climacs-syntax-common-lisp:first-top-level-wad *cache*)))
  (loop while wad do (walk wad) (setf wad (incrementalist:right-sibling wad))))

(format t "~&@@@ 加载缩进系统后重新分析: ~s~%" *stats*)

;;; 找一个「行首是 wad」的行，试着让它缩进，然后看缓冲区有没有变。
(defparameter *before*
  (loop for i from 0 below (cluffer:line-count *buffer*)
        collect (coerce (cluffer:items (cluffer:find-line *buffer* i)) 'string)))

(let ((cursor (text.editing:point *buffer*)))
  (loop for line-number from 0 below (cluffer:line-count *buffer*)
        for wad = (incrementalist:find-wad-beginning-line *cache* line-number)
        when (and wad (incrementalist:indentation wad))
          do (progn
               (format t "~&@@@ 第一个有缩进值的行 = ~a (缩进 ~a)~%"
                       line-number (incrementalist:indentation wad))
               (cluffer:beginning-of-line cursor)
               (setf (cluffer:cursor-position cursor) 0)
               (handler-case
                   (second-climacs-syntax-common-lisp:indent-line *cache* cursor)
                 (error (c) (format t "~&@@@ indent-line 出错: ~a~%" c)))
               (return))))

(defparameter *after*
  (loop for i from 0 below (cluffer:line-count *buffer*)
        collect (coerce (cluffer:items (cluffer:find-line *buffer* i)) 'string)))
(format t "~&@@@ indent-line 之后缓冲区变化 = ~a~%"
        (if (equal *before* *after*) :无变化 :有变化))

;;; 其余命令表的按键绑定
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
      (format t "~&@@@   ~20a ~a~%" (car row)
              (subseq (cdr row) 0 (min 60 (length (cdr row))))))))

(dump-table 'second-climacs-clim-base::ascii-insert-table)
(dump-table 'second-climacs-clim-base::paredit-table)
(dump-table 'second-climacs-clim-base::search-table)
(dump-table 'esclados-io::io-table)
(dump-table 'second-climacs-clim-base::debug-table)
(dump-table 'second-climacs-clim-base::global-table)

(format t "~&@@@ DONE~%")
(finish-output)
