;;; DOCUMENT-YANK --- insert a kill-ring fragment into a document session.
;;;
;;; Split out of DOCUMENT-EDITOR.LISP to keep it under the file-size ratchet.
(cl:in-package #:eikonal.editor.base)

(defun yank-fragment-into-session (session fragment &key position)
  "Insert FRAGMENT at POSITION (default: session caret), preserving node objects
and text attributes.  Falls back to the plain-text projection when the document
rejects the fragment's node shapes (e.g. a block fragment into a text run).
Returns T when the full node sequence went in."
  (let* ((position (or position
                       (eikonal.base:view-state-caret
                        (eikonal.base:session-view-state session))))
         (range (eikonal.document:make-document-range position position))
         (nodes (eikonal.document:document-fragment-nodes fragment))
         (text (eikonal.document:document-fragment-plain-text fragment)))
    (if (eq (eikonal.base:session-backend session) :buffer)
        ;; Buffer backend：节点走 SESSION-EDIT（事务盖 session 的章，C-_ 才认），
        ;; 片段注解再按 fragment 的行列投影成 decoration。
        (handler-case
            (let ((buffer (eikonal.base:session-document session)))
              (multiple-value-bind (line column)
                  (eikonal.base:document-position-line-column buffer position)
                (eikonal.base:session-edit session :insert-nodes
                                           :range range :nodes nodes)
                (dolist (annotation
                         (eikonal.document:document-fragment-annotations fragment))
                  (multiple-value-bind (start-line start-column)
                      (eikonal.base::fragment-position-buffer-location
                       fragment (eikonal.document:annotation-start annotation)
                       line column)
                    (multiple-value-bind (end-line end-column)
                        (eikonal.base::fragment-position-buffer-location
                         fragment (eikonal.document:annotation-end annotation)
                         line column)
                      (when (or (< start-line end-line)
                                (and (= start-line end-line)
                                     (< start-column end-column)))
                        (eikonal.base:add-decoration
                         buffer start-line start-column end-line end-column
                         (eikonal.base::fragment-annotation-attributes
                          fragment annotation))))))
                t))
          (error ()
            (eikonal.base:session-edit session :insert-text
                                       :range range :nodes text)
            nil))
        (handler-case
            (let* ((document (eikonal.base:session-document session))
                   (start-index (eikonal.document:document-position-index
                                 position)))
              (eikonal.base:session-edit session :insert-nodes
                                         :range range :nodes nodes)
              (dolist (annotation
                       (eikonal.document:document-fragment-annotations fragment))
                (let ((start (eikonal.document:annotation-start annotation))
                      (end (eikonal.document:annotation-end annotation)))
                  (when (and start end)
                    (eikonal.document:document-add-annotation
                     document
                     (eikonal.document:make-annotation
                      (eikonal.document:make-document-position
                       (+ start-index
                          (eikonal.document:document-position-index start))
                       (eikonal.document:document-position-offset start))
                      (eikonal.document:make-document-position
                       (+ start-index
                          (eikonal.document:document-position-index end))
                       (eikonal.document:document-position-offset end))
                      (eikonal.document:annotation-attributes annotation))))))
              t)
          (error ()
            (eikonal.base:session-edit session :insert-text
                                       :range range :nodes text)
            nil)))))

