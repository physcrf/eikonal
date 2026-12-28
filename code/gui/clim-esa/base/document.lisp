;;; 把 Lisp 对象序列插入缓冲区：字符串是文本、:line 换行，其余对象由扩展通过
;;; insert-document-object 的方法决定怎么落地。
(cl:in-package #:eikonal.editor.base)

;;; GP1.1: the document-surface classes/functions live in eikonal.editor.surface,
;;; which loads after this file.  Resolve them at call time instead of reading the
;;; package name here.
(defun %surface-symbol (name)
  (find-symbol name :eikonal.editor.surface))

(defun %surface-call (name &rest args)
  (let ((symbol (%surface-symbol name)))
    (when (and symbol (fboundp symbol))
      (apply (symbol-function symbol) args))))

(defun %surface-typep (object name)
  (let ((symbol (%surface-symbol name)))
    (and symbol (find-class symbol nil) (typep object symbol))))

(defun %chat-call (name &rest args)
  "Call a symbol in EIKONAL.EDITOR.CHAT at runtime (files load before it)."
  (let ((symbol (find-symbol name :eikonal.editor.chat)))
    (when (and symbol (fboundp symbol))
      (apply (symbol-function symbol) args))))

;;; A document is a sequence of Lisp objects.
;;;
;;; There is no format in between: a string is text, `:line` breaks a line, and
;;; anything else is for an extension to place -- a formula, a run of rich text,
;;; an image.  The extensions define methods on INSERT-DOCUMENT-OBJECT, so a
;;; document mixes whatever is loaded:
;;;
;;;   (insert-document buffer
;;;     (list "Euler: " (make-math-formula (seq 'e #\^ (seq 'i #\* 'pi) #\+ 1 #\= 0)) :line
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
                  (push (doc:make-line-break) nodes)
                  (incf lines)
                  (incf index))
                 (t
                  (let ((end (or (position-if
                                  (lambda (c)
                                    (or (char= c #\Newline) (char= c #\Return)))
                                  string :start index)
                                 length)))
                    (push (doc:make-text-run (subseq string index end))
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
  (doc:document-delete
   buffer
   (doc:make-document-range
    (doc:make-document-position 0 0)
    (doc:document-end-position buffer)))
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
  (:method (buffer cursor (object eikonal.document:text-run))
    "PF2: a styled run arrives from the page codec as its node; insert it whole."
    (base:insert-nodes-at-cursor buffer cursor (list object))
    (values :text 0))
  (:method (buffer cursor (object (eql :line)))
    "A line break.  `:line` is self-evaluating, which is why an .eikon file can
carry it as a form of its own."
    (base:insert-nodes-at-cursor buffer cursor
                                 (list (doc:make-line-break)))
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
      (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))
  frame)

(defun %pane-tree (pane)
  "PANE 和它的全部子窗格（rack 里的叶子窗格也算）。"
  (cons pane
        (loop for child in (with-noted-errors () (eikonal.clim:sheet-children pane))
              append (%pane-tree child))))

(defun %frame-document-panes (frame)
  "FRAME 上**可能显示文档**的窗格：主编辑区、分窗出来的额外窗格，以及 FRAME-PANES 走得到的。

两条路都走：`EDITOR-WINDOW` / `FRAME-MAIN-SURFACE-PANE` 是主编辑区那两块（T8d 之后主编区
从开窗起就是 document surface，但它在 rack 里，`FRAME-PANES` 只回那块 rack 本身，见
THEME-FRAME-PANES 的注释）；`FRAME-PANES` 再兜住别的窗口布局。
"
  (let ((panes '())
        (eikonal-frame-p (typep frame 'eikonal)))
    (when eikonal-frame-p
      (dolist (candidate (list (with-noted-errors () (editor-window frame))
                               (with-noted-errors () (frame-main-surface-pane frame))))
        (when candidate (pushnew candidate panes :test #'eq)))
      (dolist (pane (with-noted-errors () (frame-main-surface-extra-panes frame)))
        (when pane (pushnew pane panes :test #'eq))))
    (dolist (pane (let ((all (with-noted-errors () (eikonal.clim:frame-panes frame))))
                    ;; FRAME-PANES 可能回一个顶层窗格（document-editor 的 vrack），
                    ;; 也可能回窗格表；单个窗格也必须走 PANE-TREE 找子窗格。
                    (cond ((null all) nil)
                          ((listp all) (loop for one in all append (%pane-tree one)))
                          (t (%pane-tree all)))))
      (when pane (pushnew pane panes :test #'eq)))
    panes))

(defun document-view-panes (document &optional (frame eikonal.clim:*application-frame*))
  "FRAME 上显示 DOCUMENT 的窗格；按**内容**找，不按「当前窗格」找。

`REFRESH-CURRENT-PANE` 只覆盖命令落笔的那块窗格。模型（工具、或任何不走命令循环的
路径）改的文档可能显示在别处：焦点在聊天框、页面在另一块 surface、或者同一份文档同时
开在两个窗格里。这些窗格都靠 revision 重排，缺的只是一个重画请求。
"
  (let ((panes '()))
    (when frame
      (dolist (pane (%frame-document-panes frame))
        (let ((session (and (%surface-typep pane "DOCUMENT-SURFACE-PANE")
                            (document-surface-session pane))))
          (when (and session
                     (eq (with-noted-errors () (base:session-document session))
                         document))
            (pushnew pane panes :test #'eq)))))
    (nreverse panes)))

(defun refresh-document-panes (document &optional (frame eikonal.clim:*application-frame*))
  "把显示 DOCUMENT 的每块窗格强制重画一遍；返回 DOCUMENT。

**改完模型就该重画**：工具编辑、对象编辑、脚本改文档都不经过命令循环的 redisplay，
只调 `REFRESH-CURRENT-PANE` 会让用户「点一下才看到结果」（2026-11-26 用户报告：页面
改了内容，点一下才刷新）。
"
  (dolist (pane (document-view-panes document frame))
    (eikonal.clim:redisplay-frame-pane frame pane :force-p t))
  document)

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
  (let ((nodes (doc:document-nodes source)))
    (doc:with-document-transaction (buffer)
      (doc:document-replace
       buffer
       (doc:make-document-range
        (doc:make-document-position 0 0)
        (doc:document-end-position buffer))
       nodes)
      ;; span 唯一存储是 annotations（decorations 只是投影）；重读的是盘上那份，
      ;; 旧视图状态不该残留。
      (setf (doc:document-annotations buffer)
            (doc:document-annotations source))
      ;; The cursor is a document position and is not clamped by a whole-table
      ;; replacement: an old index/offset can fall outside the new nodes.  The old
      ;; revert path erased first (which put point at 0:0); keep the same "start at
      ;; the top after rereading" behaviour so a shorter file cannot leave point in
      ;; an invalid position that TEXT-DOCUMENT-LINE-COLUMN later rejects.
      (when (typep buffer 'base:text-buffer)
        (edit:move-cursor-to-line (edit:point buffer) 0 0)))
    buffer))
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
