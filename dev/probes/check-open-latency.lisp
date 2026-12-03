;;; D8/D9：5MB / 100k 行文本的打开路径基准（headless）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-open-latency.lisp
;;;   make open-latency
;;;
;;; 覆盖打开路径上真正贵的几步：读盘进 buffer、document-fragment、页面 form。
;;; 2026-12-04 之前 SLICE-NODES 在循环里用 NTH，整篇 fragment 是 O(n²)，
;;; 5MB 文本的 NOTE-BUFFER-SAVED 要 ~19.7s；现在应为几百毫秒。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun ms-since (start)
  (round (* 1000 (/ (- (get-internal-real-time) start)
                    internal-time-units-per-second))))

(defparameter *path* (merge-pathnames "eikonal-open-latency.txt"
                                      (uiop:temporary-directory)))
(unwind-protect
     (progn
       (with-open-file (out *path* :direction :output :if-exists :supersede
                                     :external-format :utf-8)
         (dotimes (i 100000)
           (write-line "0123456789012345678901234567890123456789" out)))
       (let ((buffer (eikonal.base:make-text-buffer-from-string "")))
         (setf (eikonal.base:buffer-filepath buffer) *path*)
         (let ((start (get-internal-real-time)))
           (eikonal.editor.base::read-path-into-buffer buffer *path*)
           (let ((ms (ms-since start)))
             (format t "~&read+note-saved: ~dms~%" ms)
             (assert (< ms 2000) () "read-path-into-buffer 太慢：~dms" ms)))
         (let ((start (get-internal-real-time)))
           (eikonal.document:document-fragment buffer)
           (let ((ms (ms-since start)))
             (format t "~&document-fragment: ~dms~%" ms)
             (assert (< ms 2000) () "document-fragment 太慢：~dms" ms)))
         (let ((start (get-internal-real-time)))
           (eikonal.page:document-of-buffer buffer)
           (let ((ms (ms-since start)))
             (format t "~&document-of-buffer: ~dms~%" ms)
             (assert (< ms 2000) () "document-of-buffer 太慢：~dms" ms)))))
  (ignore-errors (delete-file *path*)))
(format t "~&@@@ OPEN-LATENCY-OK~%")
