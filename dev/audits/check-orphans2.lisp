;;; 审计 4b：加载孤立缩进系统后，缩进是否真的会算出来；并 dump 其余命令表。
;;;   sbcl --non-interactive --load check-orphans2.lisp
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
  (ql:quickload "eikonal.clim" :silent t)
  (asdf:load-system "eikonal.syntax.common.lisp.indentation"))

(format t "~&@@@ 缩进系统已加载，indent-line = ~a~%"
        (fboundp 'eikonal.syntax.common.lisp:indent-line))

(defparameter *file*
  #p"/home/crf/.quicklisp/local-projects/eikonal/code/gui/mcclim-esa/view/fundamental/view.lisp")

(defparameter *buffer*
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (with-open-file (s *file*)
      (eikonal.base:fill-buffer-from-stream
       (eikonal.text.editing:point buffer) s))
    buffer))

(defparameter *view*
  (make-instance 'eikonal.syntax.common.lisp:view :buffer *buffer*))
(defparameter *analyzer* (eikonal.base:analyzer *view*))
(defparameter *cache* (eikonal.incrementalist:cache *analyzer*))

(eikonal.incrementalist:update *analyzer*)

(defparameter *stats* (list :wads 0 :indent-set 0))
(defun walk (wad)
  (incf (getf *stats* :wads))
  (when (eikonal.incrementalist:indentation wad) (incf (getf *stats* :indent-set)))
  (dolist (child (ignore-errors (eikonal.incrementalist:children wad))) (walk child)))
(let ((wad (eikonal.syntax.common.lisp:first-top-level-wad *cache*)))
  (loop while wad do (walk wad) (setf wad (eikonal.incrementalist:right-sibling wad))))

(format t "~&@@@ 加载缩进系统后重新分析: ~s~%" *stats*)

;;; 找一个「行首是 wad」的行，试着让它缩进，然后看缓冲区有没有变。
(defparameter *before*
  (loop for i from 0 below (eikonal.cluffer:line-count *buffer*)
        collect (coerce (eikonal.cluffer:items (eikonal.cluffer:find-line *buffer* i)) 'string)))

(let ((cursor (eikonal.text.editing:point *buffer*)))
  (loop for line-number from 0 below (eikonal.cluffer:line-count *buffer*)
        for wad = (eikonal.incrementalist:find-wad-beginning-line *cache* line-number)
        when (and wad (eikonal.incrementalist:indentation wad))
          do (progn
               (format t "~&@@@ 第一个有缩进值的行 = ~a (缩进 ~a)~%"
                       line-number (eikonal.incrementalist:indentation wad))
               (eikonal.cluffer:beginning-of-line cursor)
               (setf (eikonal.cluffer:cursor-position cursor) 0)
               (handler-case
                   (eikonal.syntax.common.lisp:indent-line *cache* cursor)
                 (error (c) (format t "~&@@@ indent-line 出错: ~a~%" c)))
               (return))))

(defparameter *after*
  (loop for i from 0 below (eikonal.cluffer:line-count *buffer*)
        collect (coerce (eikonal.cluffer:items (eikonal.cluffer:find-line *buffer* i)) 'string)))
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
        (eikonal.clim:map-over-command-table-keystrokes
         (lambda (menu-name keystroke item)
           (declare (ignore menu-name))
           (push (cons (keystroke-string keystroke) (princ-to-string item)) rows))
         (eikonal.clim:find-command-table name))
      (error (c) (format t "~&@@@   出错: ~a" c)))
    (dolist (row (sort rows #'string< :key #'car))
      (format t "~&@@@   ~20a ~a~%" (car row)
              (subseq (cdr row) 0 (min 60 (length (cdr row))))))))

(dump-table 'eikonal.clim.base::ascii-insert-table)
(dump-table 'eikonal.clim.base::paredit-table)
(dump-table 'eikonal.clim.base::search-table)
(dump-table 'eikonal.esclados.io::io-table)
(dump-table 'eikonal.clim.base::debug-table)
(dump-table 'eikonal.clim.base::global-table)

(format t "~&@@@ DONE~%")
(finish-output)
