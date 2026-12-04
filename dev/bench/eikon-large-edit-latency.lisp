;;; O0/O1：40MB 中文多段 flat 页的「中段键入 → 重排」延迟基准（手动跑，不是门禁）。
;;;
;;;   make large-edit-latency
;;;   sbcl --dynamic-space-size 1024 --non-interactive \
;;;     --load dev/bench/eikon-large-edit-latency.lisp
;;;
;;; 形状与 O 线复核一致：`.eikon` 单页、1,400 段 × 10,000 中文字（约 42MB），
;;; 扁平顶层字符串 + `:line`（不是 block 包裹的段落）。每段是一个顶层 text-run，
;;; 后面跟一个 line-break，所以 1,400 段 = 2,800 个顶层节点。
;;;
;;; 测的是真实键入路径（tree backend 的 %TREE-DOCUMENT-INSERT）：
;;;   1. 首排；
;;;   2. 第 0 / 700 / 1399 段中段键入 10 次，每次键入后重新 typeset；
;;;   3. 顶层中段插入一个新 text-run 节点（结构性插入，节点数应 +1）；
;;;   4. 末尾追加一个 text-run 节点。
;;; 数字打印成 `@@@ EIKON-LARGE-EDIT ...` 行；时间单位毫秒，RSS 取 /proc 的 VmRSS。
;;;
;;; 判据（O 线 §6）：第 0/中段键入后重排 p95 ≤150ms，末尾 ≤100ms，普通键入不增节点。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf asdf:*compile-file-warnings-behaviour* :ignore
      asdf:*compile-file-failure-behaviour* :ignore)
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.typesetting" :silent t))

(defparameter *directory*
  (merge-pathnames "_eikon-large-edit-latency/" (uiop:temporary-directory)))
(ensure-directories-exist *directory*)

