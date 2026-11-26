;;; 审计：EL1 P2 —— 20MB 页编辑→undo→保存→重开节点等价。
;;;
;;;   sbcl --non-interactive --load check-eikon-p2-roundtrip.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.eikon.generic"))

(defparameter *dir* (merge-pathnames "_eikon-p2-roundtrip/" (uiop:getcwd)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defparameter *page* (merge-pathnames "twenty.eikon" *dir*))
(defparameter *copy* (merge-pathnames "copy.eikon" *dir*))

(let ((document
        (eikonal.eikon:make-eikon-document
         :nodes (loop repeat 20000
                      collect (eikonal.editor.api:make-block
                               :paragraph
                               (list (eikonal.editor.api:make-text-run
                                      (make-string 1000 :initial-element #\x)))))
         :path *page*)))
  (eikonal.eikon:eikon-document-save document *page*))

(let* ((start (get-internal-real-time))
       (document (eikonal.file-io:tree-document-load *page*))
       (load-ms (/ (* 1000.0 (- (get-internal-real-time) start))
                   internal-time-units-per-second))
       (before (eikonal.document:document-plain-text document))
       (nodes-before (eikonal.document:document-node-count document)))
  (check "20MB 页载入" (= 20000 nodes-before)
         (format nil "~d 节点 ~,1fms" nodes-before load-ms))
  ;; 先排一次，第二次 layout 才能复用未改段落的几何。
  (eikonal.typesetting:typeset-document
   document (eikonal.typesetting:make-fixed-metrics) :width 800)
  ;; 改一段（整块替换，仍是 1KB）。
  (let ((start (get-internal-real-time)))
    (eikonal.document:document-replace
     document
     (eikonal.document:make-document-range
      (eikonal.document:make-document-position 10000 0)
      (eikonal.document:make-document-position 10001 0))
     (list (eikonal.editor.api:make-block
            :paragraph
            (list (eikonal.editor.api:make-text-run
                   (make-string 1000 :initial-element #\y))))))
    (let ((layout (eikonal.typesetting:typeset-document
                   document (eikonal.typesetting:make-fixed-metrics)
                   :width 800))
          (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                      internal-time-units-per-second)))
      (declare (ignore layout))
      (check "20MB 改一段后重排 <500ms" (< elapsed 500.0)
             (format nil "~,1fms" elapsed))))
  (check "改一段后 modified-p" (eikonal.base:tree-document-modified-p document))
  (check "undo 成功" (eikonal.document:document-undo document))
  (check "undo 后文本恢复"
         (string= before (eikonal.document:document-plain-text document)))
  (let ((start (get-internal-real-time)))
    (eikonal.typesetting:typeset-document
     document (eikonal.typesetting:make-fixed-metrics) :width 800)
    (check "undo 后重排 <500ms"
           (< (/ (* 1000.0 (- (get-internal-real-time) start))
                 internal-time-units-per-second)
              500.0)))
  (check "undo 后 modified-p 恢复 NIL"
         (not (eikonal.base:tree-document-modified-p document)))
  (let ((start (get-internal-real-time)))
    (eikonal.eikon:eikon-document-save document *copy*)
    (check "20MB 保存 <3s"
           (< (/ (* 1000.0 (- (get-internal-real-time) start))
                 internal-time-units-per-second)
              3000.0)))
  ;; autosave 20MB：快照写/读回长度一致。
  (let* ((autosave-dir (merge-pathnames "autosave/" *dir*))
         (old (uiop:getenv "EIKONAL_AUTOSAVE_DIR")))
    (ensure-directories-exist autosave-dir)
    (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR") (namestring autosave-dir))
    (unwind-protect
         (let* ((text (eikonal.document:document-plain-text document))
                (start (get-internal-real-time)))
           (eikonal.editor.base::autosave-write-snapshot text :text *page* 1)
           (let* ((file (eikonal.editor.base::autosave-file-for-path *page*))
                  (entry (eikonal.editor.base::autosave-read-file file))
                  (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                              internal-time-units-per-second)))
             (check "20MB autosave 快照写/读长度一致"
                    (= (length (getf entry :text)) (length text)))
             (check "20MB autosave <3s" (< elapsed 3000.0)
                    (format nil "~,1fms" elapsed))))
      (setf (uiop:getenv "EIKONAL_AUTOSAVE_DIR") (or old ""))))
  (let* ((start (get-internal-real-time))
         (reopened (eikonal.file-io:tree-document-load *copy*))
         (elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                     internal-time-units-per-second)))
    (check "保存后重开节点等价"
           (= nodes-before (eikonal.document:document-node-count reopened)))
    (check "保存后重开文本等价"
           (string= before (eikonal.document:document-plain-text reopened)))
    (check "20MB 重开 <5s" (< elapsed 5000.0)
           (format nil "~,1fms" elapsed))))

(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(unless (report-audit :label "P2 round-trip")
  (uiop:quit 1))
