;;; 审计：EL1 P1 惰性盒 —— 20MB 多段文档排版后只留行几何，盒按视口恢复。
;;;
;;;   sbcl --non-interactive --load check-lazy-layout.lisp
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

(defun make-document (lines chars-per-line)
  "LINES 段、每段 CHARS-PER-LINE 个字符，段间 line-break。"
  (let ((nodes '()))
    (dotimes (i lines)
      (push (eikonal.document:make-text-run
             (make-string chars-per-line :initial-element #\x))
            nodes)
      (when (< i (1- lines))
        (push (eikonal.document:make-line-break) nodes)))
    (eikonal.document:make-simple-document :nodes (nreverse nodes))))

(defparameter *document* (make-document 20000 1000))
(defparameter *before* (status-mb "VmRSS:"))
(let* ((start (get-internal-real-time))
       (layout (eikonal.typesetting:typeset-document
                *document* (eikonal.typesetting:make-fixed-metrics)
                :width 800))
       (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                   internal-time-units-per-second))
       (after (status-mb "VmRSS:"))
       (lines (eikonal.typesetting:layout-lines layout)))
  (format t "~&@@@ LAZY-LAYOUT lines=~d chars=20M lazy-p=~s layout-ms=~,1f rss-before=~,1f rss-after=~,1f delta=~,1f~%"
          (length lines)
          (eikonal.typesetting::layout-%lazy-boxes-p layout)
          elapsed *before* after (- (or after 0) (or *before* 0)))
  (check "20k 段 / 20MB 惰性排版 <5s" (< elapsed 5000.0)
         (format nil "~,1fms" elapsed))
  (check "惰性模式：初始所有行无盒"
         (every (lambda (line)
                  (null (eikonal.typesetting:line-box-boxes line)))
                (coerce lines 'list)))
  (let* ((start (get-internal-real-time))
         (boxes (eikonal.typesetting:layout-boxes-in layout 0 400)))
    (check "首屏恢复盒 <500ms 且非空"
           (and (plusp (length boxes))
                (< (/ (* 1000.0 (- (get-internal-real-time) start))
                      internal-time-units-per-second)
                   500.0))
           (format nil "~d 盒 ~,1fms" (length boxes)
                   (/ (* 1000.0 (- (get-internal-real-time) start))
                      internal-time-units-per-second))))
  (let ((caret (multiple-value-list
                (eikonal.typesetting:layout-caret
                 layout (eikonal.document:make-document-position 39998 5)))))
    (check "远处 caret 能恢复所在行"
           (and (first caret) (second caret))
           (format nil "~s" caret)))
  ;; 只改一段：下次 layout 复用其余段的几何，不再整篇断行/造盒。
  (eikonal.document:document-replace
   *document*
   (eikonal.document:make-document-range
    (eikonal.document:make-document-position 20000 0)
    (eikonal.document:make-document-position 20001 0))
   (list (eikonal.document:make-text-run
          (make-string 1000 :initial-element #\y))))
  (let* ((start (get-internal-real-time))
         (second (eikonal.typesetting:typeset-document
                  *document* (eikonal.typesetting:make-fixed-metrics)
                  :width 800))
         (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                     internal-time-units-per-second)))
    (check "改一段后的重排 <500ms"
           (< elapsed 500.0)
           (format nil "~,1fms" elapsed))
    (check "改一段后行数不变、仍是惰性"
           (and (eikonal.typesetting::layout-%lazy-boxes-p second)
                (= (length (eikonal.typesetting:layout-lines second))
                   (length (eikonal.typesetting:layout-lines layout))))
           (format nil "~d 行" (length (eikonal.typesetting:layout-lines second))))))

(unless (report-audit :label "惰性排版")
  (uiop:quit 1))
