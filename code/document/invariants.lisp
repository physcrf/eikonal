;;; Document invariants and a short fuzz probe (DI1).
;;;
;;; This is not a gate: `check-document-invariants` only runs when
;;; `*eikonal-strict*` is true, and `run-document-fuzz` is a REPL probe.  The
;;; point is to make silent document corruption visible at the command boundary
;;; instead of days later in a layout or save path.
(cl:in-package #:eikonal.document)

(defparameter *eikonal-strict* nil
  "When true, document edits are followed by CHECK-DOCUMENT-INVARIANTS.

Off by default: the checks walk the whole document, which is fine for a
strict/debug session and wrong for every keystroke.  DI1 deliberately does not
add a gate or CI check; turn this on around a suspicious edit instead.")

(define-condition document-invariant-error (document-error eikonal.conditions:eikonal-bug)
  ((check :initarg :check :reader document-invariant-error-check)
   (detail :initarg :detail :initform nil :reader document-invariant-error-detail))
  (:report (lambda (condition stream)
             (format stream "document 不变量失败（~a）~@[：~a~]"
                     (document-invariant-error-check condition)
                     (document-invariant-error-detail condition))))
  (:documentation "A violation found by CHECK-DOCUMENT-INVARIANTS."))

(defun %invariant-fail (document check &optional detail)
  (error 'document-invariant-error :document document :check check :detail detail))

(defun check-document-invariants (document &key range)
  "Check DOCUMENT's core invariants; signal DOCUMENT-INVARIANT-ERROR on failure.

RANGE, when given, is accepted for callers that know the touched span; the
check still walks the whole document because a bad annotation or node can be
outside the edited span.  Answers T on success.

Checks:
  * every node index is valid and positions are gaps inside the document;
  * annotations are non-empty, ordered spans with legal endpoints;
  * document revision is a non-negative integer;
  * for text documents, the line index round-trips a sample of positions and the
    line texts concatenate to the plain text."
  (declare (ignore range))
  (let ((count (document-node-count document)))
    (unless (and (integerp count) (not (minusp count)))
      (%invariant-fail document "node-count" count))
    ;; Any keyword node-kind is legal: PROTOCOL.LISP lets an extension package
    ;; answer its own kind, and NODE's default is :NODE.  Only shape rules that
    ;; every node shares belong here.  Walk nested children too; a block's text
    ;; runs live below the root sequence.
    (labels ((walk (nodes prefix)
               (loop for index from 0
                     for node in nodes
                     do (unless node
                          (%invariant-fail document "node-nil"
                                           (append prefix (list index))))
                        (unless (keywordp (node-kind node))
                          (%invariant-fail document "node-kind"
                                           (list (append prefix (list index))
                                                 (node-kind node))))
                        (when (and (typep node 'text-run)
                                   (zerop (length (node-text node))))
                          (%invariant-fail document "empty-text-run"
                                           (append prefix (list index))))
                        (walk (node-children node)
                              (append prefix (list index))))))
      (walk (document-nodes document) nil))
    ;; Positions at every node boundary and at the end.
    (loop for index from 0 to count
          do (unless (document-position-valid-p
                      document (make-document-position index 0))
               (%invariant-fail document "position-node-boundary" index)))
    ;; Sample inside text runs: first/last character offsets.
    (loop for index below count
          for node = (document-node-at document index)
          when (and (typep node 'text-run) (plusp (length (node-text node))))
            do (let ((length (length (node-text node))))
                 (unless (and (document-position-valid-p
                               document (make-document-position index 0))
                              (document-position-valid-p
                               document (make-document-position index length)))
                   (%invariant-fail document "position-text-offset" index)))))
  (dolist (annotation (document-annotations document))
    (let ((start (annotation-start annotation))
          (end (annotation-end annotation)))
      (unless (and start end
                   ;; DOCUMENT-POSITION-VALID-P is the single path-aware gap
                   ;; validator; annotation endpoints may sit at any depth.
                   (document-position-valid-p document start)
                   (document-position-valid-p document end))
        (%invariant-fail document "annotation-position" annotation))
      (unless (position< start end)
        (%invariant-fail document "annotation-empty-or-reversed" annotation))))
  (let ((revision (document-revision document)))
    (unless (and (integerp revision) (not (minusp revision)))
      (%invariant-fail document "revision" revision)))
  ;; The line index belongs to TEXT-DOCUMENT in EIKONAL.BASE; the strict
  ;; command-boundary hook there runs CHECK-DOCUMENT-LINE-INDEX after this check.
  t)

(defun %random-text (length)
  (with-output-to-string (out)
    (loop repeat length
          do (write-char (code-char (+ 97 (random 26))) out))))

(defun %random-position (document)
  "A random legal gap in DOCUMENT, including inside a text run."
  (let* ((count (document-node-count document))
         (index (random (1+ count))))
    (if (= index count)
        (make-document-position index 0)
        (let ((node (document-node-at document index)))
          (make-document-position
           index
           (if (eq (node-kind node) :text)
               (random (1+ (length (node-text node))))
               0))))))

(defun %random-range (document)
  (let ((a (%random-position document))
        (b (%random-position document)))
    (if (position< a b)
        (make-document-range a b)
        (make-document-range b a))))

(defun run-document-fuzz (&key (seconds 5) operations (document nil) (seed 20261124)
                               check)
  "Run random edits on a document for SECONDS (or OPERATIONS times) and check
invariants after every step.  Answers a plist with the counts.

The document defaults to a small TEXT-DOCUMENT.  This is the REPL probe DI1
asks for; it is not a gate.  On a violation the DOCUMENT-INVARIANT-ERROR carries
the check name and detail, and the caller can inspect the document it passed."
  (let ((document (or document (make-text-document "seed text")))
        ;; SEED 以前只进签名、没进随机状态：同一个 seed 并不能复现同一串操作。
        (*random-state* (if (integerp seed)
                            (sb-ext:seed-random-state seed)
                            seed)))
    (let ((start (get-internal-real-time))
          (done 0)
          (last-revision (document-revision document))
          (stop nil))
      (loop until stop
            do (let ((operation (random 6)))
                 (case operation
                   (0 (document-insert document (%random-position document)
                                       (list (make-text-run (%random-text (1+ (random 8)))))))
                   (1 (let ((range (%random-range document)))
                        (unless (range-empty-p range)
                          (document-delete document range))))
                   (2 (let ((range (%random-range document)))
                        (document-replace document range
                                          (list (make-text-run (%random-text (1+ (random 8))))))))
                   (3 (document-undo document))
                   (4 (document-redo document))
                   (5 (let ((range (%random-range document)))
                        (unless (range-empty-p range)
                          (document-add-annotation
                           document
                           (make-annotation
                            (document-range-start range)
                            (document-range-end range)
                            (list :fuzz t)))))))
                 (incf done)
                 (check-document-invariants document)
                 (when check (funcall check document))
                 (let ((revision (document-revision document)))
                   (when (< revision last-revision)
                     (%invariant-fail document "revision-went-backwards"
                                      (list revision last-revision)))
                   (setf last-revision revision))
                 (when (and operations (>= done operations))
                   (setf stop t))
                 (when (and seconds (>= (/ (float (- (get-internal-real-time) start) 1.0)
                                            internal-time-units-per-second)
                                        seconds))
                   (setf stop t))))
      (list :operations done
            :seconds (/ (float (- (get-internal-real-time) start) 1.0)
                        internal-time-units-per-second)
            :revision (document-revision document)
            :nodes (document-node-count document)
            :annotations (length (document-annotations document))))))
