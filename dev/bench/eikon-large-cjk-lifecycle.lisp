;;; L6/L7：40MB 中文多段页的保存/autosave 与惰性盒滚动基线（手动跑，不进 quick/full）。
;;;
;;;   EIKONAL_AUTOSAVE_DIR=/tmp/eikonal-autosave-bench \
;;;     sbcl --dynamic-space-size 1024 --non-interactive \
;;;     --load dev/bench/eikon-large-cjk-lifecycle.lisp
;;;
;;; 复用 eikon-large-cjk.lisp 的 1,400 段 × 10,000 中文字（约 42MB）。数字打印成
;;; `@@@ EIKON-LARGE-CJK-LIFECYCLE ...`；计时都是毫秒，RSS 是 /proc/self/status 的 VmRSS。
(cl:in-package #:cl-user)

;; autosave 走 EIKONAL.EDITOR，CLIM/SDL 只加载不开窗；仍固定离屏，避免无显示环境。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf asdf:*compile-file-warnings-behaviour* :ignore
      asdf:*compile-file-failure-behaviour* :ignore)
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defparameter *directory*
  (merge-pathnames "_eikon-large-cjk-lifecycle/" (uiop:temporary-directory)))
(ensure-directories-exist *directory*)

(defun probe-path (name) (merge-pathnames name *directory*))
(defun ms (start)
  (/ (* 1000.0 (- (get-internal-real-time) start))
     internal-time-units-per-second))
(defun rss-mb ()
  (ignore-errors
    (with-open-file (in "/proc/self/status")
      (loop for line = (read-line in nil nil)
            while line
            when (search "VmRSS:" line)
              do (return (/ (parse-integer line :junk-allowed t :start 6) 1024.0))))))

