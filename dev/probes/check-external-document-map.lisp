;;; check-external-document-map.lisp --- FM1.5：绕过 session 的外部提交也映射 caret。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-external-document-map.lisp
;;;
;;; 两个 session 共享 text-document；直接把文档清空（不开 session-edit），
;;; document-transaction-commit :after 应把休眠 session 的越界 caret 主动 clamp。

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(let* ((document (eikonal.base:make-text-document-from-string "abc"))
       (owner (eikonal.base:make-document-session document :backend :tree))
       (dormant (eikonal.base:make-document-session document :backend :tree))
       (dormant-state (eikonal.base:session-view-state dormant)))
  (eikonal.base:session-set-caret
   dormant (eikonal.document:make-document-position 0 3))
  (check "休眠 session 的 caret 起初在末尾"
         (not (null (eikonal.base:view-state-caret dormant-state))))
  (eikonal.document:with-document-transaction (document)
    (eikonal.document:document-replace
     document
     (eikonal.document:make-document-range
      (eikonal.document:make-document-position 0 0)
      (eikonal.document::document-end-position document))
     '()))
  (let ((caret (eikonal.base:view-state-caret dormant-state)))
    (check "外部提交后休眠 caret 被主动 clamp 到 0:0"
           (and (zerop (eikonal.document:document-position-index caret))
                (zerop (eikonal.document:document-position-offset caret)))
           (format nil "caret=~s text=~s" caret
                   (eikonal.document:document-plain-text document)))))

(format t "~&@@@ EXTERNAL-DOCUMENT-MAP：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ EXTERNAL-DOCUMENT-MAP-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ EXTERNAL-DOCUMENT-MAP-FAILED~%") (uiop:quit 1)))
