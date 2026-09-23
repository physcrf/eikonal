;;; 审计 3：不开窗，直接对一份真实的 .lisp 文件跑 CL view 的分析器，
;;; 看缩进/拼写/错误标注到底有没有内容。
;;;   sbcl --non-interactive --load check-cl-view-analysis.lisp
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

(format t "~&@@@ 文件 = ~a~%@@@ 缓冲区行数 = ~a~%"
        *file* (eikonal.cluffer:line-count *buffer*))

(handler-case (eikonal.incrementalist:update *analyzer*)
  (error (c) (format t "~&@@@ ip:update 出错: ~a~%" c)))
(format t "~&@@@ 分析完成，cache 行数 = ~a 总宽 = ~a~%"
        (eikonal.incrementalist:line-count *cache*) (eikonal.incrementalist:total-width *cache*))

(defparameter *stats* (list :wads 0 :indent-set 0 :indent-nil 0
                            :misspelled 0 :error-wads 0))
(defparameter *misspelled-samples* '())

(defun note (key) (incf (getf *stats* key)))

(defun walk (wad)
  (note :wads)
  (let ((ind (ignore-errors (eikonal.incrementalist:indentation wad))))
    (if ind (note :indent-set) (note :indent-nil)))
  (when (and (typep wad 'eikonal.incrementalist:word-wad)
             (ignore-errors (eikonal.incrementalist:misspelled wad)))
    (note :misspelled)
    (when (< (length *misspelled-samples*) 12)
      (push (subseq (eikonal.incrementalist:line-contents
                     *cache* (eikonal.incrementalist:absolute-start-line wad))
                    (eikonal.incrementalist:start-column wad)
                    (eikonal.incrementalist:end-column wad))
            *misspelled-samples*)))
  (when (ignore-errors (eikonal.incrementalist:errors wad))
    (note :error-wads))
  (dolist (child (ignore-errors (eikonal.incrementalist:children wad)))
    (walk child)))

(let ((wad (eikonal.syntax.common.lisp:first-top-level-wad *cache*))
      (n 0))
  (loop while (and wad (< n 100000))
        do (walk wad)
           (incf n)
           (setf wad (eikonal.incrementalist:right-sibling wad)))
  (format t "~&@@@ 顶层 wad 数 = ~a~%" n))

(format t "~&@@@ 统计 = ~s~%" *stats*)
(format t "~&@@@ 被标为拼错的词（前 12 个）= ~s~%" (reverse *misspelled-samples*))

(format t "~&@@@ 首行文本 = ~s~%"
        (eikonal.incrementalist:line-contents *cache* 0))
(format t "~&@@@ DONE~%")
(finish-output)
