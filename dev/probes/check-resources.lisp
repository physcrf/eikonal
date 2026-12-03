;;; B10 探针：资源快照与输入/重画采样的 p50/p95（不要求开窗）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-resources.lisp
;;;
;;; 不是门禁；只回答「仪表盘读得到数字、分位数算法对」。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(let ((snapshot (eikonal.editor.base::resource-snapshot)))
  (format t "~&snapshot: rss=~a dynamic=~a consed=~a fds=~a threads=~a errors=~a~%"
          (getf snapshot :rss-mb) (getf snapshot :dynamic-space-mb)
          (getf snapshot :bytes-consed-mb) (getf snapshot :fds)
          (getf snapshot :threads) (getf snapshot :errors))
  (assert (and (integerp (getf snapshot :dynamic-space-mb))
               (plusp (getf snapshot :dynamic-space-mb))))
  (assert (and (integerp (getf snapshot :threads))
               (plusp (getf snapshot :threads))))
  (assert (integerp (getf snapshot :errors)))
  (assert (or (null (getf snapshot :fds))
              (and (integerp (getf snapshot :fds))
                   (plusp (getf snapshot :fds))))))

;; 固定样本 1..100：p50 = 50，p95 = 95，max = 100。
(let ((frame (list :probe-frame)))
  (loop for ms from 1 to 100
        do (eikonal.editor.base::%resource-note-sample frame :input ms))
  (let ((summary (eikonal.editor.base::input-latency-summary frame)))
    (format t "~&input summary: ~s~%" summary)
    (assert (= 100 (getf summary :samples)))
    (assert (= 50 (getf summary :p50)))
    (assert (= 95 (getf summary :p95)))
    (assert (= 100 (getf summary :max))))
  ;; 上限：再多也不超过 *resource-sample-limit*。
  (loop for ms from 101 to 400
        do (eikonal.editor.base::%resource-note-sample frame :input ms))
  (let ((summary (eikonal.editor.base::input-latency-summary frame)))
    (format t "~&bounded: samples=~d limit=~d~%"
            (getf summary :samples)
            eikonal.editor.base::*resource-sample-limit*)
    (assert (= eikonal.editor.base::*resource-sample-limit*
               (getf summary :samples)))))

;; 帮助页能渲染（没有 frame 时输入/重画写「还没有样本」）。
(let ((output (eikonal.editor.base::help-render-topic '(:resources))))
  (assert output)
  (format t "~&help topic :resources renders~%"))

(format t "~&@@@ B10-RESOURCES-PROBE-OK~%")
