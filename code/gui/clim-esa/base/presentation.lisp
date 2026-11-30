;;; CLIM glue for the node -> presentation spine.
;;;
;;; EIKONAL.PRESENTATION names nodes and validates handles without CLIM.  This
;;; file does the view half:
;;;
;;;   * defines the six default presentation types on the symbols in
;;;     EIKONAL.PRESENTATION.TYPES;
;;;   * records one :SINGLE-BOX presentation per painted node segment, with the
;;;     handle as object (never one record per character);
;;;   * keeps the segments of the last recorded frame, which is what accept uses
;;;     for candidate highlighting and what the audit counts.
;;;
;;; The document is always the model.  Records are output-history objects and
;;; are recreated on every recorded repaint; they are never stored in a node.
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; Presentation types
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-presentation-type eikonal.presentation.types:document-node ()
  :inherit-from t)

(eikonal.clim:define-presentation-type eikonal.presentation.types:text-run ()
  :inherit-from 'eikonal.presentation.types:document-node)

(eikonal.clim:define-presentation-type eikonal.presentation.types:block ()
  :inherit-from 'eikonal.presentation.types:document-node)

(eikonal.clim:define-presentation-type eikonal.presentation.types:heading ()
  :inherit-from 'eikonal.presentation.types:block)

(eikonal.clim:define-presentation-type eikonal.presentation.types:table-cell ()
  :inherit-from 'eikonal.presentation.types:block)

(eikonal.clim:define-presentation-type eikonal.presentation.types:inline-object ()
  :inherit-from 'eikonal.presentation.types:document-node)

(eikonal.clim:define-presentation-type eikonal.presentation.types:list-item ()
  :inherit-from 'eikonal.presentation.types:block)

(eikonal.clim:define-presentation-type eikonal.presentation.types:code-block ()
  :inherit-from 'eikonal.presentation.types:block)

(eikonal.clim:define-presentation-type eikonal.presentation.types:quote ()
  :inherit-from 'eikonal.presentation.types:block)

(eikonal.clim:define-presentation-type eikonal.presentation.types:link ()
  :inherit-from 'eikonal.presentation.types:document-node)

;;; ---------------------------------------------------------------------------
;;; Painting one segment
;;; ---------------------------------------------------------------------------

(defvar *presentation-document* nil
  "The document being painted, bound by the display function around the paint.

Without it (chat panes, images, any headless drawing) no node presentation is
recorded: there is no document to resolve a handle against.")

(defvar *presentation-handle-cache* nil
  "When bound to a hash table, shares one handle per (PATH KIND) in this paint.

Text nodes are painted as several boxes (one per wrapped line); without the
cache every box would allocate a separate handle for the same node.")

(defvar *presentation-segments* nil
  "When bound to a list, node segments of this recorded frame are pushed here.

Each entry is (KIND HANDLE X1 Y1 X2 Y2) in the painting stream's coordinates.
Only a recording paint fills it; partial repaints do not.")

(defvar *collect-presentation-segments-p* nil
  "True while the display function is collecting this frame's segments.")

(defvar *pane-presentation-segments* (make-hash-table :test #'eq)
  "Pane -> the segments of its last recorded full frame.")

(defun pane-presentation-segments (pane)
  "The node segments recorded for PANE's last full frame, newest first."
  (gethash pane *pane-presentation-segments*))

(defun note-pane-presentation-segments (pane segments)
  "Remember SEGMENTS as PANE's last recorded frame; return SEGMENTS."
  (setf (gethash pane *pane-presentation-segments*) segments))

(defun clear-pane-presentation-segments (pane)
  "Forget PANE's recorded segments (window destroyed / session changed)."
  (remhash pane *pane-presentation-segments*))

(defun presentation-segment-handle-cached (document path kind)
  "One handle per (DOCUMENT EPOCH PATH KIND) while *PRESENTATION-HANDLE-CACHE* is bound."
  (if (null *presentation-handle-cache*)
      (eikonal.presentation:make-presentation-handle
       document path (eikonal.presentation:document-presentation-revision document) kind)
      (let ((key (list path kind)))
        (or (gethash key *presentation-handle-cache*)
            (setf (gethash key *presentation-handle-cache*)
                  (eikonal.presentation:make-presentation-handle
                   document path
                   (eikonal.presentation:document-presentation-revision document)
                   kind))))))

(defun present-node-segment (stream path kind x1 y1 x2 y2 &key parameters presentation-type)
  "Record one :SINGLE-BOX presentation for the node at PATH over the given box.

PATH is the node's child-index chain; KIND is its NODE-PRESENTATION-KIND.  The
object is a fresh handle, never the node itself: a node is not identity across
edits, and a stale handle must fail closed.  Nothing is recorded when the stream
is not recording or no document is bound (see *PRESENTATION-DOCUMENT*).

Returns the handle, or NIL when nothing was recorded."
  (when (and *presentation-document*
             path (plusp (length path)))
    (let* ((document *presentation-document*)
           (handle (if parameters
                       (eikonal.presentation:make-presentation-handle
                        document path
                        (eikonal.presentation:document-presentation-revision document)
                        kind :parameters parameters)
                       (presentation-segment-handle-cached document path kind)))
           (type (or presentation-type
                     (eikonal.presentation:presentation-type-for-kind kind)
                     'eikonal.presentation.types:document-node))
           (recording (and (eikonal.clim:output-recording-stream-p stream)
                           (eikonal.clim:stream-recording-p stream))))
      ;; RD1.1 起：scene 全帧在 `:record nil` 下画，仍然要留下 handle/段给 accept；
      ;; 只有真正在 recording 的旧路径才写 CLIM output record。两件事分开。
      (when recording
        (eikonal.clim:with-output-as-presentation
            (stream handle type :single-box t)
          (outline-with-background stream x1 y1 x2 y2)))
      (when *collect-presentation-segments-p*
        (push (list kind handle x1 y1 x2 y2) *presentation-segments*))
      handle)))

(defun present-node-segment-for-node (stream node path x1 y1 x2 y2)
  "Record NODE at PATH, fetching its kind and parameters from the node.

Painting uses PRESENT-NODE-SEGMENT directly with a known kind; this wrapper is
for callers that have a node and no box (tests, future output-record paths)."
  (present-node-segment stream path
                        (eikonal.presentation:node-presentation-kind node)
                        x1 y1 x2 y2
                        :parameters (eikonal.presentation:node-presentation-parameters node)))

;;; ---------------------------------------------------------------------------
;;; Accept state (implemented by the editor system; the protocol is here so
;;; paint/pointer code can call it without depending on the surface class)
;;; ---------------------------------------------------------------------------

(defstruct (presentation-accept-state (:constructor %make-presentation-accept-state))
  "The one pending accept: target pane, expected kind, keyboard stream, and result.

RESULT is a handle once a click or a typed path resolved; CANCELLED is true when
Esc/C-g ended it.  The accept loop polls both because mouse events are dispatched
by the port while the loop waits on the minibuffer's gesture stream."
  (pane nil :read-only t)
  (kind nil :type symbol :read-only t)
  (prompt "对象" :read-only t)
  (stream nil :read-only t)
  (text "")
  (result nil)
  (cancelled nil))

(defvar *presentation-accept-state* nil
  "The pending accept, or NIL.  One frame per process, so one pending accept.")

(defun presentation-accept-active-p (&optional pane)
  "True when an accept is pending; with PANE, only for that target pane."
  (let ((state *presentation-accept-state*))
    (and state
         (or (null pane) (eq pane (presentation-accept-state-pane state))))))

(defun presentation-accept-pending-kind (&optional pane)
  "The kind the pending accept wants, or NIL."
  (let ((state *presentation-accept-state*))
    (when (and state (or (null pane) (eq pane (presentation-accept-state-pane state))))
      (presentation-accept-state-kind state))))

(defgeneric paint-presentation-candidates (pane layout draw-y)
  (:documentation
   "Draw a hint around the pending accept's candidate segments on PANE.

The editor system specializes this for DOCUMENT-SURFACE-PANE; the default does
nothing, which keeps headless panes and the chat transcript unaffected.")
  (:method (pane layout draw-y)
    (declare (ignore pane layout draw-y))
    nil))

(defgeneric presentation-accept-click (pane x y)
  (:documentation
   "Handle a pointer click while an accept is pending on PANE.

Return true when the click was consumed.  The editor system specializes this for
DOCUMENT-SURFACE-PANE; the default refuses to consume anything.")
  (:method (pane x y)
    (declare (ignore pane x y))
    nil))

(defun presentation-argument-kind (type)
  "The kind a command argument TYPE names, or NIL when it is not a node type.

`(block 'block ...)` names CL:BLOCK; `(table-cell 'table-cell ...)` names the
symbol in this package.  Both match by name against the kind table."
  (eikonal.presentation:presentation-kind-for-type type))

;;; ---------------------------------------------------------------------------
;;; Kind labels and path resolution (used by click, keyboard, and translators)
;;; ---------------------------------------------------------------------------

(defun presentation-kind-label (kind)
  "Human label for KIND in prompts/messages."
  (eikonal.presentation:presentation-kind-name kind))

(defun presentation-handle-at-layout-path (document path kind)
  "The first prefix of PATH whose kind is a KIND, as a handle; or NIL.

Clicking text inside a heading must find the heading when the accept wants a
BLOCK; clicking a table cell must find the cell, not the table, when it wants a
TABLE-CELL.  Walk from the deepest path outward and take the first match."
  (loop for depth from (length path) downto 1
        for candidate = (subseq path 0 depth)
        for node = (doc:document-node-at-path document candidate)
        for actual = (and node (eikonal.presentation:node-presentation-kind node))
        when (and actual
                  (eikonal.presentation:presentation-kind-subtype-p actual kind))
          return (eikonal.presentation:make-presentation-handle
                  document candidate
                  (eikonal.presentation:document-presentation-revision document)
                  actual
                  :parameters (eikonal.presentation:node-presentation-parameters node))))

(defun presentation-argument-value (handle type)
  "Resolve HANDLE to the value a command argument of TYPE expects.

BLOCK/HEADING/TABLE-CELL/DOCUMENT-NODE/TEXT-RUN arguments get the node;
INLINE-OBJECT gets the object itself (that is what inline-object commands act
on).  A stale handle is an error: the command must not act on whatever now sits
at the old path."
  (let* ((kind (or (presentation-argument-kind type) :document-node))
         (node (eikonal.presentation:presentation-handle-resolve handle)))
    (unless node
      (error "presentation handle 已失效（文档改过了）；请重新指认对象。"))
    (cond
      ((eq kind :inline-object)
       (doc:node-object node))
      ((eikonal.presentation:presentation-kind-object-internal-p kind)
       (let ((parameters
               (eikonal.presentation:presentation-handle-parameters handle)))
         (list :node node
               :handle handle
               :internal-path (getf parameters :internal-path)
               :operator (getf parameters :operator))))
      (t node))))

;;; ---------------------------------------------------------------------------
;;; Command argument plumbing
;;; ---------------------------------------------------------------------------

(defun block-presentation-kind (block-kind)
  "The presentation kind of a BLOCK-BOX whose BLOCK-KIND is BLOCK-KIND.

HEADING, TABLE-CELL, LIST-ITEM, CODE and QUOTE are their own kinds; every other
semantic block (rule, table, raw) is the generic BLOCK.  :TABLE-ROW is a
structural container, not a command target: recording one presentation per row
would double the record count of every table for no accept use, so it answers
NIL."
  (case block-kind
    (:heading :heading)
    (:table-cell :table-cell)
    (:list-item :list-item)
    (:code :code-block)
    (:quote :quote)
    (:table-row nil)
    (t :block)))

(defun parse-presentation-path-string (string)
  "Parse \"1.0\" / \"1/0\" into a simple-vector of non-negative integers.

Answers NIL for an empty or malformed string; the accept loop turns that into a
message instead of signalling, because the user is mid-typing."
  (let ((trimmed (string-trim '(#\Space #\Tab #\Return #\Newline) string)))
    (when (plusp (length trimmed))
      (let* ((parts (remove "" (uiop:split-string trimmed :separator '(#\. #\/))
                            :test #'string=))
             (numbers
               (loop for part in parts
                     when (or (zerop (length part))
                              (not (every #'digit-char-p part)))
                       do (return nil)
                     collect (parse-integer part))))
        (when (and numbers (every (lambda (number) (not (minusp number))) numbers))
          (coerce numbers 'simple-vector))))))

(defun presentation-segment-node (segment)
  "The node behind SEGMENT, or NIL when its handle has gone stale."
  (eikonal.presentation:presentation-handle-resolve (second segment)))
