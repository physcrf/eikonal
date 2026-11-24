;;; 把 Lisp 对象序列插入缓冲区：字符串是文本、:line 换行，其余对象由扩展通过
;;; insert-document-object 的方法决定怎么落地。
(cl:in-package #:eikonal.editor.base)

;;; A document is a sequence of Lisp objects.
;;;
;;; There is no format in between: a string is text, `:line` breaks a line, and
;;; anything else is for an extension to place -- a formula, a run of rich text,
;;; an image.  The extensions define methods on INSERT-DOCUMENT-OBJECT, so a
;;; document mixes whatever is loaded:
;;;
;;;   (insert-document buffer
;;;     (list "Euler: " (math (= (+ (^ e (list i pi)) 1) 0)) :line
;;;           (make-rich-text " in bold" :text-style (make-text-style :serif :bold 14))))
;;;
;;; These three spellings are the ones the `.eikon` file format uses as well (see
;;; EIKONAL.BASE's FILE-IO.LISP): strings and `:line` are self-evaluating, so a
;;; document is both the sequence of objects a buffer is filled from and a
;;; runnable form that yields a page.
;;;
;;; Inserting is deliberately one-way: what lands in the buffer is what the
;;; editor edits (characters and items), and the objects that produced it are
;;; the caller's business.

(defun %string-document-nodes (string)
  "STRING -> (values 节点 换行数)：文本 run 与 line-break，CRLF 只算一个换行。"
  (let ((nodes '())
        (lines 0)
        (index 0)
        (length (length string)))
    (loop while (< index length)
          do (let ((character (char string index)))
               (cond
                 ((or (char= character #\Newline) (char= character #\Return))
                  ;; CRLF is one break: the LF that follows a CR is not a second one.
                  (when (and (char= character #\Return)
                             (< (1+ index) length)
                             (char= (char string (1+ index)) #\Newline))
                    (incf index))
                  (push (eikonal.document:make-line-break) nodes)
                  (incf lines)
                  (incf index))
                 (t
                  (let ((end (or (position-if
                                  (lambda (c)
                                    (or (char= c #\Newline) (char= c #\Return)))
                                  string :start index)
                                 length)))
                    (push (eikonal.document:make-text-run (subseq string index end))
                          nodes)
                    (setf index end))))))
    (values (nreverse nodes) lines)))

(defun insert-characters (buffer cursor string)
  "Insert STRING at CURSOR, splitting lines at `#\Newline` / `#\Return`.

The text becomes text-run / line-break nodes and goes through
BASE:INSERT-NODES-AT-CURSOR, so the `.eikon` reader, help text and object insertion
all use the same node -> item and decoration arithmetic as typing.  A CRLF counts
as one break.

Returns the number of line breaks inserted."
  (multiple-value-bind (nodes lines) (%string-document-nodes string)
    (base:insert-nodes-at-cursor buffer cursor nodes)
    lines))

(defun erase-buffer-document (buffer)
  "Delete everything in BUFFER through the document layer and put point at the start.

Used by the help renderer and REVERT-BUFFER, which both want "empty the buffer no
matter where point is" before writing new content."
  (eikonal.document:document-delete
   buffer
   (eikonal.document:make-document-range
    (eikonal.document:make-document-position 0 0)
    (eikonal.document:document-end-position buffer)))
  (edit:move-cursor-to-line (edit:point buffer) 0 0)
  buffer)

(defgeneric insert-document-object (buffer cursor object)
  (:documentation
   "Put OBJECT into BUFFER at CURSOR.  Extensions add methods for their own
objects; the framework knows text and line breaks.")
  (:method (buffer cursor object)
    (declare (ignore buffer cursor))
    (error "Nothing knows how to insert ~s into a buffer." object))
  (:method (buffer cursor (object string))
    (values :text (insert-characters buffer cursor object)))
  (:method (buffer cursor (object (eql :line)))
    "A line break.  `:line` is self-evaluating, which is why an .eikon file can
carry it as a form of its own."
    (base:insert-nodes-at-cursor buffer cursor
                                 (list (eikonal.document:make-line-break)))
    :line)
  (:method (buffer cursor (object cons))
    ;; A cons is a group: a nested sequence of objects.  (The older `(:line)`
    ;; spelling still works -- it is a group of one -- but `:line` is the one to
    ;; write, and the one .eikon files contain.)
    (insert-document buffer object :cursor cursor)
    :group))

(defun insert-document (buffer objects &key cursor)
  "Put OBJECTS into BUFFER, in order.  Returns the number of lines added and the
number of objects that were not text.

A string may itself contain line breaks; those count as lines too (see
INSERT-CHARACTERS), so the first value is the number of visual lines the caller
added, not just the number of `:line` elements."
  (base:check-buffer-writable buffer)
  ;; UD2: the page codec's capability gate.  A text-buffer's line index only knows
  ;; text runs and line breaks, so it cannot hold a block; reject that here instead
  ;; of letting BLOCK fall into a generic "no method" error with no restart.
  (base:ensure-document-accepts-page-elements buffer objects)
  (let ((cursor (or cursor (eikonal.text.editing:point buffer)))
        (lines 0)
        (objects-count 0))
    (dolist (object objects)
      (multiple-value-bind (what string-lines)
          (insert-document-object buffer cursor object)
        (case what
          (:line (incf lines))
          (:text (incf lines (or string-lines 0)))
          (:group)
          (otherwise (incf objects-count)))))   ; an extension placed something
    (values lines objects-count)))

(defun refresh-current-pane (&optional (frame eikonal.clim:*application-frame*))
  "Redisplay every current pane of FRAME, forcing a full repaint.

Object-edit commands change the model behind a pane that is already on screen; they
call this rather than waiting for the next unrelated redisplay.  All current panes
are repainted because the command does not know which pane the presentation came
from, and a split layout can show the same buffer in more than one.
"
  (when frame
    (dolist (pane (with-noted-errors () (eikonal.clim:frame-current-panes frame)))
      (with-noted-errors ()
       (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))
  frame)

(defun item-at-point (&optional (buffer (current-buffer)))
  "The buffer item at/next to BUFFER's point, or NIL.

Objects like images and formulas are single buffer items, so this is how an
at-point command finds them without a presentation.  A rich-text run is characters
plus a decoration, so its own extension looks it up from the decoration instead.
"
  (when buffer
    (let* ((point (eikonal.text.editing:point buffer))
           (position (eikonal.text.editing:cursor-column point))
           (items (eikonal.text.editing:buffer-line-items
                   (eikonal.text.editing:cursor-buffer point)
                   (eikonal.text.editing:cursor-line-number point))))
      (let ((before (and (plusp position) (aref items (1- position))))
            (after (and (< position (length items)) (aref items position))))
        ;; Cursor immediately before an object: the object is the item at point.
        ;; Immediately after: it is the item before point.  Prefer a non-character
        ;; either way, so "the object at point" works from both sides.
        (or (and after (not (characterp after)) after)
            (and before (not (characterp before)) before)
            before
            after)))))

(defun %replace-buffer-from-source (buffer source)
  "用 SOURCE 的节点与注解/装饰整体替换 BUFFER，返回 BUFFER。

调用方先把文件读进一块临时 BUFFER-SOURCE；只有读取成功才走到这里，所以读失败时
原缓冲区一个字节都没动（REVERT-BUFFER 的旧实现先擦再读，读失败会留下空缓冲区且
撤销历史也已被清掉）。
"
  (let ((nodes (eikonal.document:document-nodes source)))
    (eikonal.document:with-document-transaction (buffer)
      (eikonal.document:document-replace
       buffer
       (eikonal.document:make-document-range
        (eikonal.document:make-document-position 0 0)
        (eikonal.document:document-end-position buffer))
       nodes)
      ;; 装饰/注解按源缓冲区整体覆盖：重读的是盘上那份，旧视图状态不该残留。
      ;; text-buffer 的变更状态是 decorations，tree document 的是 annotations。
      (if (typep buffer 'eikonal.base:text-buffer)
          (setf (eikonal.document:document-change-state buffer)
                (eikonal.document:document-change-state source))
          (setf (eikonal.document:document-annotations buffer)
                (eikonal.document:document-annotations source)))
      ;; The cursor is a document position and is not clamped by a whole-table
      ;; replacement: an old index/offset can fall outside the new nodes.  The old
      ;; revert path erased first (which put point at 0:0); keep the same "start at
      ;; the top after rereading" behaviour so a shorter file cannot leave point in
      ;; an invalid position that TEXT-DOCUMENT-LINE-COLUMN later rejects.
      (when (typep buffer 'eikonal.base:text-buffer)
        (edit:move-cursor-to-line (edit:point buffer) 0 0)))
    buffer))
