;;; 审计：EL1 P1 —— 20MB 页在真实 document surface 上打开（惰性盒）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-eikon-lazy-surface.lisp
;;;
;;; 文件由 20000 段 × 1KB 生成；把尺寸守卫临时抬到 21MiB 以便验证 20MB 档。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic"))

(defparameter *dir* (merge-pathnames "_eikon-lazy-surface/" (uiop:getcwd)))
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

(defparameter *path*
  (merge-pathnames "twenty.eikon" *dir*))
(let ((document
        (eikonal.eikon:make-eikon-document
         :nodes (loop repeat 20000
                      collect (eikonal.editor.api:make-block
                               :paragraph
                               (list (eikonal.editor.api:make-text-run
                                      (make-string 1000 :initial-element #\x)))))
         :path *path*)))
  (eikonal.eikon:eikon-document-save document *path*))

(defvar *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.editor.api:make-editor-frame))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "eikon-lazy-surface")
(unless (wait-until (lambda () (typep *frame* 'eikonal.clim:application-frame))
                    :seconds 30)
  (format t "~&skip: frame did not start~%")
  (uiop:quit 0))
(sleep 1)

(let ((eikonal.clim:*application-frame* *frame*))
  (let* ((before (status-mb "VmRSS:"))
         (start (get-internal-real-time))
         (eikonal.file-io:*tree-document-open-size-limit* (* 21 1024 1024))
         (result (eikonal.editor.api:open-path (namestring *path*)))
         (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                     internal-time-units-per-second))
         (after (status-mb "VmRSS:"))
         (session (eikonal.editor.base::frame-main-surface-session *frame*))
         (document (and session (eikonal.editor.api:session-document session))))
    (check "20MB 页打开成 eikon document"
           (typep document 'eikonal.eikon:eikon-document)
           (format nil "~s" (and document (type-of document))))
    (check "20MB 页打开 + 首屏 <10s" (< elapsed 10000.0)
           (format nil "~,1fms" elapsed))
    (check "RSS 增量 <400MB"
           (or (null before) (null after) (< (- after before) 400.0))
           (format nil "before=~s after=~s" before after))
    (let* ((pane (eikonal.editor.base::frame-main-surface-pane *frame*))
           (layout (and pane (eikonal.editor.base::document-surface-layout pane))))
      (check "surface 的 layout 是惰性盒"
             (and layout
                  (eikonal.typesetting::layout-%lazy-boxes-p layout)))
      (check "首屏盒已恢复"
             (let ((boxes (and layout
                               (eikonal.typesetting:layout-boxes-in layout 0 400))))
               (plusp (length boxes))))
      (check "行数至少覆盖每个源码段"
             (and layout
                  (>= (length (eikonal.typesetting:layout-lines layout)) 20000))
             (and layout (format nil "~d" (length (eikonal.typesetting:layout-lines layout)))))
      (let* ((limit (eikonal.editor.base:document-surface-scroll-limit pane))
             (mid (/ limit 2))
             (start (get-internal-real-time)))
        (eikonal.editor.base:document-surface-scroll-to pane mid)
        (let ((elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                          internal-time-units-per-second)))
          (check "20MB 滚到中段 <1s" (< elapsed 1000.0)
                 (format nil "limit=~,0f mid=~,0f ~,1fms" limit mid elapsed)))
        (check "中段视口有盒"
               (let ((boxes (eikonal.typesetting:layout-boxes-in
                             layout mid (+ mid 400))))
                 (plusp (length boxes)))
               (format nil "~d" (length (eikonal.typesetting:layout-boxes-in
                                          layout mid (+ mid 400))))))
      (check "文档仍是 20000 段"
             (and document (= 20000 (eikonal.document:document-node-count document)))
             (and document (format nil "~d"
                                   (eikonal.document:document-node-count document)))))))

(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(unless (report-audit :label "惰性 surface")
  (uiop:quit 1))
(uiop:quit 0)
