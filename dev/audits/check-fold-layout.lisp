;;; 审计：EL1 P3 —— 大页折叠过滤：隐藏一半段落后 layout 只排可见段。
;;;
;;;   sbcl --non-interactive --load check-fold-layout.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.typesetting" :silent t))

(defun status-mb (key)
  (with-open-file (in "/proc/self/status" :if-does-not-exist nil)
    (when in
      (loop for line = (read-line in nil)
            while line
            when (search key line)
              do (return
                   (/ (parse-integer line :start (+ (length key) 1)
                                          :junk-allowed t)
                      1024.0))))))

(defparameter *document*
  (eikonal.document:make-simple-document
   :nodes (loop repeat 20000
                collect (eikonal.document:make-block
                         :paragraph
                         (list (eikonal.document:make-text-run
                                (make-string 1000 :initial-element #\x)))))))

(defparameter *hidden* (make-hash-table :test #'eq))
(loop for node in (eikonal.document:document-nodes *document*)
      for i from 0
      when (oddp i)
        do (setf (gethash node *hidden*) t))

(let* ((start (get-internal-real-time))
       (layout (eikonal.typesetting:typeset-document
                *document* (eikonal.typesetting:make-fixed-metrics)
                :width 800))
       (base-ms (/ (* 1000.0 (- (get-internal-real-time) start))
                   internal-time-units-per-second))
       (base-lines (length (eikonal.typesetting:layout-lines layout)))
       (start (get-internal-real-time))
       (folded (let ((eikonal.typesetting:*typeset-hidden-node-p*
                       (lambda (node) (gethash node *hidden*)))
                     (eikonal.typesetting:*typeset-hidden-key* :fold))
                 (eikonal.typesetting:typeset-document
                  *document* (eikonal.typesetting:make-fixed-metrics)
                  :width 800)))
       (fold-ms (/ (* 1000.0 (- (get-internal-real-time) start))
                   internal-time-units-per-second))
       (fold-lines (length (eikonal.typesetting:layout-lines folded))))
  (format t "~&@@@ FOLD-LAYOUT base-lines=~d folded-lines=~d base-ms=~,1f fold-ms=~,1f~%"
          base-lines fold-lines base-ms fold-ms)
  (check "折叠一半段落后行数减半"
         (<= fold-lines (ceiling base-lines 2))
         (format nil "~d / ~d" fold-lines base-lines))
  (check "折叠 layout 不慢于完整 layout"
         (<= fold-ms base-ms)
         (format nil "~,1fms vs ~,1fms" fold-ms base-ms))
  (check "折叠 layout 仍是惰性盒"
         (eikonal.typesetting::layout-%lazy-boxes-p folded)))

(unless (report-audit :label "折叠 layout")
  (uiop:quit 1))
