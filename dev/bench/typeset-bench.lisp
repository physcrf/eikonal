;;; typeset 内核基准：20000 段首次排版、纯缓存、改一段。
;;;
;;;   sbcl --non-interactive --load typeset-bench.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.typesetting" :silent t))

(defun ms (start)
  (* 1000.0 (/ (- (get-internal-real-time) start)
               internal-time-units-per-second)))

(defun bench (name thunk &key (iterations 1))
  (let ((start (get-internal-real-time)))
    (dotimes (i iterations)
      (declare (ignore i))
      (funcall thunk))
    (format t "@@@ BENCH ~a ~,3f ms~%" name
            (/ (ms start) iterations))))

(let* ((count 20000)
       (text (with-output-to-string (out)
               (loop for i below count
                     do (format out "line ~d with some words~%" i))))
       (document (eikonal.document:make-text-document text))
       (metrics (eikonal.typesetting:make-fixed-metrics))
       (layout (eikonal.typesetting:typeset-document
                document metrics :width 800)))
  (bench "typeset-20000-first"
         (lambda ()
           (eikonal.typesetting:layout-cache-clear)
           (eikonal.typesetting:typeset-document document metrics :width 800)))
  (bench "typeset-20000-cached"
         (lambda ()
           (eikonal.typesetting:typeset-document document metrics :width 800))
         :iterations 100)
  (bench "typeset-20000-one-line-edit"
         (lambda ()
           (eikonal.document:document-insert
            document
            (eikonal.document:make-document-position 1 0)
            (list (eikonal.document:make-text-run "X")))
           (eikonal.typesetting:typeset-document document metrics :width 800)))
  (format t "@@@ BENCH lines ~a height ~a~%"
          (length (eikonal.typesetting:layout-lines layout))
          (eikonal.typesetting:layout-height layout)))

;; 查询：20k 行文档上的 caret / viewport。
(let* ((document (eikonal.document:make-text-document
                  (with-output-to-string (out)
                    (loop for i below 20000
                          do (format out "line ~d~%" i)))))
       (metrics (eikonal.typesetting:make-fixed-metrics))
       (layout (eikonal.typesetting:typeset-document
                document metrics :width 800))
       (position (eikonal.document:make-document-position 10000 0)))
  (bench "query-caret-20000"
         (lambda ()
           (eikonal.typesetting:layout-caret layout position))
         :iterations 1000)
  (bench "query-boxes-in-20000"
         (lambda ()
           (eikonal.typesetting:layout-boxes-in layout 1400 1540))
         :iterations 1000))

;; 5000 条注解文档：注解目前不参与排版（T5 才接样式），这里只量投影+layout。
(let* ((document (eikonal.document:make-text-document
                  (with-output-to-string (out)
                    (loop for i below 5000
                          do (format out "line ~d~%" i)))))
       (start (get-internal-real-time)))
  (loop for i below 5000
        do (eikonal.document:document-add-annotation
            document
            (eikonal.document:make-annotation
             (eikonal.document:make-document-position (* 2 i) 0)
             (eikonal.document:make-document-position (* 2 i) 1)
             (list :ink :red))))
  (format t "@@@ BENCH annotations-5000-add ~,3f ms~%"
          (/ (* 1000.0 (- (get-internal-real-time) start))
             internal-time-units-per-second))
  (let ((metrics (eikonal.typesetting:make-fixed-metrics)))
    (bench "annotations-5000-typeset"
           (lambda ()
             (eikonal.typesetting:layout-cache-clear)
             (eikonal.typesetting:typeset-document document metrics :width 800)))))

;; 120 条聊天消息形状的块文档。
(let* ((document (eikonal.document:make-simple-document
                  :nodes (loop for i below 120
                               collect (eikonal.document:make-block
                                        :message
                                        (list (eikonal.document:make-text-run
                                               (format nil "message ~d" i)))))))
       (metrics (eikonal.typesetting:make-fixed-metrics)))
  (bench "chat-120-typeset"
         (lambda ()
           (eikonal.typesetting:layout-cache-clear)
           (eikonal.typesetting:typeset-document document metrics :width 800))))
