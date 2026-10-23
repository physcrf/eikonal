;;; transform-table command table: case changes, transposition, and the
;;; raise/splice/split/join/absorb/eject expression structure edits, plus
;;; align-cursors and extract-as-function.
(cl:in-package #:eikonal.editor.base)

(eikonal.clim:define-command-table transform-table)

(defmacro define-transform-command (name (&rest extra-parameters) &body body)
  `(define-buffer-command (,name transform-table) ,extra-parameters
     ,@body))

;;; Changing case

(defun capitalize-text (text)
  "Emacs CAPITALIZE: the first letter after whitespace is upcased, the rest of
that word downcased, non-letters unchanged."
  (with-output-to-string (out)
    (let ((state :whitespace))
      (labels ((process (character)
                 (case state
                   (:whitespace
                    (cond ((or (lower-case-p character) (upper-case-p character))
                           (setf state :prefix)
                           (process character))
                          (t (write-char character out))))
                   (:prefix
                    (cond ((or (lower-case-p character) (upper-case-p character))
                           (setf state :suffix)
                           (write-char (char-upcase character) out))
                          (t (write-char character out))))
                   (:suffix
                    (cond ((or (lower-case-p character) (upper-case-p character))
                           (write-char (char-downcase character) out))
                          (t (setf state :whitespace)
                             (process character)))))))
        (loop for character across text do (process character))))))

(defun case-transform-text (text case)
  (ecase case
    (:down (string-downcase text))
    (:up (string-upcase text))
    (:capital (capitalize-text text))))

(defun change-case-document (buffer unit direction case)
  "Case change through the document write path: take the unit's range, turn the
transformed text into text-run nodes, put it back with DOCUMENT-REPLACE.

Falls back to EDIT:CHANGE-CASE when the range holds an inline object or the
transform changes the character count (Unicode ß -> SS): the node/column
coordinates assume the length is unchanged.  Expression units keep the old path.
"
  (let ((range (deletion-range buffer unit direction)))
    (when range
      (destructuring-bind (start-line start-column end-line end-column) range
        (let* ((fragment (base:buffer-fragment buffer
                                               start-line start-column
                                               end-line end-column))
               (object-p (some (lambda (node)
                                 (eq (eikonal.document:node-kind node)
                                     :inline-object))
                               (eikonal.document:document-fragment-nodes fragment)))
               (text (eikonal.document:document-fragment-plain-text fragment))
               (new (and (not object-p) (case-transform-text text case))))
          (if (or object-p (/= (length new) (length text)))
              (edit:perform buffer 'edit:change-case unit direction case)
              (progn
                ;; A case change keeps the character count and newlines, so every
                ;; decoration coordinate is still valid; but DOCUMENT-REPLACE
                ;; deletes the whole range first and would clip spans crossing it.
                ;; Keep a copy and put it back unchanged.  (The list is fresh; the
                ;; decoration structs are not mutated by the mapping functions.)
                (let ((decorations (and (typep buffer 'base:decorated-buffer-mixin)
                                        (copy-list (base:buffer-decorations buffer)))))
                  (multiple-value-bind (nodes lines)
                      (%string-document-nodes new)
                    (declare (ignore lines))
                    (eikonal.document:document-replace
                     buffer
                     (eikonal.document:make-document-range
                      (base:buffer-document-position buffer start-line start-column)
                      (base:buffer-document-position buffer end-line end-column))
                     nodes))
                  (when decorations
                    (setf (base:buffer-decorations buffer) decorations)))
                ;; Case changes do not move lines/columns; put point at the far
                ;; end of the range (the old command's behaviour).
                (edit:move-cursor-to-line
                 (edit:point buffer)
                 (if (eq direction :forward) end-line start-line)
                 (if (eq direction :forward) end-column start-column)))))))))

(define-transform-command com-change-case
    (&key (unit      'unit)
          (direction 'direction)
          (case      '(member :down :up :capital)))
  (if (typep unit 'edit.exp:expression)
      (edit:perform buffer 'edit:change-case unit direction case)
      (change-case-document buffer unit direction case)))
(define-command-specializations (transform-table com-change-case)
  ;; Buffer structure units
  (com-downcase-item-forward         (:unit edit:item           :direction :forward  :case :down))
  (com-downcase-item-backward        (:unit edit:item           :direction :backward :case :down))
  (com-upcase-item-forward           (:unit edit:item           :direction :forward  :case :up))
  (com-upcase-item-backward          (:unit edit:item           :direction :backward :case :up))
  (com-capitalize-item-forward       (:unit edit:item           :direction :forward  :case :capital))
  (com-capitalize-item-backward      (:unit edit:item           :direction :backward :case :capital))
  ;; Prose units
  (com-downcase-word-forward         (:unit edit:word           :direction :forward  :case :down)    (#\l :meta))
  (com-downcase-word-backward        (:unit edit:word           :direction :backward :case :down))
  (com-upcase-word-forward           (:unit edit:word           :direction :forward  :case :up)      (#\u :meta))
  (com-upcase-word-backward          (:unit edit:word           :direction :backward :case :up))
  (com-capitalize-word-forward       (:unit edit:word           :direction :forward  :case :capital) (#\c :meta))
  (com-capitalize-word-backward      (:unit edit:word           :direction :backward :case :capital))

  (com-downcase-paragraph-forward    (:unit edit:paragraph      :direction :forward  :case :down))
  (com-upcase-paragraph-forward      (:unit edit:paragraph      :direction :forward  :case :up))
  (com-capitalize-paragraph-forward  (:unit edit:paragraph      :direction :forward  :case :capital))
  ;; Expression
  (com-downcase-expression-forward   (:unit edit.exp:expression :direction :forward  :case :down))
  (com-upcase-expression-forward     (:unit edit.exp:expression :direction :forward  :case :up))
  (com-capitalize-expression-forward (:unit edit.exp:expression :direction :forward  :case :capital)))

;;; Transposing

(define-transform-command com-transpose (&key (unit      'unit)
                                              (direction 'direction))
  (edit:perform buffer 'edit:transpose unit direction))
(define-command-specializations (transform-table com-transpose)
  ;; Prose units
  (com-transpose-items (:unit edit:item :direction :forward) (#\t :control))
  (com-transpose-words (:unit edit:word :direction :forward) (#\t :meta))
  (com-transpose-lines (:unit edit:line :direction :forward))
  ;; Expression
  (com-transpose-expressions
   (:unit edit.exp:expression :direction :forward) (#\t :control :meta)))

;;; Structure editing

(define-transform-command com-raise (&key (unit 'unit) (direction 'direction))
  (edit:perform buffer 'edit.exp:raise unit direction))
(define-command-specializations (transform-table com-raise)
  (com-raise-expression-forward
   (:unit edit.exp:expression :direction :forward) (#\r :meta))
  (com-raise-expression-backward
   (:unit edit.exp:expression :direction :backward)))

(define-transform-command com-splice (&key (unit 'unit) (direction 'direction))
  (edit:perform buffer 'edit.exp:splice unit direction))
(define-command-specializations (transform-table com-splice)
  (com-splice-expression-forward
   (:unit edit.exp:expression :direction :forward) (#\s :meta))
  (com-splice-expression-backward
   (:unit edit.exp:expression :direction :backward)))

(define-transform-command com-split (&key (unit 'unit))
  (edit:perform buffer 'edit.exp:split unit))
(define-command-specializations (transform-table com-split)
  (com-split-expression
   (:unit edit.exp:expression) (#\S :meta))
  (com-split-toplevel-expression
   (:unit edit.exp:toplevel-expression) (#\S :meta :control)))

(define-transform-command com-join (&key (unit 'unit))
  (edit:perform buffer 'edit.exp:join unit))
(define-command-specializations (transform-table com-join)
  (com-join-expressions (:unit edit.exp:expression) (#\J :meta)))

(define-transform-command com-eject-expression (&key (unit      'unit)
                                                     (direction 'direction))
  (edit:perform buffer 'edit.exp:eject unit direction))
(define-command-specializations (transform-table com-eject-expression)
  (com-eject-expression-forward
   (:unit edit.exp:expression :direction :forward) (:left :control))
  (com-eject-expression-backward
   (:unit edit.exp:expression :direction :backward)))

(define-transform-command com-absorb-expression (&key (unit      'unit)
                                                      (direction 'direction))
  (edit:perform buffer 'edit.exp:absorb unit direction))
(define-command-specializations (transform-table com-absorb-expression)
  (com-absorb-expression-forward
   (:unit edit.exp:expression :direction :forward) (:right :control))
  (com-absorb-expression-backward
   (:unit edit.exp:expression :direction :backward)))

;;; Align

(defun align-cursors (buffer &key (fill-element #\Space))
  (let ((max-column 0))
    (edit:map-sites (lambda (site)
                      (alexandria:maxf
                       max-column
                       (eikonal.cluffer:cursor-position (edit:point site))))
                    buffer)
    (edit:map-sites
     (lambda (site)
       (let* ((point  (edit:point site))
              (column (eikonal.cluffer:cursor-position point))
              (count  (- max-column column))
              (string (make-string count :initial-element fill-element)))
         (base:insert-nodes-at-cursor
          buffer point (list (eikonal.document:make-text-run string)))))
     buffer)))

(define-buffer-command (com-align-cursors transform-table)
    (&key (fill-element 'character :default #\Space))
  (align-cursors buffer :fill-element fill-element))

;;; Refactoring

;;; Silly little demo

(defun extract-as-function (cursor unit direction name)
  ;; TODO find free variables, turn into parameter and arguments
  (edit:with-cloned-cursor (insert cursor)
    (let ((expression (edit:items cursor unit direction)))
      (edit:move insert edit.exp:toplevel-expression direction)
      (edit:insert-items insert #.(format nil "~2%"))
      (edit:insert-items insert (format nil "(defun ~A ()~%" name))
      (edit:insert-items insert expression)
      (edit:insert-items insert (format nil ")~%"))
      ;;
      (setf (edit:items cursor unit direction) (format nil "(~A)" name)))))

(define-transform-command com-extract-as-function
    ((name 'string :prompt "function name")
     &key (unit      'unit      :default edit.exp:region-or-expression)
          (direction 'direction :default :forward))
  (edit:perform buffer 'extract-as-function unit direction name))
