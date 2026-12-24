;;; STRUCTURE.LISP --- tolerant Lisp delimiter scan for PAREDIT-MODE.
;;;
;;; The host reader is the wrong tool for an editor: it answers forms, not the
;;; source spans between them, and it signals on the half-written form a buffer
;;; routinely holds.  This scanner answers one question -- are the parentheses
;;; balanced outside strings, comments and character literals -- and it answers
;;; it for incomplete text too.
;;;
;;; Only `(` and `)` are structural.  A `)` inside a string, a `;` comment, a
;;; nested `#| ... |#` block comment, a `|...|` escaped symbol or a character
;;; literal such as `#\)` must not close a form.  A backslash outside a string
;;; escapes the next character (`\(` is a symbol character, not structure).
;;; Unterminated strings, block comments and escaped symbols are reported as
;;; errors: treating the rest of the buffer as that construct would hide a real
;;; imbalance instead of fixing it.
(cl:in-package #:eikonal.lisp-mode)

(defstruct (delimiter-report
             (:constructor %make-delimiter-report
                 (kind offset line column &optional (count 1))))
  "One structural problem found by LISP-DELIMITER-SCAN.

KIND is :UNEXPECTED-CLOSE, :UNCLOSED-OPEN, :UNTERMINATED-STRING,
:UNTERMINATED-BLOCK-COMMENT or :UNTERMINATED-ESCAPED-SYMBOL.  OFFSET is a 0-based character offset into the
scanned text; LINE and COLUMN are 1-based for the reader.  COUNT is how many
open parentheses were still on the stack (:UNCLOSED-OPEN only)."
  (kind nil :read-only t)
  (offset 0 :read-only t)
  (line 1 :read-only t)
  (column 1 :read-only t)
  (count 1 :read-only t))

(defun %offset-line-column (text offset)
  "1-based (VALUES LINE COLUMN) of character OFFSET in TEXT."
  (let ((line 1)
        (column 1)
        (limit (min (max offset 0) (length text))))
    (loop for index from 0 below limit
          for character = (char text index)
          do (if (char= character #\Newline)
                 (progn (incf line) (setf column 1))
                 (incf column)))
    (values line column)))

(defun %paredit-skip-string (text start)
  "Skip a string body starting after its opening quote.

Answers (VALUES POSITION CLOSED-P): POSITION is after the closing quote, or
the end of TEXT when the string is unterminated.  A backslash escapes the next
character, including a quote and a newline."
  (let ((length (length text))
        (index start))
    (block skip
      (loop while (< index length)
            do (let ((character (char text index)))
                 (cond
                   ((char= character #\\)
                    (incf index 2))
                   ((char= character #\")
                    (return-from skip (values (1+ index) t)))
                   (t
                    (incf index)))))
      (values length nil))))

(defun %paredit-skip-block-comment (text start)
  "Skip a `#| ... |#` body starting after the opening `#|`.

Answers (VALUES POSITION CLOSED-P).  Nested `#| ... |#` pairs are counted, the
same way the Lisp reader counts them.  POSITION is after the closing `|#`, or
the end of TEXT when the comment is unterminated."
  (let ((length (length text))
        (index start)
        (depth 1))
    (block skip
      (loop while (< index length)
            do (cond
                 ((and (< (1+ index) length)
                       (char= (char text index) #\|)
                       (char= (char text (1+ index)) #\#))
                  (decf depth)
                  (incf index 2)
                  (when (zerop depth)
                    (return-from skip (values index t))))
                 ((and (< (1+ index) length)
                       (char= (char text index) #\#)
                       (char= (char text (1+ index)) #\|))
                  (incf depth)
                  (incf index 2))
                 (t
                  (incf index))))
      (values length nil))))

(defun %paredit-skip-escaped-symbol (text start)
  "Skip a `|...|` symbol body starting after its opening bar.

Answers (VALUES POSITION CLOSED-P).  A backslash inside the symbol escapes the
next character, including a bar (`|a\\|b|` is one symbol), so `|(|` and `|)|`
are symbol characters rather than structure.  POSITION is after the closing
bar, or the end of TEXT when the symbol is unterminated."
  (let ((length (length text))
        (index start))
    (block skip
      (loop while (< index length)
            do (let ((character (char text index)))
                 (cond
                   ((char= character #\\)
                    (incf index 2))
                   ((char= character #\|)
                    (return-from skip (values (1+ index) t)))
                   (t
                    (incf index)))))
      (values length nil))))

(defun lisp-delimiter-scan (text)
  "Return NIL when TEXT's parentheses balance, else a DELIMITER-REPORT.

Scanning is tolerant: a buffer may be empty, half-written or contain a
multi-line string.  The first problem in source order wins.  A run of closing
parentheses with no opener is reported at the first extra `)`, not at EOF.

This is deliberately not a Lisp reader: it does not validate forms, symbols or
reader macros.  It only protects PAREDIT-MODE's one invariant -- the delimiter
stack must end empty."
  (block scan
    (let ((length (length text))
          (index 0)
          (stack '()))
      (labels ((report (kind offset &optional (count 1))
                 (multiple-value-bind (line column)
                     (%offset-line-column text offset)
                   (return-from scan
                     (%make-delimiter-report kind offset line column count)))))
        (loop while (< index length)
              do (let ((character (char text index)))
                   (cond
                     ((char= character #\;)
                      (setf index (or (position #\Newline text :start index)
                                      length)))
                     ((and (char= character #\#)
                           (< (1+ index) length)
                           (char= (char text (1+ index)) #\|))
                      (multiple-value-bind (next closed-p)
                          (%paredit-skip-block-comment text (+ index 2))
                        (if closed-p
                            (setf index next)
                            (report :unterminated-block-comment index))))
                     ((and (char= character #\#)
                           (< (1+ index) length)
                           (char= (char text (1+ index)) #\\))
                      ;; #\( / #\) / #\" / #\\ / #\Space: the character after
                      ;; the backslash is data, never structure.  Skipping one
                      ;; character is enough; the rest of a named character
                      ;; (#\Newline) contains no parentheses.
                      (setf index (min length (+ index 3))))
                     ((char= character #\|)
                      ;; |...| is an escaped symbol: its parentheses are
                      ;; symbol characters.  A backslash escapes the next
                      ;; character, including the closing bar.
                      (multiple-value-bind (next closed-p)
                          (%paredit-skip-escaped-symbol text (1+ index))
                        (if closed-p
                            (setf index next)
                            (report :unterminated-escaped-symbol index))))
                     ((char= character #\\)
                      ;; Outside strings and character literals a backslash is
                      ;; the single-character escape: \( and \) are symbol
                      ;; characters, not delimiters.
                      (setf index (min length (+ index 2))))
                     ((char= character #\")
                      (multiple-value-bind (next closed-p)
                          (%paredit-skip-string text (1+ index))
                        (if closed-p
                            (setf index next)
                            (report :unterminated-string index))))
                     ((char= character #\()
                      (push index stack)
                      (incf index))
                     ((char= character #\))
                      (if stack
                          (progn (pop stack) (incf index))
                          (report :unexpected-close index)))
                     (t
                      (incf index)))))
        (when stack
          (report :unclosed-open (car stack) (length stack)))))))

(defun delimiter-report-message (report)
  "A one-line, user/model-facing sentence for DELIMITER-REPORT."
  (let ((line (delimiter-report-line report))
        (column (delimiter-report-column report))
        (count (delimiter-report-count report)))
    (ecase (delimiter-report-kind report)
      (:unexpected-close
       (format nil "第 ~d 行第 ~d 列多了一个 ')'；删掉它或检查它前面最近的 '('"
               line column))
      (:unclosed-open
       (format nil "第 ~d 行第 ~d 列的 '(' 没有闭合~@[（共 ~d 个未闭合）~]；若末尾只是少了右括号，可追加 ~d 个 ')'"
               line column (and (> count 1) count) count))
      (:unterminated-string
       (format nil "第 ~d 行第 ~d 列开始的字符串没有结束" line column))
      (:unterminated-block-comment
       (format nil "第 ~d 行第 ~d 列开始的 #| 块注释没有结束" line column))
      (:unterminated-escaped-symbol
       (format nil "第 ~d 行第 ~d 列开始的 |...| 转义符号没有结束" line column)))))
