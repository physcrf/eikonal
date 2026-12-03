;;; F6 探针：24MB 自动保存快照的写/读 drill，用真实 AUTOSAVE 路径且不残留。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-restore-drill.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(let* ((root (merge-pathnames "eikonal-restore-drill/" (uiop:temporary-directory))))
  (when (uiop:directory-exists-p root)
    (uiop:delete-directory-tree root :validate t))
  (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR") (namestring root))
  (unwind-protect
       (let ((result (eikonal.editor.base::autosave-restore-drill)))
         (format t "~&drill: ~d chars, write ~dms, read ~dms, snapshot=~a~%"
                 (getf result :characters)
                 (getf result :write-ms)
                 (getf result :read-ms)
                 (getf result :snapshot))
         (assert (= 24000000 (getf result :characters)))
         (assert (= (getf result :characters)
                    (getf result :restored-characters)))
         (assert (not (probe-file (getf result :snapshot)))))
    (uiop:delete-directory-tree root :validate t)))
(format t "~&@@@ F6-RESTORE-DRILL-PROBE-OK~%")
