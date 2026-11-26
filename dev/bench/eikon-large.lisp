;;; EL1 P0：`.eikon` 大文件基线与守卫验收（手动跑，不进 quick/full 门禁）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/bench/eikon-large.lisp
;;;
;;; 场景：4MiB / 10MiB（可编辑档）与 20MiB+ / 50MiB+（超限档），两种形状
;;; （:single 单段、:paragraphs 多段）。测载入、`modified-p`、保存、纯文本搜索、4MiB
;;; 首次排版，以及超限档的守卫判定；数字打印成 `@@@ EIKON-LARGE ...` 行。
;;; 滚动/视口要真实 surface，留给 EL1 P1 的 GUI 基准。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.eikon.generic" :silent t)
  ;; 4MiB 的首次排版要 raster 度量后端（与 check-equation-numbers 同一套）。
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defparameter *directory*
  (merge-pathnames "_eikon-large-bench/" (uiop:temporary-directory)))
(ensure-directories-exist *directory*)

(defun probe-path (name) (merge-pathnames name *directory*))
(defun kib (n) (* n 1024))
(defun ms (start)
  (let ((units (get-internal-real-time)))
    (/ (* 1000.0 (- units start)) internal-time-units-per-second)))

(defun rss-mb ()
  "Linux /proc 的 VmRSS（MB）；读不到给 NIL。"
  (ignore-errors
    (with-open-file (in "/proc/self/status")
      (loop for line = (read-line in nil nil)
            while line
            when (search "VmRSS:" line)
              do (return (/ (parse-integer line :junk-allowed t :start 6) 1024.0))))))

(defun write-page (path target-bytes shape)
  "写一个至少 TARGET-BYTES 的 `.eikon` 页面；返回路径。"
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create :external-format :utf-8)
    (format out ";;; eikonal-version: 1~%;;; eikonal-requires: ~%")
    (ecase shape
      (:single
       (format out "(eikonal.base:document \"")
       (let ((chunk (make-string (* 64 1024) :initial-element #\a)))
         (loop for written = 0 then (+ written (length chunk))
               while (< written target-bytes)
               do (write-string chunk out)))
       (format out "\")~%"))
      (:paragraphs
       (format out "(eikonal.base:document~%")
       (let ((written 0))
         (loop while (< written target-bytes)
               do (let ((text (format nil "paragraph ~d ~a" written
                                      (make-string 160 :initial-element #\b))))
                    (format out "  (eikonal.base:make-block-page :paragraph (list ~s))~%"
                            text)
                    (incf written (+ 40 (length text))))))
       (format out ")~%"))))
  path)

(defun time-call (function)
  "返回 (values 结果 毫秒)。"
  (let ((start (get-internal-real-time)))
    (let ((value (funcall function)))
      (values value (ms start)))))

(defun report-large (&rest fields)
  (format t "~&@@@ EIKON-LARGE ~{~a~^ ~}~%"
          (loop for (key value) on fields by #'cddr
                collect (format nil "~(~a~)=~a" key value)))
  (finish-output))

(defun format-mb (bytes) (/ bytes 1024.0 1024.0))

(defun measure-guard (label path)
  "超限档：只量守卫判定（不解析）。"
  (let ((size (with-open-file (in path :element-type '(unsigned-byte 8))
                (file-length in))))
    (multiple-value-bind (condition elapsed)
        (time-call (lambda ()
                     (handler-case (progn (eikonal.file-io:tree-document-load path)
                                          :loaded)
                       (eikonal.base:document-too-large (c) c)
                       (eikonal.base:document-too-complex (c) c))))
      (report-large :case label :shape :guard :size-mb (format-mb size)
              :result (if (typep condition 'condition) (type-of condition) condition)
              :guard-ms elapsed
              :rss-mb (rss-mb)))))

(defun measure-editable (label path &key typeset-p)
  ;; 先确认在可编辑档；超限直接交给 measure-guard。
  (if (eikonal.base:document-too-large-p path)
      (measure-guard label path)
      (let ((size (with-open-file (in path :element-type '(unsigned-byte 8))
                    (file-length in))))
        (multiple-value-bind (document load-ms)
            (time-call (lambda () (eikonal.file-io:tree-document-load path)))
          (let ((modified-ms
                  (let ((start (get-internal-real-time)))
                    (dotimes (i 100) (eikonal.base:tree-document-modified-p document))
                    (/ (ms start) 100.0)))
                (search-ms
                  ;; 只量 document-plain-text 的耗时；NEEDLE 只是提醒这里做的是全篇搜索。
                  (let ((start (get-internal-real-time)))
                    (let ((text (eikonal.document:document-plain-text document)))
                      (search "needle" text))
                    (ms start))))
            (multiple-value-bind (ignored save-ms)
                (time-call (lambda ()
                             (eikonal.eikon:eikon-document-save
                              document (probe-path (format nil "~a-save.eikon" label)))))
              (declare (ignore ignored))
              (report-large :case label :shape :editable :size-mb (format-mb size)
                      :nodes (eikonal.document:document-node-count document)
                      :load-ms load-ms
                      :modified-us (* 1000.0 modified-ms)
                      :search-ms search-ms
                      :save-ms save-ms
                      :rss-mb (rss-mb))
              (when typeset-p
                (sb-ext:gc :full t)
                (handler-case
                    (multiple-value-bind (layout typeset-ms)
                        (time-call
                         (lambda ()
                           (eikonal.clim.extensions:with-output-to-drawing-stream
                               (stream :raster :pattern :width 800 :height 400
                                       :recording-p t)
                             (let ((metrics (eikonal.editor.base:make-clim-metrics stream)))
                               (eikonal.typesetting:typeset-document
                                document metrics :width 800)))))
                      (declare (ignore layout))
                      (report-large :case label :shape :typeset :typeset-ms typeset-ms
                              :rss-mb (rss-mb)))
                  (error (condition)
                    (report-large :case label :shape :typeset
                            :error (princ-to-string condition)))))))))))

;;; ---------------------------------------------------------------------------
;;; 场景
;;; ---------------------------------------------------------------------------

(dolist (shape '(:single :paragraphs))
  (measure-editable (format nil "4m-~(~a~)" shape)
                    (write-page (probe-path (format nil "4m-~(~a~).eikon" shape))
                                (kib 4096) shape)
                    ;; 只给单段形状量首次排版：多段 1.9 万块的盒内存可能顶到 1GB 堆，
                    ;; 那是 EL1 P1 的视口/惰性盒要解决的，P0 不拿它当基线。
                    :typeset-p (eq shape :single)))

(measure-editable "10m-single"
                  (write-page (probe-path "10m-single.eikon") (* 10 1024 1024)
                              :single))

(measure-guard "20m-single"
               (write-page (probe-path "20m-single.eikon")
                           (+ (* 20 1024 1024) (kib 1)) :single))
(measure-guard "50m-single"
               (write-page (probe-path "50m-single.eikon")
                           (+ (* 50 1024 1024) (kib 1)) :single))

(format t "~&@@@ EIKON-LARGE-DONE dir=~a~%" *directory*)
(finish-output)
(uiop:quit 0)
