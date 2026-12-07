(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.document" :silent t))

(defun make-document (count)
  (let ((nodes (make-array count)))
    (dotimes (i count)
      (setf (aref nodes i)
            (eikonal.document:make-text-run (format nil "n~d" i))))
    (eikonal.document:make-simple-document :nodes nodes)))

(defun measure-inserts (document count)
  (let ((start (get-internal-real-time)))
    (dotimes (i count)
      (let ((position (eikonal.document:make-document-position
                       (mod (* i 37) (eikonal.document:document-node-count document)) 0)))
        (eikonal.document:document-insert
         document position (list (eikonal.document:make-text-run "x")))))
    (let ((elapsed (/ (- (get-internal-real-time) start)
                      (/ internal-time-units-per-second 1000.0))))
      (format t "~&@@@ insert ~d into ~d nodes: avg=~,3fms/insert total=~,1fms~%"
              count (eikonal.document:document-node-count document)
              (/ elapsed count) elapsed))))

(let ((document (make-document 100000)))
  (measure-inserts document 100)
  (measure-inserts document 100))
(finish-output)
(uiop:quit 0)
