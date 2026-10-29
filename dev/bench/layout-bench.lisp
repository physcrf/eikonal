;;; layout-bench --- T1 的版面基线：行视图 + document 布局/绘制。
;;;
;;; 输出机器可读行（毫秒）：
;;;   @@@ BENCH <name> <ms>
;;; 结果同时写 dev/bench/baseline-2026-10-28.sexp；后续任务用同机数字比较，不写死
;;; 绝对阈值。
;;;
;;;   sbcl --non-interactive --load dev/bench/layout-bench.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defparameter *bench-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *results* '())

(defun bench-ms (name thunk)
  (let* ((start (get-internal-real-time))
         (value (funcall thunk))
         (elapsed (- (get-internal-real-time) start))
         (ms (* 1000.0 (/ elapsed internal-time-units-per-second))))
    (push (cons name ms) *results*)
    (format t "~&@@@ BENCH ~a ~,3f~%" name ms)
    value))

(defun make-line-buffer (line-count)
  (let* ((buffer (eikonal.base:make-empty-standard-buffer))
         (cursor (eikonal.text.editing:point buffer))
         (text (with-output-to-string (out)
                 (loop for i below line-count
                       do (format out "~5,'0d-line-abcdefghijklmnop" i)
                          (unless (= i (1- line-count))
                            (terpri out))))))
    (with-input-from-string (in text)
      (eikonal.base:fill-buffer-from-stream cursor in))
    buffer))

(defun make-view (stream buffer wrap-width)
  (let* ((syntax-view (make-instance 'eikonal.syntax.fundamental:view
                                     :buffer buffer))
         (clim-view (eikonal.editor.base:make-eikonal.clim.view syntax-view))
         (record (eikonal.editor.base:output-history clim-view)))
    (reinitialize-instance record :stream stream)
    (setf (eikonal.clim:stream-default-view stream) clim-view)
    (setf (eikonal.editor.base:view-wrap-width clim-view) wrap-width)
    (eikonal.base:update-view-from-analyzer syntax-view record)
    (values clim-view syntax-view record)))

(defun type-at-top (stream line-count)
  (let* ((buffer (make-line-buffer line-count))
         (cursor (eikonal.text.editing:point buffer)))
    (multiple-value-bind (clim-view syntax-view record)
        (make-view stream buffer 900)
      ;; 先量完整篇，模拟“文件已经打开”。
      (eikonal.editor.base:view-layout-height clim-view)
      (eikonal.cluffer:detach-cursor cursor)
      (eikonal.cluffer:attach-cursor cursor (eikonal.cluffer:find-line buffer 0) 0)
      (bench-ms (format nil "typing-~d-top" line-count)
                (lambda ()
                  (eikonal.cluffer:insert-item cursor #\x)
                  (eikonal.base:update-view-from-analyzer syntax-view record)
                  (eikonal.editor.base:view-layout-height clim-view))))))

(defun adjust-bottom-to-top (stream line-count)
  (let* ((buffer (make-line-buffer line-count)))
    (multiple-value-bind (clim-view syntax-view record)
        (make-view stream buffer 900)
      (declare (ignore syntax-view))
      (eikonal.editor.base:view-layout-height clim-view)
      (bench-ms (format nil "adjust-~d-bottom-to-top" line-count)
                (lambda ()
                  (eikonal.editor.fundamental-view::adjust-for-rendering
                   record 0)
                  (eikonal.editor.base:view-layout-height clim-view))))))

(defun first-layout (stream line-count)
  (let* ((buffer (make-line-buffer line-count)))
    (multiple-value-bind (clim-view syntax-view record)
        (make-view stream buffer 900)
      (declare (ignore syntax-view record))
      (bench-ms (format nil "first-layout-~d" line-count)
                (lambda ()
                  (eikonal.editor.base:view-layout-height clim-view))))))

(defun chat-document (message-count)
  (eikonal.document:make-text-document
   (with-output-to-string (out)
     (loop for i below message-count
           do (format out "~&user ~d: hello from the benchmark~%" i)
              (format out "assistant ~d: a short reply with **markdown**~%" i)))))

(defun annotated-document (line-count)
  (let ((nodes '())
        (annotations '()))
    (dotimes (i line-count)
      (let* ((text (format nil "~5,'0d annotated line with text" i))
             (index (* i 2)))
        (push (eikonal.document:make-text-run text) nodes)
        (unless (= i (1- line-count))
          (push (eikonal.document:make-line-break) nodes))
        (dolist (offset '(0 5 10))
          (when (< offset (length text))
            (push (eikonal.document:make-annotation
                   (eikonal.document:make-document-position index offset)
                   (eikonal.document:make-document-position
                    index (min (length text) (+ offset 4)))
                   (list :ink eikonal.clim:+red+))
                  annotations)))))
    (eikonal.document:make-simple-document
     :nodes (nreverse nodes)
     :annotations (nreverse annotations))))

(eikonal.clim.raster-image:with-output-to-rgba-pattern
    (stream :width 900 :height 700)
  (type-at-top stream 20000)
  (type-at-top stream 5000)
  (type-at-top stream 1000)
  (adjust-bottom-to-top stream 5000)
  (first-layout stream 2000)
  (let ((document (chat-document 120)))
    (bench-ms "chat-120-layout"
              (lambda ()
                (eikonal.editor.base:layout-document document stream
                                                     :width 800)))
    (bench-ms "chat-120-draw"
              (lambda ()
                (eikonal.editor.base:draw-document document stream
                                                   :width 800))))
  (let ((document (annotated-document 1000)))
    (bench-ms "annotated-1000-layout"
              (lambda ()
                (eikonal.editor.base:layout-document document stream
                                                     :width 800)))))

(let ((path (merge-pathnames "baseline-2026-10-28.sexp" *bench-directory*)))
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (let ((*print-pretty* t)
          (*print-case* :downcase))
      (prin1 `(:date "2026-10-29"
               :unit :milliseconds
               :note "T1 post-fix baseline; compare same machine only"
               :results ,(nreverse *results*))
             out)
      (terpri out)))
  (format t "~&@@@ BENCH-BASELINE ~a~%" (namestring path)))
