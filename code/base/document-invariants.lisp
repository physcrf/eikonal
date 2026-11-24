;;; DI1：严格模式下的 document 检查入口（行索引部分）。
;;;
;;; 节点/注解/position 的结构检查在 EIKONAL.DOCUMENT:CHECK-DOCUMENT-INVARIANTS；
;;; 行索引只存在于 TEXT-DOCUMENT（eikonal.base），所以这一半留在 base。
;;; 只有 `*EIKONAL-STRICT*` 为真时命令边界才调它，不是门禁。
(cl:in-package #:eikonal.base)

(define-condition document-line-invariant-error (eikonal.error)
  ((check :initarg :check :reader document-line-invariant-error-check)
   (detail :initarg :detail :initform nil
           :reader document-line-invariant-error-detail))
  (:report (lambda (condition stream)
             (format stream "document 行索引不变量失败（~a）~@[：~a~]"
                     (document-line-invariant-error-check condition)
                     (document-line-invariant-error-detail condition)))))

(defun %line-invariant-fail (check &optional detail)
  (error 'document-line-invariant-error :check check :detail detail))

(defun check-document-line-index (document)
  "Check TEXT-DOCUMENT's line index against its nodes; answers T.

Non-text documents have no line index and answer T.  For text documents:
  * line count equals newline count + 1;
  * every line's text is a string;
  * (line, 0) round-trips through TEXT-DOCUMENT-POSITION and
    TEXT-DOCUMENT-LINE-COLUMN;
  * line texts joined with newlines equal DOCUMENT-PLAIN-TEXT when the document
    has no inline objects (objects have their own projection)."
  (unless (typep document 'text-document)
    (return-from check-document-line-index t))
  (let* ((line-count (text-document-line-count document))
         (plain (eikonal.document:document-plain-text document))
         (expected (1+ (loop for character across plain
                             count (char= character #\Newline)))))
    (unless (= line-count expected)
      (%line-invariant-fail "line-count" (list line-count expected)))
    (loop for line below line-count
          do (let ((text (text-document-line-text document line)))
               (unless (stringp text)
                 (%line-invariant-fail "line-text" line))
               (let ((position (text-document-position document line 0)))
                 (multiple-value-bind (round-line round-column)
                     (text-document-line-column document position)
                   (unless (and (= round-line line) (zerop round-column))
                     (%line-invariant-fail
                      "line-roundtrip" (list line round-line round-column)))))))
    (unless (text-document-has-objects-p document)
      (let ((joined (with-output-to-string (out)
                      (loop for line below line-count
                            do (write-string (text-document-line-text document line)
                                             out)
                               (unless (= line (1- line-count))
                                 (write-char #\Newline out))))))
        (unless (string= joined plain)
          (%line-invariant-fail "line-text-concat"
                                (list (length joined) (length plain))))))
    t))

(defun check-document-invariants-strict (document &key range)
  "Run both halves of the DI1 invariant check; signal on the first failure.

Called by SESSION-EDIT only when `*EIKONAL-STRICT*` is true.  RANGE is passed to
the document-layer structural check for diagnostics."
  (eikonal.document:check-document-invariants document :range range)
  (check-document-line-index document)
  t)
