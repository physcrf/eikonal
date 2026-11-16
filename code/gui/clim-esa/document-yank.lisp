;;; DOCUMENT-YANK --- insert a kill-ring fragment into a document session.
;;;
;;; Split out of DOCUMENT-EDITOR.LISP to keep it under the file-size ratchet.
(cl:in-package #:eikonal.editor.base)

(defun %yank-annotate-buffer (buffer fragment line column)
  "把 FRAGMENT 的注解按插入点（LINE / COLUMN）投影成 BUFFER 的 decoration。

失败只记一行：注解丢了，正文还在；不能为了它把整次粘贴判成失败。
"
  (with-noted-errors ("yank-fragment-into-session:annotations")
    (dolist (annotation (eikonal.document:document-fragment-annotations fragment))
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
              fragment annotation))))))))

(defun %yank-annotate-tree (document fragment start-index)
  "把 FRAGMENT 的注解平移到 START-INDEX 之后的 tree document 上。"
  (with-noted-errors ("yank-fragment-into-session:annotations")
    (dolist (annotation (eikonal.document:document-fragment-annotations fragment))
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
            (eikonal.document:annotation-attributes annotation))))))))

(defun yank-fragment-into-session (session fragment &key position)
  "Insert FRAGMENT at POSITION (default: session caret), preserving node objects
and text attributes.  Falls back to the plain-text projection when the document
rejects the fragment's node shapes (e.g. a block fragment into a text run).
Returns T when the full node sequence went in.

**兜底只包住「插入」这一步，注解是插入之后的附加步骤**：以前 handler-case 把两者
一起包住，插入已提交、注解投影报错时 fallback 会再把纯文本插一遍，正文就重了
（2026-11-16 审查）。注解失败现在只记一行，不回滚也不重插。"
  (let* ((position (or position
                       (eikonal.base:view-state-caret
                        (eikonal.base:session-view-state session))))
         (range (eikonal.document:make-document-range position position))
         (nodes (eikonal.document:document-fragment-nodes fragment))
         (text (eikonal.document:document-fragment-plain-text fragment))
         (inserted
           (handler-case
               (progn
                 (eikonal.base:session-edit session :insert-nodes
                                            :range range :nodes nodes)
                 t)
             (error ()
               (eikonal.base:session-edit session :insert-text
                                          :range range :nodes text)
               nil))))
    (when inserted
      ;; Buffer backend：注解按 fragment 的行列投影成 decoration（事务已由 SESSION-EDIT
      ;; 提交，C-_ 认那一条）；tree backend：注解平移到插入点之后。
      (if (eq (eikonal.base:session-backend session) :buffer)
          (let ((buffer (eikonal.base:session-document session)))
            ;; 行列只在投影注解时要用；取不到就只保留正文，不把整次粘贴判成失败。
            (multiple-value-bind (line column)
                (with-noted-errors ("yank-fragment-into-session:line-column")
                  (eikonal.base:document-position-line-column buffer position))
              (when line
                (%yank-annotate-buffer buffer fragment line column))))
          (%yank-annotate-tree (eikonal.base:session-document session)
                               fragment
                               (eikonal.document:document-position-index
                                position))))
    inserted))