(defparameter *paragraphs* 1400)
(defparameter *chars* 10000)
(defparameter *width* 800)
(defparameter *strokes* 10
  "每个目标段键入几次；每次都在 run 内不同偏移。p95 用 10 个样本，单个 GC
尖峰不会直接当成 p95。")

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

(defun report-latency (&rest fields)
  (format t "~&@@@ EIKON-LARGE-EDIT ~{~a~^ ~}~%"
          (loop for (key value) on fields by #'cddr
                collect (format nil "~(~a~)=~a" key value)))
  (finish-output))

(defun percentile (sorted p)
  (when sorted
    (let* ((n (length sorted))
           (index (min (1- n) (floor (* p n)))))
      (nth index sorted))))

(defvar *document* nil)
(defvar *metrics* nil)

(defun node-index-of-paragraph (paragraph)
  "第 PARAGRAPH 段的 text-run 在顶层节点表里的下标（段后跟 line-break）。"
  (* 2 paragraph))

(defun type-once (paragraph offset)
  "在 PARAGRAPH 段的 OFFSET 处键入一个字符，返回 (VALUES 键入+插入 ms 节点数)。"
  (let ((start (get-internal-real-time)))
    (eikonal.base::%tree-document-insert
     *document*
     (eikonal.document:make-document-position
      (node-index-of-paragraph paragraph) offset)
     (list (eikonal.document:make-text-run "X")))
    (ms start)))

(defun relayout ()
  (let ((start (get-internal-real-time)))
    (eikonal.typesetting:typeset-document *document* *metrics* :width *width*)
    (ms start)))

(defun report-strokes (label paragraph)
  (let ((nodes-before (eikonal.document:document-node-count *document*))
        (times '())
        (insert-times '())
        (node-counts '()))
    (dotimes (i *strokes*)
      ;; 每次换一个 run 内偏移，避免总在同一位置（仍是普通正文键入）。
      (let* ((offset (+ 500 (* 900 i)))
             (insert-ms (type-once paragraph offset)))
        (push insert-ms insert-times)
        (push (relayout) times)
        (push (eikonal.document:document-node-count *document*) node-counts)
        (format t "~&@@@ EIKON-LARGE-EDIT-STROKE label=~(~a~) paragraph=~d offset=~d typed-ms=~d relayout-ms=~d nodes=~d~%"
                label paragraph offset (round insert-ms) (round (first times))
                (first node-counts))
        (finish-output)))
    (let* ((sorted (sort (copy-list times) #'<))
           (insert-sorted (sort (copy-list insert-times) #'<))
           (last-node (car node-counts)))
      (report-latency :shape label
              :paragraph paragraph
              :offset-range "500..8600"
              :paragraphs *paragraphs*
              :nodes-before nodes-before
              :nodes-after last-node
              :nodes-stable-p (= nodes-before last-node)
              :typed-ms-p50 (round (percentile insert-sorted 0.50))
              :typed-ms-p95 (round (percentile insert-sorted 0.95))
              :relayout-ms-p50 (round (percentile sorted 0.50))
              :relayout-ms-p95 (round (percentile sorted 0.95))
              :relayout-ms-max (round (first (last sorted)))
              :lines (length (eikonal.typesetting:layout-lines
                              (gethash *document* eikonal.typesetting::*layouts*)))
              :rss-mb (round (or (rss-mb) 0))))))

;;; --- 0. 建页 + 载入 + 首排 ------------------------------------------------

(let* ((path (write-multi (probe-path "40m-cjk-paragraphs.eikon")
                          *paragraphs* *chars*))
       (load-start (get-internal-real-time))
       (document (eikonal.eikon:eikon-document-load path))
       (load-ms (ms load-start)))
  (setf *document* document
        *metrics* (eikonal.typesetting:make-fixed-metrics))
  (let* ((layout-start (get-internal-real-time))
         (layout (eikonal.typesetting:typeset-document document *metrics*
                                                        :width *width*))
         (layout-ms (ms layout-start)))
    (report-latency :shape :first-layout
            :paragraphs *paragraphs*
            :chars-per-paragraph *chars*
            :size-mb 42
            :load-ms (round load-ms)
            :layout-ms (round layout-ms)
            :nodes (eikonal.document:document-node-count document)
            :lines (length (eikonal.typesetting:layout-lines layout))
            :lazy (eikonal.typesetting::layout-%lazy-boxes-p layout)
            :rss-mb (round (or (rss-mb) 0))))

  ;; --- 1. 第 0 / 中 / 末段的中段键入 + 重排 --------------------------------
  (report-strokes :paragraph-0 0)
  (report-strokes :paragraph-700 700)
  (report-strokes :paragraph-last (1- *paragraphs*))

  ;; --- 2. 顶层中段结构性插入一个 text-run（节点数 +1） ---------------------
  (let* ((before (eikonal.document:document-node-count document))
         (position (eikonal.document:make-document-position
                    (node-index-of-paragraph 700) 0))
         (start (get-internal-real-time))
         (new-position (eikonal.document:document-insert
                        document position
                        (list (eikonal.document:make-text-run "结构性插入"))))
         (insert-ms (ms start))
         (relayout-ms (relayout)))
    (report-latency :shape :top-level-node-insert
            :insert-ms (round insert-ms)
            :relayout-ms (round relayout-ms)
            :nodes-before before
            :nodes-after (eikonal.document:document-node-count document)
            :caret (eikonal.document:document-position-index new-position)
            :rss-mb (round (or (rss-mb) 0))))

  ;; --- 3. 末尾追加一个 text-run 节点 ---------------------------------------
  (let* ((before (eikonal.document:document-node-count document))
         (start (get-internal-real-time))
         (new-position (eikonal.document:document-insert
                        document
                        (eikonal.document:make-document-position before 0)
                        (list (eikonal.document:make-text-run "末尾追加"))))
         (insert-ms (ms start))
         (relayout-ms (relayout)))
    (report-latency :shape :end-append
            :insert-ms (round insert-ms)
            :relayout-ms (round relayout-ms)
            :nodes-before before
            :nodes-after (eikonal.document:document-node-count document)
            :caret (eikonal.document:document-position-index new-position)
            :rss-mb (round (or (rss-mb) 0)))))

(format t "~&@@@ EIKON-LARGE-EDIT-DONE dir=~a~%" *directory*)
(finish-output)
(uiop:quit 0)
