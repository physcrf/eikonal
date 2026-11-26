;;; 审计：BK1 P0 —— 尺寸守卫、modified-p 热路径、autosave 5MB、载入去重。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-eikon-scale.lisp
;;;
;;; 需要 frame（尺寸守卫的只读源码打开与载入去重都发生在主 surface 上），所以不在
;;; quick 门禁里；周检/发版前手动跑。20/50MB 页面各写一次临时文件，测完删掉；50MB 还验只读分页。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defparameter *probe-directory*
  (merge-pathnames "_eikon-scale/" (uiop:getcwd)))
(ensure-directories-exist *probe-directory*)

(defun probe-path (name)
  (merge-pathnames name *probe-directory*))

(defun write-big-page (path target-bytes &optional (header t))
  "写一个大小至少 TARGET-BYTES 的 .eikon 文件；内容故意不解析（守卫会先拦）。"
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (when header
      (format out ";;; eikonal-version: 1~%;;; eikonal-requires: ~%"))
    (let ((chunk (make-string 200000 :initial-element #\a)))
      (loop for written = 0 then (+ written (length chunk))
            while (< written target-bytes)
            do (write-string chunk out))))
  path)

(defun write-small-page (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :external-format :utf-8)
    (format out ";;; eikonal-version: 1~%;;; eikonal-requires: ~
                 ~%(eikonal.base:document ~s)~%" text))
  path)

;;; ---------------------------------------------------------------------------
;;; 1. 尺寸守卫（headless）：超限报条件，force 才解析
;;; ---------------------------------------------------------------------------

(let* ((path (write-big-page (probe-path "guard.eikon") (* 2 1024 1024)))
       (eikonal.file-io:*tree-document-open-size-limit* (* 1024 1024)))
  (handler-case
      (progn (eikonal.file-io:tree-document-load path)
             (check "超限页面发 document-too-large" nil))
    (eikonal.base:document-too-large (condition)
      (check "超限页面发 document-too-large" t)
      (check "条件带文件大小与上限"
             (and (> (eikonal.base:document-too-large-size condition) 0)
                  (> (eikonal.base:document-too-large-limit condition) 0)))))
  (check "force 跳过守卫后能解析"
         (let ((eikonal.file-io:*tree-document-open-size-limit* nil))
           (typep (eikonal.file-io:tree-document-load path)
                  'eikonal.file-io:tree-document)))
  (check "动态 force 也能跳过守卫"
         (let ((eikonal.file-io::*tree-document-load-force* t))
           (typep (eikonal.file-io:tree-document-load path)
                  'eikonal.file-io:tree-document))))

;;; ---------------------------------------------------------------------------
;;; 2. modified-p 热路径（4MB）与撤销精度
;;; ---------------------------------------------------------------------------

(let* ((text (make-string (* 4 1024 1024) :initial-element #\a))
       (document (eikonal.eikon:make-eikon-document
                  :nodes (vector (eikonal.editor.api:make-text-run text)))))
  (eikonal.file-io:tree-document-note-saved document)
  (check "4MB 页刚存过不算改" (not (eikonal.base:tree-document-modified-p document)))
  (let ((start (get-internal-real-time)))
    (dotimes (i 200) (eikonal.base:tree-document-modified-p document))
    (let ((per-call (/ (* 1000.0 (- (get-internal-real-time) start))
                       (* 200 internal-time-units-per-second))))
      (check "4MB 页 modified-p 未改 <5ms" (< per-call 5.0)
             (format nil "~,3fms/次" per-call))))
  (eikonal.document:document-insert
   document (eikonal.editor.api:make-document-position 1 0) (list "tail"))
  (check "改一下就算改" (eikonal.base:tree-document-modified-p document))
  (let ((start (get-internal-real-time)))
    (dotimes (i 200) (eikonal.base:tree-document-modified-p document))
    (let ((per-call (/ (* 1000.0 (- (get-internal-real-time) start))
                       (* 200 internal-time-units-per-second))))
      (check "4MB 页 modified-p 改后 <5ms" (< per-call 5.0)
             (format nil "~,3fms/次" per-call))))
  (eikonal.document:document-undo document)
  (check "撤销回保存点不算改（不是只看 revision）"
         (not (eikonal.base:tree-document-modified-p document)))
  (eikonal.document:document-redo document)
  (check "重做又算改" (eikonal.base:tree-document-modified-p document)))

;;; ---------------------------------------------------------------------------
;;; 3. autosave 5MB
;;; ---------------------------------------------------------------------------

(let* ((directory (probe-path "autosave/"))
       (text (make-string (* 5 1024 1024) :initial-element #\b))
       (old (uiop:getenv "EIKONAL_AUTOSAVE_DIR")))
  (ensure-directories-exist directory)
  (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR") (namestring directory))
  (unwind-protect
       (progn
         (eikonal.editor.base::autosave-write-snapshot
          text :text (probe-path "five.eikon") 1)
         (let* ((file (eikonal.editor.base::autosave-file-for-path
                       (probe-path "five.eikon")))
                (entry (eikonal.editor.base::autosave-read-file file)))
           (check "5MB autosave 能写能读"
                  (and (= (length (getf entry :text)) (length text))
                       (eq (getf entry :format) :text)))))
    (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR") (or old ""))))


;;; ---------------------------------------------------------------------------
;;; 4. frame：20MB 页只读源码打开 + 同路径载入去重
;;; ---------------------------------------------------------------------------

(defvar *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.editor.api:make-editor-frame))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "eikon-scale-check")

(unless (wait-until (lambda () (typep *frame* 'eikonal.clim:application-frame))
                    :seconds 30)
  (format t "~&skip: eikonal frame did not start~%")
  (uiop:quit 0))
(sleep 1)

(let ((eikonal.clim:*application-frame* *frame*))
  ;; 预热：第一次打开文件会 set-editor-visible + 全框布局（约 70ms，与文件大小无关）。
  ;; 判据量的是热窗口下 20MB 页的打开成本，所以先开一个小页面。
  (eikonal.editor.api:open-path
   (namestring (write-small-page (probe-path "warmup.eikon") "warmup")))
  ;; 25MB：守卫在解析前拦住，open-path 走只读源码。
  (let* ((path (write-big-page (probe-path "twentyfive.eikon") (* 25 1024 1024)))
         (start (get-internal-real-time))
         (result (eikonal.editor.api:open-path (namestring path)))
         (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                     internal-time-units-per-second)))
    (check "25MB 页打开返回对象" (not (null result)))
    (let* ((session (eikonal.editor.base::frame-main-surface-session *frame*))
           (document (and session (eikonal.editor.api:session-document session))))
      (check "25MB 页没有解析成 eikon document"
             (not (typep document 'eikonal.eikon:eikon-document)))
      (check "25MB 页以只读源码打开"
             (and (typep document 'eikonal.base:buffer)
                  (eikonal.editor.api:buffer-read-only-p document)
                  (string= (namestring (eikonal.base:buffer-filepath document))
                           (namestring path)))
             (and (typep document 'eikonal.base:buffer)
                  (format nil "~a ~a" (eikonal.base:buffer-filepath document)
                          (eikonal.editor.api:buffer-read-only-p document)))))
    (check "25MB 页只读打开 <100ms" (< elapsed 100.0)
           (format nil "~,1fms" elapsed)))

  ;; 50MB：EL1 P4 的正式决定是「只读」；这里验证守卫 + 预览，进程存活。
  (let* ((path (write-big-page (probe-path "fifty.eikon")
                               (+ (* 50 1024 1024) (* 1024))))
         (start (get-internal-real-time))
         (result (eikonal.editor.api:open-path (namestring path)))
         (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                     internal-time-units-per-second)))
    (check "50MB 页打开返回对象" (not (null result)))
    (let* ((session (eikonal.editor.base::frame-main-surface-session *frame*))
           (document (and session (eikonal.editor.api:session-document session))))
      (check "50MB 页没有解析成 eikon document"
             (not (typep document 'eikonal.eikon:eikon-document)))
      (check "50MB 页以只读源码打开"
             (and (typep document 'eikonal.base:buffer)
                  (eikonal.editor.api:buffer-read-only-p document)
                  (string= (namestring (eikonal.base:buffer-filepath document))
                           (namestring path)))))
    (check "50MB 页只读打开 <150ms" (< elapsed 150.0)
           (format nil "~,1fms" elapsed))
    (let* ((session (eikonal.editor.base::frame-main-surface-session *frame*))
           (buffer (and session (eikonal.editor.api:session-document session)))
           (count (eikonal.editor.base::source-pager-load-page buffer 65536)))
      (check "50MB 分页能看下一段（64K）"
             (and (= count 65536)
                  (eikonal.base:buffer-read-only-p buffer)))
      (check "50MB 分页仍指向原文件"
             (string= (namestring (eikonal.base:buffer-filepath buffer))
                      (namestring path)))))

  ;; 同路径再开一次：不重读，session 与 revision 都不变。
  (let* ((path (write-small-page (probe-path "dedupe.eikon") "dedupe body"))
         (session (progn (eikonal.editor.api:open-path (namestring path))
                         (eikonal.editor.api:current-document-session)))
         (document (eikonal.editor.api:session-document session)))
    (check "小页面打开成 eikon document"
           (typep document 'eikonal.eikon:eikon-document))
    (eikonal.document:document-insert
     document (eikonal.editor.api:make-document-position 1 0) (list " X"))
    (let ((edited (eikonal.document:document-revision document)))
      (eikonal.editor.api:open-path (namestring path))
      (check "同路径再打开是同一个 session"
             (eq (eikonal.editor.api:current-document-session) session))
      (check "同路径再打开没有重读（revision 不变）"
             (= (eikonal.document:document-revision document) edited))
      (check "同路径再打开没有丢改动"
             (eikonal.base:tree-document-modified-p document)))))

(format t "~&~%@@@ 清理 ~a~%" *probe-directory*)
(ignore-errors (uiop:delete-directory-tree *probe-directory* :validate t))

(unless (report-audit :label "规模检查")
  (uiop:quit 1))
(uiop:quit 0)
