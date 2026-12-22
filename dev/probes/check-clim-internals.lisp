;;; check-clim-internals.lisp --- CG1: the application must not name CLIM internals.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-clim-internals.lisp
;;;
;;; `EIKONAL.CLIM.INTERNALS::` and its `climi::` nickname are the fork's private
;;; package.  CG1.0 moved the application off it except for the clipping mixins;
;;; CG1.6 moved CLIPPING-SLOT-PANE into EIKONAL.CLIM, and CG1.20 added public
;;; command-metadata wrappers, so the scan now requires zero hits for both
;;; spellings under eikonal/code.  Source scan only; manual,
;;; not a gate.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun source-files (root)
  (remove-if-not (lambda (path)
                   (let ((name (namestring path)))
                     (and (search "/code/" name)
                          ;; EX5：code/export/ 是输出层后端，SVG 发射器直接特化
                          ;; CLIM 的 draw-*-output-record 内部类，属有意为之。
                          (not (search "/code/export/" name)))))
                 (uiop:directory-files root "**/*.lisp")))

(defun scan (root)
  (let ((hits '()))
    (dolist (path (source-files root))
      (let ((text (uiop:read-file-string path)))
        (with-input-from-string (in text)
          (loop for line = (read-line in nil)
                for number from 1
                while line
                when (or (search "eikonal.clim.internals::" line)
                         (search "climi::" line))
                  do (push (list path number line) hits)))))
    (nreverse hits)))

(defun documented-exception-p (hit)
  "CL1.2 records these remaining non-GUI uses as explicit exceptions.
Test files are probes, not application code."
  (destructuring-bind (path line-number line) hit
    (declare (ignore line-number))
    (let ((name (namestring path)))
      (or (search "/tests/" name)
          (and (search "/code/eikon/image/sketch/render.lisp" name)
               (search "climi::with-clipping-region" line))
          (and (search "/chat/chat-status-render.lisp" name)
               (search "eikonal.clim.internals::string" line))
          (and (search "/math/formula-draw.lisp" name)
               (or (search "defrecord-predicate" line)
                   (search "transform-positions" line)))))))

(let* ((root (merge-pathnames "../../" *load-truename*))
       (eikonal (merge-pathnames "code/" root))
       (hits (scan eikonal))
       (exceptions (remove-if-not #'documented-exception-p hits))
       (unexpected (remove-if #'documented-exception-p hits)))
  (dolist (hit hits)
    (format t "~&      ~a:~d ~a~%" (first hit) (second hit)
            (string-trim " " (third hit))))
  (check "应用源码不再引用 CLIM internals（两种写法）"
         (null unexpected)
         (format nil "unexpected=~d documented-exceptions=~d"
                 (length unexpected) (length exceptions))))

(format t "~&@@@ CLIM internals：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CLIM-INTERNALS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CLIM-INTERNALS-FAILED~%") (uiop:quit 1)))
