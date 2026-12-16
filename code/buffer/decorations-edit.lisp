;;; Text-buffer (line, column) mapping used to remap annotations/decorations
;;; after a text edit.  The endpoint rule is shared with document-level
;;; annotation mapping through DOC:INSERTION-ENDPOINT-ADVANCES-P; this file only
;;; translates that rule to/from line/column coordinates.
(cl:in-package #:eikonal.buffer)

(defun map-position-after-string-insertion (line column insertion-line
                                            insertion-column text
                                            &key (advance t))
  "Where (LINE, COLUMN) ends up when TEXT is inserted at INSERTION-LINE/COLUMN.

This is the (line, column) projection of the annotation endpoint rule:
an endpoint before the insertion point does not move; an endpoint at or after it
moves past the inserted text.  With ADVANCE NIL an endpoint exactly at the
insertion point stays before the text instead.  The actual decision is
DOC:INSERTION-ENDPOINT-ADVANCES-P; multi-line text also moves later lines down."
  (let ((newlines (count #\Newline text)))
    (cond ((< line insertion-line) (values line column))
          ((> line insertion-line) (values (+ line newlines) column))
          ((not (doc:insertion-endpoint-advances-p
                 column insertion-column advance))
           (values line column))
          (t (let* ((last-newline (position #\Newline text :from-end t))
                    (tail-length  (if last-newline
                                      (- (length text) (1+ last-newline))
                                      (length text))))
               (cond
                 ((zerop newlines)
                  (values line (+ column (length text))))
                 (t
                  (values (+ line newlines)
                          (+ tail-length (- column insertion-column))))))))))

(defun map-position-after-region-deletion (line column
                                           start-line start-column
                                           end-line end-column)
  "Where (LINE, COLUMN) ends up when the region START..END is deleted.

Endpoints inside the deleted region collapse onto its start; endpoints after it
move back by the size of the region.  This is the inverse of the string
insertion mapping above."
  (cond ((or (< line start-line)
             (and (= line start-line) (<= column start-column)))
         (values line column))
        ((or (> line end-line)
             (and (= line end-line) (>= column end-column)))
         (if (= line end-line)
             (values start-line (+ start-column (- column end-column)))
             (values (- line (- end-line start-line)) column)))
        (t (values start-line start-column))))
