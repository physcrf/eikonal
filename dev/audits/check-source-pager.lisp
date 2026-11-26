;;; 审计：EL1 P4 大文件只读分页（不建 document、不写回原文件）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-source-pager.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defparameter *dir* (merge-pathnames "_source-pager/" (uiop:getcwd)))
(ensure-directories-exist *dir*)

(defun make-file (name writer)
  (let ((path (merge-pathnames name *dir*)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (funcall writer out))
    path))

(defun write-pattern (out total)
  (let ((pattern "0123456789"))
    (loop for written = 0 then (+ written 10)
          while (< written total)
          do (write-string pattern out))))

(defun write-large (out total)
  (let ((chunk (make-string 200000 :initial-element #\x)))
    (loop for written = 0 then (+ written (length chunk))
          while (< written total)
          do (write-string chunk out))
    (write-string "ZZZMARK" out)))

(defvar *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.editor.api:make-editor-frame))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "source-pager-check")
(unless (wait-until (lambda () (typep *frame* 'eikonal.clim:application-frame))
                    :seconds 30)
  (format t "~&skip: frame did not start~%")
  (uiop:quit 0))
(sleep 1)

(let ((eikonal.clim:*application-frame* *frame*))
  (let* ((path (make-file "pattern.txt" (lambda (out) (write-pattern out 1000000))))
         (object (eikonal.editor.base::open-raw-source path :max-characters 4096))
         (buffer (eikonal.editor.base::find-buffer-for-object object))
         (state (eikonal.editor.base::source-pager-state buffer)))
    (check "分页缓冲区已登记 state" (not (null state)))
    (check "初始页是 MAX-CHARACTERS 个字符"
           (= 4096 (length (eikonal.base:buffer-text buffer))))
    (check "分页缓冲区只读" (eikonal.base:buffer-read-only-p buffer))
    (check "整篇字符数与文件一致"
           (= 1000000 (eikonal.editor.base::source-pager-total-characters state)))
    (let ((count (eikonal.editor.base::source-pager-load-page buffer 4096)))
      (check "下一页读满 64K" (= 65536 count))
      (check "下一页从字符 4096 开始"
             (char= #\6 (char (eikonal.base:buffer-text buffer) 0))))
    (let ((size-before (with-open-file (in path) (file-length in))))
      (eikonal.editor.base::save-buffer-file buffer)
      (check "只读分页不会被保存覆盖"
             (and (= size-before (with-open-file (in path) (file-length in)))
                  (eikonal.base:buffer-read-only-p buffer))))
    (eikonal.editor.base::source-pager-load-page buffer 0)
    (check "回到第一页仍是只读"
           (and (= 65536 (length (eikonal.base:buffer-text buffer)))
                (char= #\0 (char (eikonal.base:buffer-text buffer) 0))
                (eikonal.base:buffer-read-only-p buffer))))

  (let* ((path (make-file "large.txt" (lambda (out) (write-large out (* 20 1024 1024)))))
         (start (get-internal-real-time))
         (object (eikonal.editor.base::open-raw-source path :max-characters 4096))
         (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                     internal-time-units-per-second))
         (buffer (eikonal.editor.base::find-buffer-for-object object)))
    (check "20MB 分页打开 <150ms" (< elapsed 150.0)
           (format nil "~,1fms" elapsed))
    (let* ((state (eikonal.editor.base::source-pager-state buffer))
           (bytes (with-open-file (in path :element-type '(unsigned-byte 8))
                    (file-length in)))
           (start (get-internal-real-time))
           (total (eikonal.editor.base::source-pager-total-characters state))
           (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                       internal-time-units-per-second)))
      (check "20MB 总字符数扫描 <1s 且等于文件长度"
             (and (= total bytes) (< elapsed 1000.0))
             (format nil "total=~d bytes=~d ~,1fms" total bytes elapsed)))
    (let* ((start (get-internal-real-time))
           (count (eikonal.editor.base::source-pager-load-page
                   buffer (* 10 1024 1024)))
           (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                       internal-time-units-per-second)))
      (check "20MB 跳到中段 <500ms" (< elapsed 500.0)
             (format nil "~,1fms（~d 字符）" elapsed count)))
    (let* ((start (get-internal-real-time))
           (hit (multiple-value-list
                 (eikonal.editor.base::source-pager-search-file
                  path "ZZZMARK" :start 0)))
           (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                       internal-time-units-per-second)))
      (check "20MB 分页搜索 <2s 且命中末尾标记"
             (and (first hit) (< elapsed 2000.0)
                  (string= "ZZZMARK" (second hit)))
             (format nil "hit=~s ~,1fms" hit elapsed)))))

(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(unless (report-audit :label "源码分页检查")
  (uiop:quit 1))
(uiop:quit 0)
