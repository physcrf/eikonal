;;; check-dired-paths.lisp --- CG1.2: dired path prompt completions.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-dired-paths.lisp
;;;
;;; DIRED-PATH-COMPLETIONS lists the siblings of the default path so TAB in
;;; copy/rename/mkdir/dired prompts shows real entries; a missing directory
;;; yields NIL.  Headless with a temporary directory.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(let* ((dir (uiop:ensure-directory-pathname
             (format nil "/tmp/eikonal-dired-paths-~d/" (random 1000000))))
       (file (merge-pathnames "a.txt" dir))
       (sub (merge-pathnames "sub/" dir)))
  (ensure-directories-exist sub)
  (with-open-file (out file :direction :output :if-exists :supersede)
    (write-string "x" out))
  (unwind-protect
       (let* ((default (namestring dir))
              (names (eikonal.editor.base::dired-path-completions default)))
         (check "列出文件 a.txt"
                (and names (member (namestring file) names :test #'string=)))
         (check "列出子目录 sub/"
                (and names (member (namestring sub) names :test #'string=)))
         (check "从文件路径也能找到同一目录"
                (equal names
                       (eikonal.editor.base::dired-path-completions
                        (namestring file))))
         (check "不存在的目录返回 NIL"
                (null (eikonal.editor.base::dired-path-completions
                       "/tmp/definitely-not-a-dired-dir-xyz/"))))
    (ignore-errors (delete-directory-tree dir :validate t))))

(format t "~&@@@ dired paths：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DIRED-PATHS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DIRED-PATHS-FAILED~%") (uiop:quit 1)))