(defun write-multi (path paragraphs chars)
  "PARAGRAPHS 段 × CHARS 中文字的合法 `.eikon` 页面。"
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create :external-format :utf-8)
    (format out ";;; eikonal-version: 1~%;;; eikonal-requires: ~%")
    (format out "(eikonal.base:document~%")
    (let ((text (make-string chars :initial-element #\中)))
      (dotimes (i paragraphs)
        (declare (ignore i))
        (format out "  ~s~%  :line~%" text)))
    (format out ")~%"))
  path)

(defun report-lifecycle (&rest fields)
  (format t "~&@@@ EIKON-LARGE-CJK-LIFECYCLE ~{~a~^ ~}~%"
          (loop for (key value) on fields by #'cddr
                collect (format nil "~(~a~)=~a" key value)))
  (finish-output))

(defun percentile (sorted p)
  (when sorted
    (let* ((n (length sorted))
           (index (min (1- n) (floor (* p n)))))
      (nth index sorted))))

(defun time-string (start)
  (round (ms start)))

(let* ((path (write-multi (probe-path "40m-cjk-paragraphs.eikon") 1400 10000))
       (load-start (get-internal-real-time))
       (document (eikonal.eikon:eikon-document-load path))
       (load-ms (ms load-start))
       (metrics (eikonal.typesetting:make-fixed-metrics))
       (layout-start (get-internal-real-time))
       (layout (eikonal.typesetting:typeset-document document metrics :width 800))
       (layout-ms (ms layout-start))
       (source-length (eikonal.file-io:tree-document-text-length document)))
  (report-lifecycle :shape :paragraphs
          :size-mb 42
          :source-chars source-length
          :load-ms (round load-ms)
          :layout-ms (round layout-ms)
          :lazy (eikonal.typesetting::layout-%lazy-boxes-p layout)
          :lines (length (eikonal.typesetting:layout-lines layout))
          :rss-mb (round (or (rss-mb) 0)))

  ;; --- L1/L2：20MiB 多段复测 + 40MB 的段落守卫成本 ------------------------
  (let* ((budget-start (get-internal-real-time))
         (unused (eikonal.file-io:ensure-document-element-budget document))
         (budget-ms (ms budget-start)))
    (declare (ignore unused))
    (let* ((path20 (write-multi (probe-path "20m-cjk-paragraphs.eikon") 700 10000))
           (load-start (get-internal-real-time))
           (doc20 (eikonal.eikon:eikon-document-load path20))
           (load20-ms (ms load-start))
           (layout-start (get-internal-real-time))
           (layout20 (eikonal.typesetting:typeset-document doc20 metrics :width 800))
           (layout20-ms (ms layout-start)))
      (report-lifecycle :shape :paragraphs-20m
              :size-mb 21
              :load-ms (round load20-ms)
              :layout-ms (round layout20-ms)
              :lazy (eikonal.typesetting::layout-%lazy-boxes-p layout20)
              :lines (length (eikonal.typesetting:layout-lines layout20))
              :budget-40m-ms (round budget-ms)
              :rss-mb (round (or (rss-mb) 0)))))

  ;; --- L1：与历史「20MiB / 20k 段」同形状的复测 --------------------------
  (let* ((path20k (write-multi (probe-path "20m-cjk-20k-paragraphs.eikon")
                               20000 350))
         (load-start (get-internal-real-time))
         (doc20k (eikonal.eikon:eikon-document-load path20k))
         (load20k-ms (ms load-start))
         (layout-start (get-internal-real-time))
         (layout20k (eikonal.typesetting:typeset-document doc20k metrics :width 800))
         (layout20k-ms (ms layout-start)))
    (report-lifecycle :shape :paragraphs-20k
                      :load-ms (round load20k-ms)
                      :layout-ms (round layout20k-ms)
                      :lazy (eikonal.typesetting::layout-%lazy-boxes-p layout20k)
                      :lines (length (eikonal.typesetting:layout-lines layout20k))
                      :rss-mb (round (or (rss-mb) 0)))
    ;; 同形状、旧 8Mi 字符阈值再排一次：隔离「1.5Mi 才进惰性」本身的代价。
    (let* ((old-start (get-internal-real-time))
           ;; 换一份 document：TYPESET-DOCUMENT 按 document 缓存，直接重排同一份会命中。
           (old-doc (eikonal.eikon:eikon-document-load path20k))
           (old-layout
             (let ((eikonal.typesetting:*lazy-boxes-threshold*
                     (* 8 1024 1024)))
               (eikonal.typesetting:typeset-document old-doc metrics :width 800)))
           (old-ms (ms old-start)))
      (report-lifecycle :shape :paragraphs-20k-old8mi
                        :layout-ms (round old-ms)
                        :lazy (eikonal.typesetting::layout-%lazy-boxes-p old-layout)
                        :lines (length (eikonal.typesetting:layout-lines old-layout))
                        :rss-mb (round (or (rss-mb) 0)))))

  ;; --- L6.1 整份保存 + 读回节点/正文等价 -----------------------------------
  (let* ((save-path (probe-path "40m-cjk-saved.eikon"))
         (save-start (get-internal-real-time))
         (saved (eikonal.eikon:eikon-document-save document save-path))
         (save-ms (ms save-start))
         (reload-start (get-internal-real-time))
         (reloaded (eikonal.eikon:eikon-document-load save-path))
         (reload-ms (ms reload-start)))
    (report-lifecycle :shape :save
            :save-ms (round save-ms)
            :reload-ms (round reload-ms)
            :nodes-before (eikonal.document:document-node-count document)
            :nodes-after (eikonal.document:document-node-count reloaded)
            :chars-before source-length
            :chars-after (eikonal.file-io:tree-document-text-length reloaded)
            :same-p (and (= (eikonal.document:document-node-count document)
                            (eikonal.document:document-node-count reloaded))
                         (= source-length
                            (eikonal.file-io:tree-document-text-length reloaded)))
            :saved-path (length (namestring saved))
            :rss-mb (round (or (rss-mb) 0))))

  ;; --- L6.2 autosave：与 AUTOSAVE-SESSION 同一条 MODE-SERIALIZE-DOCUMENT 路径
  (let* ((mode (eikonal.editor.api:find-mode "eikon-mode"))
         (serialize-start (get-internal-real-time))
         (text (eikonal.base:mode-serialize-document mode document :path path))
         (serialize-ms (ms serialize-start))
         (snapshot-start (get-internal-real-time))
         (snapshot (eikonal.editor.base::autosave-write-snapshot
                    text :document path
                    (eikonal.document:document-revision document)))
         (snapshot-ms (ms snapshot-start)))
    (report-lifecycle :shape :autosave
            :serialize-ms (round serialize-ms)
            :chars (length text)
            :snapshot-ms (round snapshot-ms)
            :snapshot-bytes (with-open-file (in snapshot :element-type '(unsigned-byte 8))
                              (file-length in))
            :rss-mb (round (or (rss-mb) 0))))

  ;; --- L7 惰性盒：随机段首 ensure（miss）与同段重复 ensure（hit）---------
  (let* ((line-count (length (eikonal.typesetting:layout-lines layout)))
         (height (eikonal.typesetting:layout-height layout))
         (paragraphs 200)
         (miss-times '())
         (hit-times '()))
    (dotimes (i paragraphs)
      (let* ((y (* height (/ (+ i 0.5) paragraphs)))
             (line (eikonal.typesetting:layout-line-at-y layout y))
             (start (get-internal-real-time)))
        (eikonal.typesetting:ensure-line-boxes layout line)
        (push (ms start) miss-times)
        ;; 同一个 line 再要一次：段落已在 LRU 里，应该是纯查表。
        (setf start (get-internal-real-time))
        (eikonal.typesetting:ensure-line-boxes layout line)
        (push (ms start) hit-times)))
    (let ((miss (sort miss-times #'<))
          (hit (sort hit-times #'<)))
      (report-lifecycle :shape :lazy-ensure
              :lines line-count
              :paragraphs paragraphs
              :miss-p50 (round (percentile miss 0.50))
              :miss-p95 (round (percentile miss 0.95))
              :miss-max (round (first (last miss)))
              :hit-p95 (round (percentile hit 0.95))
              :hit-max (round (first (last hit)))
              :rss-mb (round (or (rss-mb) 0))))))

(format t "~&@@@ EIKON-LARGE-CJK-LIFECYCLE-DONE dir=~a~%" *directory*)
(finish-output)
(uiop:quit 0)
