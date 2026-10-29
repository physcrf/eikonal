;;; 审计：typeset 性能门禁（只抓数量级回退，不追精确毫秒）。
;;;
;;; 阈值按 2026-10-30 本机数字的 10 倍量级给：首次 20k 行 146ms、改一行 18ms、
;;; 5000 注解 11ms。复现历史回退（20k 行键入 2.7s、O(n²) 前缀量宽）会直接失败。
;;;
;;;   sbcl --non-interactive --load check-layout-perf.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.typesetting" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defun check-ms (label start limit)
  (let ((ms (* 1000.0 (/ (- (get-internal-real-time) start)
                         internal-time-units-per-second))))
    (check (format nil "~a < ~ams" label limit)
           (< ms limit)
           (format nil "~,1f ms" ms))))

(defun make-line-document (line-count)
  (eikonal.document:make-text-document
   (with-output-to-string (out)
     (loop for i below line-count
           do (format out "line ~d with some words~%" i)))))

;;; ---------------------------------------------------------------------------
;;; 1. 20k 行：首次、缓存、改一行
;;; ---------------------------------------------------------------------------

(let* ((document (make-line-document 20000))
       (metrics (eikonal.typesetting:make-fixed-metrics)))
  (eikonal.typesetting:layout-cache-clear)
  (let ((start (get-internal-real-time)))
    (let ((layout (eikonal.typesetting:typeset-document
                   document metrics :width 800)))
      (check-ms "20000 行首次排版" start 2000)
      (check "20000 行排出的行数正确"
             (= 20000 (length (eikonal.typesetting:layout-lines layout))))))
  (let ((start (get-internal-real-time)))
    (dotimes (i 100)
      (declare (ignore i))
      (eikonal.typesetting:typeset-document document metrics :width 800))
    (check-ms "20000 行缓存命中 100 次" start 200))
  (let ((start (get-internal-real-time)))
    (eikonal.document:document-insert
     document
     (eikonal.document:make-document-position 1 0)
     (list (eikonal.document:make-text-run "X")))
    (eikonal.typesetting:typeset-document document metrics :width 800)
    (check-ms "20000 行改一行" start 400)))

;;; ---------------------------------------------------------------------------
;;; 2. 查询：caret 与视口各 1000 次
;;; ---------------------------------------------------------------------------

(let* ((document (make-line-document 20000))
       (metrics (eikonal.typesetting:make-fixed-metrics))
       (layout (eikonal.typesetting:typeset-document
                document metrics :width 800))
       (position (eikonal.document:make-document-position 10000 0)))
  (let ((start (get-internal-real-time)))
    (dotimes (i 1000)
      (declare (ignore i))
      (eikonal.typesetting:layout-caret layout position))
    (check-ms "caret 查询 1000 次" start 200))
  (let ((start (get-internal-real-time)))
    (dotimes (i 1000)
      (declare (ignore i))
      (eikonal.typesetting:layout-boxes-in layout 1400 1540))
    (check-ms "视口查询 1000 次" start 200)))

;;; ---------------------------------------------------------------------------
;;; 3. 注解：5000 条
;;; ---------------------------------------------------------------------------

(let* ((document (make-line-document 5000)))
  (loop for i below 5000
        do (eikonal.document:document-add-annotation
            document
            (eikonal.document:make-annotation
             (eikonal.document:make-document-position (* 2 i) 0)
             (eikonal.document:make-document-position (* 2 i) 1)
             (list :ink :red))))
  (let ((metrics (eikonal.typesetting:make-fixed-metrics))
        (start (get-internal-real-time)))
    (eikonal.typesetting:layout-cache-clear)
    (eikonal.typesetting:typeset-document document metrics :width 800)
    (check-ms "5000 条注解排版" start 1500)))

;;; ---------------------------------------------------------------------------
;;; 4. 120 条聊天消息形状的块文档
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (loop for i below 120
                               collect (eikonal.document:make-block
                                        :message
                                        (list (eikonal.document:make-text-run
                                               (format nil "message ~d" i)))))))
       (metrics (eikonal.typesetting:make-fixed-metrics))
       (start (get-internal-real-time)))
  (eikonal.typesetting:layout-cache-clear)
  (eikonal.typesetting:typeset-document document metrics :width 800)
  (check-ms "120 条聊天消息排版" start 500))

;;; ---------------------------------------------------------------------------
;;; 5. 绘制只走视口：20k 行画 700px 高的一段
;;; ---------------------------------------------------------------------------

(let* ((document (make-line-document 20000))
       (metrics (eikonal.typesetting:make-fixed-metrics))
       (layout (eikonal.typesetting:typeset-document
                document metrics :width 800)))
  (eikonal.clim.raster-image:with-output-to-rgba-pattern
      (stream :width 900 :height 700)
    (let ((start (get-internal-real-time)))
      (eikonal.editor.base:paint-typeset-layout
       layout stream :x 12 :y 12 :clip-y0 5000 :clip-y1 5700)
      (check-ms "20k 行只画视口" start 200))))

;;; ---------------------------------------------------------------------------
;;; 6. 聊天长会话：800 条消息的 document + 首次排版
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (paragraph (format nil "~{~a ~}"
                          (loop repeat 60
                                collect "这是一段用于测量长会话布局的中文正文。"))))
  (loop for i below 800
        do (eikonal.chat:chat-append-message
            session
            (if (evenp i) :user :assistant)
            (if (evenp i) paragraph
                (format nil "**回答 ~d**~%~a" i paragraph))
            :kind :text :final-p (oddp i)))
  (eikonal.clim.raster-image:with-output-to-rgba-pattern
      (stream :width 900 :height 700)
    (let ((document nil)
          (metrics (eikonal.editor.base:make-clim-metrics stream))
          (start (get-internal-real-time)))
      (setf document (eikonal.chat:chat-session-document session))
      (eikonal.typesetting:layout-cache-clear)
      (eikonal.typesetting:typeset-document document metrics :width 860)
      (check-ms "800 条聊天消息首次排版（CLIM 度量）" start 800))))

(unless (report-audit :label "layout 性能检查") (uiop:quit 1))
(format t "@@@ LAYOUT-PERF-OK~%")
(finish-output)
