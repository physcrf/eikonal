;;;; util.lisp --- dependency-free helpers shared by every layer.
;;;;
;;;; This package lives in the conditions system on purpose: conditions is the
;;;; bottom of the system graph, so every editor-side layer can use these
;;;; helpers without a new ASDF system (see documentation/archive/2026-12-archive-batch14.tar.gz §I).  It
;;;; deliberately depends on nothing but CL.
;;;;
;;;; The two functions that used to be copied into every consumer are FNV-1a
;;;; and the Markdown ATX heading reader.  Copies had already drifted: two
;;;; "FNV-1a 64" implementations multiplied twice, and two ATX readers accepted
;;;; seven or more hashes.  There is one implementation here.

(cl:defpackage #:eikonal.util
  (:use #:common-lisp)
  (:export
   #:fnv1a-32
   #:fnv1a-64
   #:fnv1a-64-octets
   #:fnv1a-64-update
   #:fnv1a-64-hex
   #:+fnv-1a-64-offset+
   #:markdown-atx-heading
   #:slugify))

(cl:in-package #:eikonal.util)

(defconstant +fnv-1a-32-offset+ #x811c9dc5)
(defconstant +fnv-1a-32-prime+ #x01000193)
(defconstant +fnv-1a-64-offset+ #xCBF29CE484222325)
(defconstant +fnv-1a-64-prime+ #x100000001B3)
(defconstant +fnv-1a-64-mask+ #xFFFFFFFFFFFFFFFF)

(defun fnv1a-32 (string &key (start 0) (end (length string)) (basis +fnv-1a-32-offset+))
  "FNV-1a 32-bit of STRING's character codes.

BASIS lets a caller start from a different offset (the eval-session names use a
second basis to keep two name spaces apart).

The algorithm is the standard one: xor the byte into the hash, then multiply.
Earlier copies in this tree multiplied before the xor; their values were not
interchangeable with the standard FNV-1a this name promises."
  (loop with hash = basis
        for index from start below end
        for character = (char string index)
        do (setf hash (ldb (byte 32 0)
                           (* (logxor hash (char-code character))
                              +fnv-1a-32-prime+)))
        finally (return hash)))

(defun fnv1a-64 (string &key (start 0) (end (length string)))
  "FNV-1a 64-bit of STRING's character codes (the standard xor-then-multiply)."
  (loop with hash = +fnv-1a-64-offset+
        for index from start below end
        for character = (char string index)
        do (setf hash (logand +fnv-1a-64-mask+
                              (* (logxor hash (char-code character))
                                 +fnv-1a-64-prime+)))
        finally (return hash)))

(defun fnv1a-64-update (hash octets &key (start 0) (end (length octets)))
  "Fold OCTETS into an existing FNV-1a 64-bit HASH.

Callers that stream a file keep one hash across chunks; the offset is the
caller's initial value, not recomputed here."
  (loop with value = hash
        for index from start below end
        for byte = (aref octets index)
        do (setf value (logand +fnv-1a-64-mask+
                               (* (logxor value byte)
                                  +fnv-1a-64-prime+)))
        finally (return value)))

(defun fnv1a-64-octets (octets &key (start 0) (end (length octets)))
  "FNV-1a 64-bit of OCTETS, for callers that already have bytes."
  (fnv1a-64-update +fnv-1a-64-offset+ octets :start start :end end))

(defun fnv1a-64-hex (string &key (start 0) (end (length string)))
  "FNV-1a 64-bit of STRING as sixteen lower-case hex digits."
  (format nil "~16,'0x" (fnv1a-64 string :start start :end end)))

(defun markdown-atx-heading (line)
  "Return (VALUES LEVEL TITLE) when LINE is an ATX heading, else NIL.

CommonMark allows one to six `#' characters followed by a space or tab.
Seven or more hashes are plain text, not a heading; the wiki/RAG readers used
to accept them, which made the same line a heading on one side and text on the
other."
  (let ((level 0)
        (length (length line)))
    (loop while (and (< level length)
                     (char= (char line level) #\#))
          do (incf level))
    (when (and (plusp level)
               (<= level 6)
               (< level length)
               (member (char line level) '(#\Space #\Tab) :test #'char=))
      (values level
              (string-trim '(#\Space #\Tab)
                           (subseq line (1+ level)))))))

(defun %cjk-character-p (character)
  "True for the CJK ranges the corpus uses; kept in sync with the wiki reader."
  (let ((code (char-code character)))
    (or (<= #x3400 code #x4DBF)
        (<= #x4E00 code #x9FFF)
        (<= #xF900 code #xFAFF)
        (<= #x3040 code #x30FF)
        (<= #xAC00 code #xD7AF))))

(defun slugify (text &key (profile :anchor) (empty "section"))
  "Turn TEXT into a lowercase slug.

PROFILE selects the character set, because headings and page ids have
different requirements:

  :anchor  keep every non-ASCII character, including CJK punctuation.  This is
           what heading anchors historically did.
  :page    keep letters, numbers and CJK; fold other punctuation to `-`.  This
           is the wiki/RAG page-id rule.

An empty result becomes EMPTY.  The two profiles share this one loop; callers
must not copy it again."
  (check-type profile (member :anchor :page))
  (let ((out (make-string-output-stream))
        (pending nil)
        (started nil))
    (flet ((keep-p (character)
             (if (eq profile :anchor)
                 (or (alphanumericp character)
                     (char> character #\Delete))
                 (or (alphanumericp character)
                     (alpha-char-p character)
                     (%cjk-character-p character)))))
      (loop for character across (string-downcase (string (or text "")))
            do (cond
                 ((keep-p character)
                  (when (and pending started)
                    (write-char #\- out))
                  (write-char character out)
                  (setf pending nil
                        started t))
                 (t
                  (when started
                    (setf pending t))))))
    (let ((result (get-output-stream-string out)))
      (if (plusp (length result)) result empty))))
