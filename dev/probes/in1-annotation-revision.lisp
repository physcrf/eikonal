;;; IN1.1 探针：只改注解时，commit / undo / redo 的 revision 语义一致。
;;;
;;;   sbcl --non-interactive --load dev/probes/in1-annotation-revision.lisp
;;;
;;; 规则由 DOCUMENT-ANNOTATION-CHANGE-BUMPS-REVISION-P 回答，而不是调用方按后端猜：
;;; 内容型注解（simple-document / tree）算内容改版；视图型注解（text-buffer 的
;;; decorations）只通知不前进 revision。三个历史动作必须给同一个答案。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.buffer-storage" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))
(defun revision (document) (eikonal.document:document-revision document))

(defun add-probe-annotation (document)
  (eikonal.document:document-add-annotation
   document
   (eikonal.document:make-annotation
    (eikonal.document:make-document-position 0 0)
    (eikonal.document:make-document-position 0 2)
    (list :probe t))))

;;; --- 内容型注解：simple-document 三个动作都前进 revision --------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "abc"))))
       (notifications 0))
  (eikonal.document:document-add-change-listener
   document (lambda (ignored) (declare (ignore ignored)) (incf notifications)))
  (check "simple-document 的谓词是 T"
         (eikonal.document:document-annotation-change-bumps-revision-p document))
  (let ((before (revision document)))
    (add-probe-annotation document)
    (check "加注解前进 revision"
           (= (1+ before) (revision document)))
    (eikonal.document:document-undo document)
    (check "undo 注解也前进 revision"
           (= (+ 2 before) (revision document)))
    (eikonal.document:document-redo document)
    (check "redo 注解也前进 revision"
           (= (+ 3 before) (revision document))))
  (check "三个动作都通知了监听者" (>= notifications 3)))

;;; --- 视图型注解：text-buffer 三个动作都不前进 revision -----------------------

(let ((buffer (eikonal.buffer:make-empty-text-buffer)))
  (eikonal.document:document-insert
   buffer (eikonal.document:make-document-position 0 0)
   (list (eikonal.document:make-text-run "abc")))
  (check "text-buffer 的谓词是 NIL"
         (not (eikonal.document:document-annotation-change-bumps-revision-p buffer)))
  (let ((notifications 0))
    (eikonal.document:document-add-change-listener
     buffer (lambda (ignored) (declare (ignore ignored)) (incf notifications)))
    (let ((before (revision buffer)))
      (add-probe-annotation buffer)
      (check "加 decoration 不前进 revision"
             (= before (revision buffer)))
      (check "加 decoration 仍通知监听者"
             (= 1 notifications))
      (eikonal.document:document-undo buffer)
      (check "undo decoration 不前进 revision"
             (= before (revision buffer)))
      (eikonal.document:document-redo buffer)
      (check "redo decoration 不前进 revision"
             (= before (revision buffer))))
    ;; 内容编辑仍然前进 revision（谓词只影响 annotation-only 事务）。
    (eikonal.document:document-insert
     buffer (eikonal.document:document-end-position buffer)
     (list (eikonal.document:make-text-run "d")))
    (check "text-buffer 的内容编辑仍前进 revision"
           (> (revision buffer) 1))))

;;; --- text-buffer 视图装饰的缓存信号 -----------------------------------------
;;; 直接 document-add-annotation 走视图态修正时 revision 不动；装饰写入口
;;; add-decoration 还必须推进 decoration-change serial，让视图缓存失效。
(let* ((buffer (eikonal.buffer:make-empty-text-buffer)))
  (eikonal.document:document-insert
   buffer (eikonal.document:make-document-position 0 0)
   (list (eikonal.document:make-text-run "abc")))
  (let ((seen (eikonal.buffer:decoration-change-serial buffer)))
    (eikonal.buffer:add-decoration
     buffer 0 0 0 2 (list :probe :view))
    (multiple-value-bind (line serial)
        (eikonal.buffer:consume-decoration-change buffer seen)
      (declare (ignore line))
      (check "text-buffer add-decoration 推进缓存 serial"
             (not (eql seen serial))
             (format nil "~d -> ~s" seen serial)))))

(format t "~&@@@ IN1 注解 revision：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
