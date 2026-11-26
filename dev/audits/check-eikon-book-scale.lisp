;;; 审计：BK1 P5 规模样本 —— 100 章 / 50MB 的书在预算下打开。
;;;
;;;   sbcl --non-interactive --load check-eikon-book-scale.lisp
;;;
;;; 默认预算 5MB：只解析约 10 章，其余保留 :budget 声明；测打开时间/RSS。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic")
  (asdf:load-system "eikonal.eikon.book"))

(defparameter *dir* (merge-pathnames "_eikon-book-scale/" (uiop:getcwd)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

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

(defun write-chapter (path bytes)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (format out ";;; eikonal-version: 1~%;;; eikonal-requires: ~%")
    (format out "(eikonal.base:document~%  (eikonal.base:make-block-page :heading (list ~s) :attributes (list :heading-level 1))~%"
            (format nil "Chapter ~a" (file-namestring path)))
    (let ((chunk (make-string 200000 :initial-element #\x)))
      (loop for written = 0 then (+ written (length chunk))
            while (< written bytes)
            do (write-string chunk out)))
    (format out ")~%"))
  path)

(defun page-text (forms)
  (with-output-to-string (out)
    (format out ";;; eikonal-version: 1~%;;; eikonal-requires: ~%;;; eikonal-style: book~%")
    (format out "(eikonal.base:document~%")
    (dolist (form forms) (format out "  ~a~%" form))
    (format out ")~%")))

(dotimes (chapter 100)
  (write-chapter (merge-pathnames (format nil "ch~3,'0d.eikon" (1+ chapter)) *dir*)
                 (* 500 1024)))
(defparameter *parent*
  (let ((forms '()))
    (dotimes (chapter 100)
      (push (format nil "(eikonal.base:make-block-page :include '() :attributes (list :path ~s))"
                    (format nil "ch~3,'0d.eikon" (1+ chapter)))
            forms))
    (let ((path (merge-pathnames "book.eikon" *dir*)))
      (with-open-file (out path :direction :output :if-exists :supersede
                                :external-format :utf-8)
        (write-string (page-text (nreverse forms)) out))
      path)))

(let* ((before (status-mb "VmRSS:"))
       (eikonal.eikon::*eikon-include-load-budget* (* 5 1024 1024))
       (start (get-internal-real-time))
       (document (eikonal.eikon:eikon-document-load *parent*))
       (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                   internal-time-units-per-second))
       (after (status-mb "VmRSS:"))
       (includes (remove-if-not #'eikonal.eikon:eikon-include-block-p
                                (coerce (eikonal.document:document-nodes document)
                                        'list)))
       (statuses (mapcar #'eikonal.eikon:eikon-include-status includes))
       (loaded (count :loaded statuses))
       (budget (count :budget statuses)))
  (format t "~&@@@ BOOK-SCALE chapters=100 bytes=50MiB loaded=~d budget=~d open-ms=~,1f rss-before=~,1f rss-after=~,1f delta=~,1f~%"
          loaded budget elapsed before after (- (or after 0) (or before 0)))
  (check "100 章 / 50MB 预算打开 <2s" (< elapsed 2000.0)
         (format nil "~,1fms" elapsed))
  (check "预算只加载约 5MB 的章，其余 :budget"
         (and (plusp loaded) (plusp budget) (= 100 (+ loaded budget)))
         (format nil "loaded=~d budget=~d" loaded budget))
  (check "RSS 增量有界（<250MB）"
         (or (null before) (null after)
             (< (- after before) 250.0))
         (format nil "before=~s after=~s" before after)))

(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(unless (report-audit :label "书规模")
  (uiop:quit 1))
(uiop:quit 0)
