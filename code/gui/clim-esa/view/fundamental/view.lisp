;;; The plain-text view: uses the fundamental-syntax analyzer as its output
;;; history, measures each line's width and height for layout and incremental
;;; redraw, and lets an extension give a line another font via
;;; TEXT-STYLE-FUNCTION.
(cl:in-package #:eikonal.editor.fundamental-view)

;; Whether a pane draws a caret is an application question (the chat input box only
;; draws one while it has the keys); it lives in GUI.LISP, which this file precedes.
(declaim (ftype (function (t) t) clim-base:caret-shown-p))

(eikonal.stealth-mixin:define-stealth-mixin
    output-history
    (eikonal.clim:output-record eikonal.clim:stream-output-history-mixin)
  fundamental-syntax:analyzer
  ((%parent :initarg :parent :accessor eikonal.clim:output-record-parent)
   ;; Measured layout, indexed by line number; see the layout engine below.
   ;;
   ;; These three tables are read by whoever asks the view for geometry - which
   ;; includes the command that just ran, on a thread of its own - while the
   ;; redisplay measures and paints on the pane's thread.  They are therefore
   ;; synchronized: the layout as a whole is not a consistent snapshot across
   ;; threads (documented in documentation/rich-text.md), but touching them
   ;; concurrently is safe.
   (%metric-table :initform (make-hash-table :test #'eql :synchronized t)
                  :accessor metric-table)
   (%metric-tops :initform (make-array 8 :adjustable t :fill-pointer 0)
                 :accessor metric-tops)
   (%metric-heights :initform (make-array 8 :adjustable t :fill-pointer 0)
                    :accessor metric-heights)
   (%metric-widths :initform (make-array 8 :adjustable t :fill-pointer 0)
                   :accessor metric-widths)
   (%metric-count :initform 0 :accessor metric-count)
   (%metric-max-width :initform nil :accessor metric-max-width)
   ;; 上次 INVALIDATE-LAYOUT-TOPS 见过的缓冲区行数；只有变短时才需要扫
   ;; METRIC-TABLE 清理陈旧行。正常打字行数不变，不能让每次按键都 O(N)。
   (%metric-live :initform nil :accessor metric-live)
   ;; Incremental redraw state; see REPLAY-OUTPUT-RECORD below.
   (%line-fingerprints :initform (make-hash-table :test #'eql :synchronized t)
                       :accessor line-fingerprints)
   ;; The height each painted line had when it was painted, so that a line whose
   ;; height changed (a different font or size) redraws the lines below it,
   ;; which have moved.
   (%painted-heights :initform (make-hash-table :test #'eql :synchronized t)
                     :accessor painted-heights)
   (%painted-top :initform nil :accessor painted-top)
   (%painted-width :initform nil :accessor painted-width)
   (%painted-style :initform nil :accessor painted-style)
   (%painted-bottom :initform nil :accessor painted-bottom)
   ;; Decoration change serial this view last saw; see BASE:CONSUME-DECORATION-CHANGE.
   (%decoration-change-seen :initform nil :accessor decoration-change-seen)))

(defmethod eikonal.clim:output-record-count ((record output-history))
  0)

;;; The measured layout is indexed by line number, and the analyzer moves lines
;;; between its prefix and its suffix as the viewport moves and the buffer
;;; changes.  When the prefix changes, the layout for the lines involved has to
;;; be forgotten: a line that was measured, then moved to the suffix and edited
;;; there, must not be measured again from the old cached numbers.
;;;
;;; PREFIX-TO-SUFFIX pops from the prefix and SUFFIX-TO-PREFIX pushes onto it, so
;;; these two methods cover both directions.

(defmethod fundamental-syntax:push-to-prefix :before
    ((analyzer output-history) entry)
  (declare (ignore entry))
  ;; TOPS, not LAYOUT: the lines are only being renumbered between the prefix
  ;; and the suffix, and a line whose contents did not change keeps its measured
  ;; layout (see INVALIDATE-LAYOUT-TOPS).
  (invalidate-layout-tops analyzer
                          (fundamental-syntax:list-length
                           (fundamental-syntax:prefix analyzer))))

(defmethod fundamental-syntax:pop-from-prefix :after
    ((analyzer output-history))
  (invalidate-layout-tops analyzer
                          (fundamental-syntax:list-length
                           (fundamental-syntax:prefix analyzer))))

(defclass fundamental-view (clim-base:eikonal.clim.view)
  ((;; When this is a function, it is called as (LINE-NUMBER CONTENTS) and
    ;; returns the text style to draw that line with, which is how an extension
    ;; gets lines of different fonts or sizes without subclassing the view.
    ;; Changing it must be followed by INVALIDATE-LAYOUT (see the layout engine)
    ;; so that the measured heights are recomputed.
    %text-style-function :initarg :text-style-function
                         :initform nil
                         :accessor text-style-function)))

(defmethod clim-base:view-text-style ((view fundamental-view) line-number contents)
  (let ((function (text-style-function view)))
    (if (null function)
        (call-next-method)
        (funcall function line-number contents))))

(defmethod clim-base:make-eikonal.clim.view
    ((view fundamental-syntax:view))
  (let ((analyzer (base:analyzer view)))
    (make-instance 'fundamental-view
      :output-history analyzer
      :eikonal.view view)))

;;; Line layout: measured widths and heights
;;; =======================================
;;;
;;; This view used to lay text out on a grid: line N at Y = N * TEXT-HEIGHT,
;;; column C at X = C * TEXT-WIDTH, cursor one column wide, every row erased as
;;; a band of TEXT-HEIGHT.  Both numbers came from the pane's text style, which
;;; is only correct while every line has the same font and the font is
;;; monospaced.  With a proportional font, or with a heading in a larger size,
;;; the grid is simply not where the text is.
;;;
;;; So every line is measured instead:
;;;
;;;   * LINE-METRICS holds one line's text style, width and ascent/descent;
;;;   * METRIC-TOPS/METRIC-HEIGHTS/METRIC-WIDTHS hold the layout of the lines
;;;     measured so far, tops being cumulative, so a line may be taller than its
;;;     neighbours;
;;;   * a column's X inside a line is the measured width of the text before it,
;;;     which stays right when the font is proportional.
;;;
;;; The measurements are cached per line under the line's contents, and thrown
;;; away from a line on whenever that line's contents or style can have changed
;;; (see the prefix/suffix methods above, and INVALIDATE-LAYOUT).
;;;
;;; Who decides the style of a line?  CLIM-BASE:VIEW-TEXT-STYLE - the default is
;;; the pane's text style, and FUNDAMENTAL-VIEW also accepts a
;;; TEXT-STYLE-FUNCTION, so an extension can hand lines different fonts without
;;; subclassing anything.
;;;
;;; What a line is laid out into
;;; ---------------------------
;;;
;;; A LINE-LAYOUT is the segments of one line, in order, with the line's box:
;;;
;;;   * a :TEXT segment is a run of consecutive items with the same text style
;;;     and ink.  Its STRING is what gets drawn, and OFFSETS[i] is the x of the
;;;     i-th item relative to the segment, so that a column inside a run costs
;;;     one array reference rather than a measurement;
;;;   * an :OBJECT segment is exactly one item that draws itself (an image, a
;;;     formula - see CLIM-BASE:INLINE-OBJECT-P);
;;;   * a line's ascent and descent are the maxima over its segments, which is
;;;     how a line with a bigger font, or an image, gets the room it needs.
;;;
;;; Segment attributes come from the line's default text style and from the
;;; buffer's decorations (CODE/BASE/DECORATIONS.LISP), which is what makes
;;; "bold from here to there" and "this item is an image" possible without
;;; changing the buffer or the editing commands.

(defstruct (segment (:constructor %make-segment))
  (kind :text :read-only t)             ; :text or :object
  (start 0 :read-only t)                ; first item index
  (end 0 :read-only t)                  ; one past the last item index
  (x 0 :read-only t)                    ; left edge, relative to the line
  (width 0 :read-only t)
  (ascent 0 :read-only t)
  (descent 0 :read-only t)
  ;; :text segments
  (string "" :read-only t)              ; the run as one string
  (offsets #() :read-only t)            ; x of each item, relative to the segment
  (style nil :read-only t)
  (ink nil :read-only t)
  (background nil :read-only t)
  ;; an object to present this run as (see PRESENT-TEXT-SPAN); a run of text
  ;; with attributes can be one object the way an inline object is
  (presentation nil :read-only t)
  ;; :object segments
  (object nil :read-only t))

;;; A line is displayed as one or more ROWS: a line longer than the pane is wide
;;; is wrapped, and each row carries the part of the line it shows.  A buffer
;;; line is still one line - the editing commands and the cursor positions do not
;;; know about rows - but it occupies as many rows as it needs.
;;;
;;;   ROW: the segments of one display row, their x relative to the row, and the
;;;        item range [START, END) the row shows.
;;;   LINE-LAYOUT: the rows top to bottom, the unwrapped segments (for tests and
;;;        debugging), the widest row, and the total height (the sum of the rows,
;;;        which is what LINE-TOP-OF / LINE-AT-Y work with).
;;;
;;; Wrapping happens between items, at the pane's viewport width; a whitespace
;;; item that does not fit stays at the end of its row, and an item wider than a
;;; whole row gets a row of its own (nothing is ever dropped).

(defstruct (row (:constructor %make-row (segments width ascent descent start end)))
  (segments '() :read-only t)
  (width 0 :read-only t)                ; widest point of the row
  (ascent 0 :read-only t)
  (descent 0 :read-only t)
  (start 0 :read-only t)                ; first item index shown
  (end 0 :read-only t))                 ; one past the last item index shown

(defstruct (line-layout (:constructor %make-line-layout
                                      (rows segments width height key)))
  (rows '() :read-only t)               ; display rows, top to bottom
  (segments '() :read-only t)           ; the segments before wrapping
  (width 0 :read-only t)                ; widest row
  (height 0 :read-only t)               ; sum of the row heights
  (key nil :read-only t))

(defun line-text-style (record stream line-number contents)
  "The default text style of LINE-NUMBER.  Asks the view when there is one, so
that an extension's VIEW-TEXT-STYLE (or the fundamental view's
TEXT-STYLE-FUNCTION) is honoured; decorations override it per span."
  (let ((view (eikonal.clim:stream-default-view stream)))
    (if (typep view 'clim-base:eikonal.clim.view)
        (clim-base:view-text-style view line-number contents)
        ;; A theme may set the default family/size, but usually it only sets
        ;; colors; FACE-TEXT-STYLE then returns the pane's own font unchanged.
        (theme:face-text-style :default (eikonal.clim:medium-text-style stream)))))

(defun default-text-ink ()
  "The default foreground ink of the editor (the theme's `default' face)."
  (or (ignore-errors (theme:face-ink :default :foreground nil))
      eikonal.clim:+black+))

(defun item-string (item)
  "ITEM as a string: a character as itself, anything else by its printed
representation (so a buffer holding an integer draws \"42\")."
  (if (characterp item) (string item) (princ-to-string item)))

(defun text-width (stream string style ink)
  (eikonal.clim:with-drawing-options (stream :text-style style)
    (if (null ink)
        (eikonal.clim:stream-string-width stream string)
        (eikonal.clim:with-drawing-options (stream :ink ink)
          (eikonal.clim:stream-string-width stream string)))))

(defun compute-line-layout-key (record line-number contents wrap-width)
  "What a line's layout depends on: its items, the decorations over it and the
width it is wrapped to.  A decoration change remeasures the lines it touches and
no others, and a window that changes width remeasures everything."
  (list wrap-width
        (coerce contents 'list)
        (loop for decoration in (base:line-decoration-list
                                 (base:buffer record) line-number)
              collect (list (base:decoration-start-line decoration)
                            (base:decoration-start-column decoration)
                            (base:decoration-end-line decoration)
                            (base:decoration-end-column decoration)
                            (base:decoration-attributes decoration)))))

;;; The blank space the text keeps from its pane's left and right edges.  Without
;;; it the caret before column 0 is drawn against the pane's edge and a wrapped
;;; line ends against the scrollbar.  Drawing and the whole layout protocol (wrap
;;; width, hit testing, caret geometry) go through this one number, so the text and
;;; the position reports cannot drift apart.
(defparameter *text-margin* (round (* 6 clim-base:*ui-scale*)))

(defun line-inset (stream)
  "Where the text of a line starts, measured from the pane's left edge: the
margin.  Drawing, the whole layout protocol and the caret geometry all ask this
one function, so they cannot drift apart."
  (declare (ignore stream))
  *text-margin*)

(defun line-placeholder (stream)
  "The empty-buffer placeholder of the view on STREAM, or NIL when it has none.

Drawn in grey on the first line while the buffer is empty; decoration only (see
EIKONAL.CLIM.VIEW's %PLACEHOLDER)."
  (let ((view (eikonal.clim:stream-default-view stream)))
    (and (typep view 'clim-base:eikonal.clim.view)
         (clim-base:view-placeholder view))))

(defun pane-viewport-width (pane)
  "How wide the pane's visible area is, in pixels, or NIL when it is not laid
out yet.  This reads the pane, so it is only called from the redisplay (see
UPDATE-VIEW below), never from a command."
  (let ((width (ignore-errors
                (eikonal.clim:with-bounding-rectangle* (x1 y1 x2 y2)
                    (eikonal.clim:pane-viewport-region pane)
                  (declare (ignore x1 y1))
                  (- x2 x1)))))
    (when (and (realp width) (> width 32))
      width)))

(defun line-wrap-width (record stream)
  "The width LINE-LAYOUT-FOR wraps to: what the view last took from its pane's
viewport.  NIL means no wrapping (a pane that has not been laid out yet, or a
caller that never set it)."
  (declare (ignore record))
  (let ((view (eikonal.clim:stream-default-view stream)))
    (when (typep view 'clim-base:eikonal.clim.view)
      (clim-base:view-wrap-width view))))

(defun item-width-in-segment (segment index)
  "The width of the item at INDEX inside SEGMENT.  An object is one item wide, so
its segment's width is the answer; a text run keeps the measured width of every
item in its offsets."
  (if (eq (segment-kind segment) :object)
      (segment-width segment)
      (let ((offset (- index (segment-start segment))))
        (- (aref (segment-offsets segment) (1+ offset))
           (aref (segment-offsets segment) offset)))))

(defun blank-item-p (contents index)
  "True when the item at INDEX is a space or a tab, i.e. a place where a row may
end without moving the item to the next row."
  (let ((item (aref contents index)))
    (and (characterp item) (edit:whitespacep item))))

(defun split-segment (segment first last x)
  "A copy of SEGMENT covering items [FIRST, LAST), whose left edge is X.  Only
called for split points the layout agreed on, so a text segment with one
character per item (everything except the printed-representation fallback of
ITEM-STRING) can be cut exactly."
  (when (eq (segment-kind segment) :object)
    ;; An object is never cut: it is one item, and its width is its own.
    (return-from split-segment
      (%make-segment :kind :object :start first :end last :x x
                     :width (segment-width segment)
                     :ascent (segment-ascent segment)
                     :descent (segment-descent segment)
                     :object (segment-object segment))))
  (let* ((base (segment-start segment))
         (offsets (segment-offsets segment))
         (count (- last first))
         (new-offsets (make-array (1+ count)))
         (one-character-per-item-p
           (= (length (segment-string segment)) (- (segment-end segment) base))))
    (loop for k from 0 to count
          do (setf (aref new-offsets k)
                   (- (aref offsets (+ (- first base) k))
                      (aref offsets (- first base)))))
    (%make-segment :kind (segment-kind segment)
                   :start first :end last :x x
                   :width (aref new-offsets count)
                   :ascent (segment-ascent segment)
                   :descent (segment-descent segment)
                   :string (if one-character-per-item-p
                               (subseq (segment-string segment)
                                       (- first base) (- last base))
                               (segment-string segment))
                   :offsets new-offsets
                   :style (segment-style segment)
                   :ink (segment-ink segment)
                   :background (segment-background segment)
                   :presentation (segment-presentation segment)
                   :object (segment-object segment))))

(defun row-width-of (segments)
  (if (null segments)
      0
      (let ((last (car (last segments))))
        (+ (segment-x last) (segment-width last)))))

(defun make-row (segments start end)
  (let ((ascent 0) (descent 0))
    (dolist (segment segments)
      (setf ascent (max ascent (segment-ascent segment))
            descent (max descent (segment-descent segment))))
    (%make-row segments (row-width-of segments) ascent descent start end)))

(defun item-widths (segments count)
  "A vector with the width of every item of the line, taken from its segments."
  (let ((widths (make-array count :initial-element 0)))
    (dolist (segment segments)
      (if (eq (segment-kind segment) :object)
          (setf (aref widths (segment-start segment)) (segment-width segment))
          (loop for index from (segment-start segment) below (segment-end segment)
                do (setf (aref widths index)
                         (item-width-in-segment segment index)))))
    widths))

(defun last-blank-before (contents start end)
  "The index of the last blank item in [START, END), or NIL."
  (loop for index from (1- end) downto start
        when (blank-item-p contents index)
          return index))

(defun line-row-ranges (segments contents wrap-width)
  "The item range of every display row of the line.  A row is filled greedily;
then, if it broke in the middle of a word, the word moves to the next row, which
is how a line breaks at a blank instead of in the middle of a word.  A single
item wider than the row gets the row to itself."
  (let* ((count (length contents))
         (widths (item-widths segments count))
         (ranges '()))
    (loop with start = 0
          while (< start count)
          do (let ((end start)
                   (x 0))
               (loop while (and (< end count)
                                (or (zerop x)
                                    (<= (+ x (aref widths end)) wrap-width)
                                    (blank-item-p contents end)))
                     do (incf x (aref widths end))
                        (incf end))
               ;; Break after the last blank rather than inside a word, unless
               ;; the row is all one word (then there is nothing to move back).
               (let ((blank (and (< end count)
                                 (last-blank-before contents start end))))
                 (when (and blank (> blank start))
                   (setf end (1+ blank))))
               (when (= end start)
                 (setf end (1+ start)))
               (push (cons start end) ranges)
               (setf start end))
          finally (return (nreverse ranges)))))

(defun slice-segments (segments start end)
  "The portions of SEGMENTS covering items [START, END), with their x counted
from the row's left edge."
  (let ((portions '())
        (x 0))
    (dolist (segment segments)
      (when (< (segment-start segment) end)
        (let ((from (max start (segment-start segment)))
              (to (min end (segment-end segment))))
          (when (< from to)
            (let ((portion (split-segment segment from to x)))
              (push portion portions)
              (incf x (segment-width portion)))))))
    (nreverse portions)))

(defun wrap-segments (segments contents wrap-width)
  "SEGMENTS of one line, split into display rows of at most WRAP-WIDTH pixels."
  (if (or (null segments) (null wrap-width) (<= wrap-width 0))
      (list (make-row segments 0 (length contents)))
      (loop for (start . end) in (line-row-ranges segments contents wrap-width)
            collect (make-row (slice-segments segments start end) start end))))

(defun compute-line-layout (record stream line-number contents key wrap-width)
  (let* ((buffer (base:buffer record))
         (decorations (base:line-decoration-list buffer line-number))
         (default-style (line-text-style record stream line-number contents))
         (default-ink (default-text-ink))
         (item-count (length contents))
         (segments '())
         (x 0)
         (line-ascent 0)
         (line-descent 0)
         ;; the run being collected
         (run-start 0)
         (run-style nil)
         (run-ink nil)
         (run-background nil)
         (run-presentation nil)
         (run-items '())                ; reversed strings
         (run-widths '())               ; reversed widths
         (run-width 0))
    (labels ((flush-run (end)
               (when run-items
                 (let* ((strings (nreverse run-items))
                        (widths (nreverse run-widths))
                        (ascent (eikonal.clim:text-style-ascent run-style stream))
                        (descent (eikonal.clim:text-style-descent run-style stream))
                        (offsets (make-array (1+ (length widths))
                                             :initial-element 0)))
                   (loop for width in widths
                         for index from 1
                         do (setf (aref offsets index)
                                  (+ (aref offsets (1- index)) width)))
                   (push (%make-segment :kind :text
                                        :start run-start :end end
                                        :x x :width run-width
                                        :ascent ascent :descent descent
                                        :string (apply #'concatenate 'string
                                                       strings)
                                        :offsets offsets
                                        :style run-style :ink run-ink
                                        :background run-background
                                        :presentation run-presentation)
                         segments)
                   (incf x run-width)
                   (setf line-ascent (max line-ascent ascent)
                         line-descent (max line-descent descent))
                   (setf run-items '() run-widths '() run-width 0)))))
      (loop for index from 0 below item-count
            for item = (aref contents index)
            for attributes = (base:decoration-attributes-at
                              decorations line-number index)
            ;; A decoration may name a face instead of resolving colors itself
            ;; (Markdown uses this so a theme switch changes it live).  The face
            ;; supplies whatever it knows; the line's defaults fill the rest.
            for face = (getf attributes :face)
            for style = (or (getf attributes :text-style)
                            (and face
                                 (ignore-errors
                                   (theme:face-text-style face default-style)))
                            default-style)
            for ink = (or (getf attributes :ink)
                          (and face
                               (ignore-errors
                                 (theme:face-ink face :foreground nil)))
                          default-ink)
            for background = (or (getf attributes :background-ink)
                                 (and face
                                      (ignore-errors
                                        (theme:face-background-ink face nil))))
            for presentation = (getf attributes :presentation)
            do (cond
                 ((clim-base:inline-object-p item)
                  (flush-run index)
                  (multiple-value-bind (width ascent descent)
                      (clim-base:inline-object-metrics item stream)
                    (push (%make-segment :kind :object
                                         :start index :end (1+ index)
                                         :x x :width width
                                         :ascent ascent :descent descent
                                         :object item)
                          segments)
                    (incf x width)
                    (setf line-ascent (max line-ascent ascent)
                          line-descent (max line-descent descent)))
                  (setf run-start (1+ index)))
                 (t
                  (unless (and run-items (equal style run-style)
                               (equal ink run-ink)
                               (equal background run-background)
                               (eq presentation run-presentation))
                    (flush-run index)
                    (setf run-start index run-style style run-ink ink
                          run-background background
                          run-presentation presentation))
                  (let ((text (item-string item)))
                    (push text run-items)
                    (let ((width (text-width stream text style ink)))
                      (push width run-widths)
                      (incf run-width width))))))
      (flush-run item-count))
    (let* ((segments (nreverse segments))
           (rows (if (null segments)
                     ;; An empty line is still a line: it has no segment to measure,
                     ;; but the height it takes is the font's, not zero.  Making a row
                     ;; out of no segments gave ascent and descent 0, so the line's box
                     ;; was 0 high and the cursor block drawn in it had no height either -
                     ;; the caret was invisible until the first character was typed
                     ;; (measured: clicking into an empty buffer showed no cursor).
                     ;; An empty line therefore takes this line's default text style.
                     ;; Lines with content keep the maxima over their own segments.
                     (list (%make-row '() 0
                                      (eikonal.clim:text-style-ascent default-style stream)
                                      (eikonal.clim:text-style-descent default-style stream)
                                      0 (length contents)))
                     (wrap-segments segments contents wrap-width))))
      (%make-line-layout rows
                         segments
                         (loop for row in rows maximize (row-width row)
                               into widest finally (return (or widest 0)))
                         (loop for row in rows
                               sum (+ (row-ascent row) (row-descent row))
                               into height finally (return height))
                         key))))

(defun line-layout-for (record stream line-number contents)
  "The layout of LINE-NUMBER, cached under its key (items, decorations and the
width the pane wraps to)."
  (let* ((table (metric-table record))
         (wrap-width (line-wrap-width record stream))
         (key (compute-line-layout-key record line-number contents wrap-width))
         (cached (gethash line-number table)))
    (if (and cached (equal (car cached) key))
        (cdr cached)
        (let ((layout (compute-line-layout record stream line-number contents
                                           key wrap-width)))
          (setf (gethash line-number table) (cons key layout))
          ;; This line has been measured again, and it may have come out a
          ;; different height.  Every line below it then sits at a top that was
          ;; accumulated from the old height, and METRIC-HEIGHTS still reports
          ;; the old height, so a redraw would clear each line's box in one place
          ;; and draw its rows in another - which is how a line's text, and the
          ;; cursor block over it, ends up half erased.  Forget the measurement
          ;; from here down and let it be taken again from this layout.
          ;;
          ;; Only for a line that is already in the table: ENSURE-LAYOUT
          ;; measures forward and calls this for line N while METRIC-COUNT is
          ;; still N, so this cannot fire from inside that loop.
          (when (and (< line-number (metric-count record))
                     (/= (aref (metric-heights record) line-number)
                         (line-layout-height layout)))
            ;; The line's height changed, so the rows below have moved; their
            ;; measurements are still good (their keys did not change), only
            ;; their tops are wrong - hence TOPS.
            (invalidate-layout-tops record line-number))
          layout))))

(defun invalidate-layout-tops (record &optional (from 0))
  "Forget the cumulative layout of FROM and below - the TOPS, HEIGHTS and
WIDTHS, which a changed line can move or resize for everything below it - but
KEEP every line's measured layout in METRIC-TABLE.

The table is keyed by what a line's layout depends on (its items, the
decorations over it and the width it wraps to), so when ENSURE-LAYOUT walks the
tail again after a truncation, LINE-LAYOUT-FOR finds each line whose key still
matches and reuses its layout: the tops are recomputed, the lines are not
measured again.  A line that really changed has a different key and is measured
again, exactly once.  This is the variant the redisplay uses - the analyzer
moving lines between its prefix and suffix (PUSH-TO-PREFIX / POP-FROM-PREFIX),
the height-change hook in LINE-LAYOUT-FOR, and a decoration change - so that an
edit near the top of a file costs one line's measuring, not the whole buffer's.

Only the layouts of lines the buffer no longer has are dropped: those can never
be looked up again, so keeping them would just be a leak."
  (let ((count (min (metric-count record) (max 0 from))))
    (setf (metric-count record) count
          (fill-pointer (metric-tops record)) count
          (fill-pointer (metric-heights record)) count
          (fill-pointer (metric-widths record)) count
          (metric-max-width record) nil)
    (let ((table (metric-table record))
          (live (ignore-errors
                  (eikonal.cluffer:line-count (base:buffer record)))))
      (when live
        ;; 只有缓冲区变短（或第一次）才可能有过期行；行数不变/变长时整表扫描
        ;; 一条也删不掉，却会被每次按键调用，退化成 O(N²)。
        (let ((previous (metric-live record)))
          (when (or (null previous) (> previous live))
            (loop for line-number being the hash-keys of table
                  when (>= line-number live)
                    do (remhash line-number table)))
          (setf (metric-live record) live))))
  (let ((painted (painted-heights record)))
    (loop for line-number being the hash-keys of painted
          when (>= line-number from)
            do (remhash line-number painted)))))

(defun invalidate-layout (record &optional (from 0))
  "Forget the measured layout of FROM and below, keeping everything above it.
An extension that changes a line's text style must call this with the first
line it changed (or with 0 to throw the whole thing away).

This drops the lines' measured layouts themselves, because a TEXT STYLE is not
part of a layout's key (see COMPUTE-LINE-LAYOUT-KEY): a caller that changed one
has no other way to make the line be measured again.

When it is only a line's CONTENTS that changed - which is what an edit does -
the redisplay uses INVALIDATE-LAYOUT-TOPS instead.  Contents ARE part of the
key, so the unchanged lines below keep their measurements and only the tops
have to be recomputed.  Calling this entry point on every edit is what used to
make an edit near the top of a file re-measure the WHOLE buffer on every
keystroke: CHANGE-SPACE-REQUIREMENTS forces the total height and width through
BOUNDING-RECTANGLE* on every redisplay, so every line below the edit was
measured afresh.  Measured: a 1600-line buffer cost ~865ms per keystroke at the
top of the file and ~217ms at 400 lines, essentially all of it font queries for
lines that had not changed."
  (invalidate-layout-tops record from)
  ;; The layouts this entry point is responsible for dropping: everything from
  ;; the truncated line number down.
  (let ((table (metric-table record))
        (count (min (metric-count record) (max 0 from))))
    (loop for line-number being the hash-keys of table
          when (>= line-number count)
            do (remhash line-number table)))
  record)

(defun ensure-layout (record stream line-number)
  "Measure every line up to LINE-NUMBER that has not been measured yet."
  (when (or (minusp line-number) (>= (metric-count record) (1+ line-number)))
    (return-from ensure-layout))
  ;; LINE-LAYOUT-FOR reads the line's contents from the analyzer, which only
  ;; knows the lines in its prefix.
  (adjust-for-rendering record line-number)
  (loop with prefix = (fundamental-syntax:prefix record)
        for entry in (nthcdr (metric-count record) (reverse prefix))
        for n from (metric-count record)
        for contents = (fundamental-syntax:contents entry)
        for layout = (line-layout-for record stream n contents)
        for top = (if (zerop n)
                      0
                      (+ (aref (metric-tops record) (1- n))
                         (aref (metric-heights record) (1- n))))
        do (vector-push-extend top (metric-tops record))
           (vector-push-extend (line-layout-height layout)
                               (metric-heights record))
           (vector-push-extend (line-layout-width layout)
                               (metric-widths record))
           (setf (metric-count record) (1+ n))
           (setf (metric-max-width record) nil)))

(defun layout-height (record stream)
  (let ((line-count (line-count record)))
    (if (zerop line-count)
        0
        (progn
          (ensure-layout record stream (1- line-count))
          (let ((count (metric-count record)))
            (if (zerop count)
                0
                (+ (aref (metric-tops record) (1- count))
                   (aref (metric-heights record) (1- count)))))))))

(defun layout-max-width (record stream)
  (or (metric-max-width record)
      (progn
        (let ((line-count (line-count record)))
          (unless (zerop line-count)
            (ensure-layout record stream (1- line-count))))
        (setf (metric-max-width record)
              (loop for n from 0 below (metric-count record)
                    maximize (aref (metric-widths record) n) into widest
                    finally (return (or widest 0)))))))

(defun line-top-of (record stream line-number)
  (ensure-layout record stream line-number)
  (let ((count (metric-count record)))
    (cond ((zerop count) 0)
          ((< line-number count) (aref (metric-tops record) line-number))
          ;; Past the end of the buffer: below the last line.
          (t (+ (aref (metric-tops record) (1- count))
                (aref (metric-heights record) (1- count)))))))

(defun line-height-of (record stream line-number)
  (ensure-layout record stream line-number)
  (let ((count (metric-count record)))
    (if (< line-number count)
        (aref (metric-heights record) line-number)
        (eikonal.clim:text-style-height (eikonal.clim:medium-text-style stream) stream))))

(defun visible-region (pane)
  "The part of PANE the viewport currently shows, in PANE's own coordinates.

Drawing happens in the pane's coordinates - LINE-TOP-OF is a Y from the top of
line 0 - so this is the Y range of the buffer that is on screen, and scrolling
moves it.  PANE-VIEWPORT-REGION on the pane untransforms the viewport's box
through the scroll translation, which is what makes the range follow the scroll.

Asking the pane's PARENT instead - the viewport pane itself - returns that pane's
own region: PANE-VIEWPORT-REGION finds no enclosing viewport and falls back to
(SHEET-REGION viewport), a fixed box starting at 0.  The visible lines then always
begin at line 0 however far the view is scrolled."
  (eikonal.clim:pane-viewport-region pane))

(defvar *painted-scroll* (make-hash-table :test #'eq)
  "For each text pane, the scroll offset its picture is known to show.

SCROLL-PANE-PIXELS may only move the picture by the distance the pane has moved
SINCE that offset.  Everything that paints through the ordinary protocol (which
draws the whole viewport again at whatever offset it is at) resets this, so the
two can never drift apart.")

(defvar *scroll-in-progress* nil
  "True while a scroll is being handled.  A scroll can start another one - the
cursor being pulled back into view - and that inner scroll must suppress its
repaint too, so that nothing repaints until the outermost call has moved the whole
picture.")

(defun pane-scroll-y (pane)
  "How far down PANE is scrolled: the Y its viewport's top edge sits at, so it
grows as the view moves down the buffer.  Zero when PANE has no viewport.

Deliberately not rounded.  The pane's device origin is fractional, so a scroll of
a whole number of pixels is not the same as a whole number of pixels of scroll,
and rounding it here would move the picture a fraction of a pixel away from where
the text itself is drawn."
  (let ((viewport (eikonal.clim:pane-viewport pane)))
    (if (null viewport)
        0
        (nth-value 1
                   (eikonal.clim:untransform-position
                    (eikonal.clim:sheet-delta-transformation pane viewport)
                    0 0)))))

(defun scroll-trusted-p (pane history medium)
  "Whether PANE's pixels are a whole picture of the buffer at the offset the pane
is scrolled to right now - the only state in which moving them is sound."
  (multiple-value-bind (left top right bottom)
      (eikonal.clim:bounding-rectangle* (visible-region pane))
    (declare (ignore left top bottom))
    (and (eql (gethash pane *painted-scroll*) (pane-scroll-y pane))
         (eql (painted-width history) right)
         (eql (painted-style history) (eikonal.clim:medium-text-style medium)))))

(defun shift-pane-pixels (pane delta)
  "Move everything drawn in PANE DELTA pixels up (down when DELTA is negative),
leaving one edge strip blank.

The copy is written in PANE's own coordinates, and that is what makes it a pixel
move: the pane sits inside a viewport, so the same Y maps to a different device
row before and after the scroll, and MEDIUM-COPY-AREA transforms both ends with
the pane's current transformation - the difference between them is exactly the
rows the pane moved by.

The strip is grown by one pixel on the side the content came from, so that the
sub-pixel remainder a whole-pixel copy cannot represent is drawn again instead of
being left behind.

Returns the strip that has to be drawn again, as (values Y1 Y2) in PANE
coordinates, or NIL when there is nothing to move (no scroll at all, or a scroll
of a whole viewport)."
  (let ((medium (eikonal.clim:sheet-medium pane)))
    (multiple-value-bind (left top right bottom)
        (eikonal.clim:bounding-rectangle* (visible-region pane))
      (let* ((height (- bottom top))
             (shift (abs delta))
             (width (- right left)))
        (when (or (zerop shift) (>= shift height))
          (return-from shift-pane-pixels nil))
        (if (plusp delta)
            ;; Content moved up: what was at [TOP + SHIFT, BOTTOM) now shows at
            ;; [TOP, BOTTOM - SHIFT), and the bottom SHIFT rows are blank.
            (progn
              (eikonal.clim:medium-copy-area medium left (+ top shift)
                                             width (- height shift)
                                             medium left top)
              (values (max top (- bottom shift 1)) bottom))
            ;; Content moved down: what was at [TOP, BOTTOM - SHIFT) now shows at
            ;; [TOP + SHIFT, BOTTOM), and the top SHIFT rows are blank.
            (progn
              (eikonal.clim:medium-copy-area medium left top
                                             width (- height shift)
                                             medium left (+ top shift))
              (values top (min bottom (+ top shift 1)))))))))

(defun scroll-pane-pixels (pane history delta)
  "Move PANE's picture by DELTA pixels and draw only the rows that scrolled in.
Returns NIL when there was nothing to move and the caller has to repaint."
  (multiple-value-bind (left top right bottom)
      (eikonal.clim:bounding-rectangle* (visible-region pane))
    (declare (ignore bottom))
    (multiple-value-bind (strip-y1 strip-y2) (shift-pane-pixels pane delta)
      (when strip-y1
        (setf (gethash pane *painted-scroll*) (pane-scroll-y pane))
        ;; The replay compares the first visible line against the one it last
        ;; painted, and the scroll changed it: without this it would take the
        ;; scroll for a reason to throw the moved picture away and draw it all
        ;; again.
        (setf (painted-top history) (line-at-y history pane (max 0 top)))
        ;; A row that scrolled in may still have a fingerprint from the last time
        ;; it was on screen.  Nothing moved those pixels, so the replay would
        ;; skip them and leave the strip blank; drop them and it draws them.
        (multiple-value-bind (first last)
            (region-line-range
             history pane
             (eikonal.clim:make-bounding-rectangle left strip-y1 right strip-y2))
          (forget-painted-lines history first last))
        (eikonal.clim:replay history pane)
        t))))

(defun line-at-y (record stream y)
  "The line whose box contains the pixel Y.  Fills the layout in as far as Y
needs; a bounded scan, since the lines above Y have to be measured anyway."
  (let ((line-count (line-count record)))
    (if (or (zerop line-count) (<= y 0))
        0
        (loop for n from 0
              do (ensure-layout record stream n)
                 (let ((count (metric-count record)))
                   (cond ((>= n count) (return (1- count)))
                         ((< y (+ (aref (metric-tops record) n)
                                  (aref (metric-heights record) n)))
                          (return n))))))))

(defun region-line-range (analyzer stream region)
  "The lines whose boxes meet REGION, in the pane's coordinates, as FIRST and
LAST inclusive - or NIL when the buffer has no lines.

A repaint can cover only part of the viewport, and then only the lines under that
part were wiped.  Intersecting with the visible region first keeps the range
inside what is on screen, and LINE-AT-Y turns the pixel range into line numbers
through the same measured layout the drawing uses, so a wrapped or tall line is
counted once."
  (let ((line-count (line-count analyzer)))
    (when (plusp line-count)
      (multiple-value-bind (left top right bottom)
          (eikonal.clim:bounding-rectangle*
           (eikonal.clim:region-intersection region (visible-region stream)))
        (declare (ignore left right))
        (values (line-at-y analyzer stream (max 0 top))
                (min (line-at-y analyzer stream (max 0 (1- bottom)))
                     (1- line-count)))))))

(defun contents-of-line (record line-number)
  "The item vector of LINE-NUMBER, or NIL when the buffer has fewer lines."
  (adjust-for-rendering record line-number)
  (loop with prefix = (fundamental-syntax:prefix record)
        for entry in prefix
        for n = (1- (fundamental-syntax:list-length entry))
        until (< n line-number)
        when (= n line-number)
          do (return (fundamental-syntax:contents entry))))

(defun segment-of-item (segments item-index)
  "The segment of SEGMENTS that contains ITEM-INDEX."
  (find-if (lambda (segment)
             (and (<= (segment-start segment) item-index)
                  (< item-index (segment-end segment))))
           segments))

(defun row-of-item (layout item-index)
  "The display row of LAYOUT that shows ITEM-INDEX."
  (find-if (lambda (row)
             (and (<= (row-start row) item-index)
                  (< item-index (row-end row))))
           (line-layout-rows layout)))

(defun row-top-in-layout (layout row)
  "Y of ROW's top edge, relative to the line's top edge."
  (loop for current in (line-layout-rows layout)
        until (eq current row)
        sum (+ (row-ascent current) (row-descent current)) into y
        finally (return y)))

(defun row-at-y-in-layout (layout y)
  "The display row of LAYOUT whose box contains Y (relative to the line)."
  (loop with top = 0
        for row in (line-layout-rows layout)
        for height = (+ (row-ascent row) (row-descent row))
        when (< y (+ top height))
          return row
        do (incf top height)
        finally (return (car (last (line-layout-rows layout))))))

(defun item-x-in-row (row item-index)
  "X of ITEM-INDEX relative to ROW's left edge."
  (let ((segment (segment-of-item (row-segments row) item-index)))
    (cond ((null segment) (row-width row))
          ((eq (segment-kind segment) :object) (segment-x segment))
          (t (+ (segment-x segment)
                (aref (segment-offsets segment)
                      (- item-index (segment-start segment))))))))

(defun caret-position-in-layout (layout column)
  "Where a caret before item COLUMN is, relative to the line's top-left, as
(values x y ascent descent).  X is relative to the caret's row."
  (let* ((rows (line-layout-rows layout))
         (row (or (row-of-item layout column)
                  ;; past the end of the line: the last row, after its text
                  (car (last rows)))))
    (if (null row)
        (values 0 0 0 0)
        (values (item-x-in-row row column)
                (row-top-in-layout layout row)
                (row-ascent row)
                (row-descent row)))))

(defun item-at-x-in-row (row contents x)
  "The item index of ROW whose segment contains the pixel X, which is relative to
the row's left edge.  Inside a text run, binary search over the measured item
offsets; on an object, the left half selects the object and the right half the
position after it."
  (let* ((segments (row-segments row))
         (segment (find-if (lambda (segment)
                             (and (<= (segment-x segment) x)
                                  (< x (+ (segment-x segment)
                                          (segment-width segment)))))
                           segments)))
    (cond ((null segments) (row-start row))
          ((null segment) (row-end row))
          ((eq (segment-kind segment) :object)
           (if (< x (+ (segment-x segment) (/ (segment-width segment) 2)))
               (segment-start segment)
               (segment-end segment)))
          (t
           (let ((offsets (segment-offsets segment)))
             (loop with low = 0
                   with high = (1- (length offsets))
                   while (< low high)
                   for middle = (ceiling (+ low high) 2)
                   do (if (<= (+ (segment-x segment) (aref offsets middle)) x)
                          (setf low middle)
                          (setf high (1- middle)))
                   finally (return (+ (segment-start segment) low))))))))

(defun column-x-of (record stream line-number contents column)
  "X of a caret before COLUMN, in the pane's coordinates."
  (let ((row-relative
         (caret-position-in-layout (line-layout-for record stream line-number contents)
                                   column)))
    (+ (line-inset stream) row-relative)))

(defun column-at-x-of (record stream line-number contents x &optional y)
  "The item index of LINE-NUMBER at the pixel (X, Y); Y picks the display row,
X the item in it."
  (let* ((layout (line-layout-for record stream line-number contents))
         (row (if (null (line-layout-rows layout))
                  nil
                  (if (null y)
                      (first (line-layout-rows layout))
                      (row-at-y-in-layout layout y)))))
    (if (null row)
        0
        (item-at-x-in-row row contents (max 0 (- x (line-inset stream)))))))

;;; The fundamental view answers the layout protocol with the measured layout.

(defmethod clim-base:view-line-top ((view fundamental-view) line-number)
  (line-top-of (clim-base:output-history view) (clim-base:view-stream view)
               line-number))

(defmethod clim-base:view-line-height ((view fundamental-view) line-number)
  (line-height-of (clim-base:output-history view) (clim-base:view-stream view)
                  line-number))

(defmethod clim-base:view-line-width ((view fundamental-view) line-number)
  (let* ((record (clim-base:output-history view))
         (stream (clim-base:view-stream view))
         (contents (contents-of-line record line-number)))
    (if (null contents)
        0
        (line-layout-width
         (line-layout-for record stream line-number contents)))))

(defmethod clim-base:view-layout-height ((view fundamental-view))
  (layout-height (clim-base:output-history view) (clim-base:view-stream view)))

(defmethod clim-base:view-layout-width ((view fundamental-view))
  (layout-max-width (clim-base:output-history view) (clim-base:view-stream view)))

(defmethod clim-base:view-line-at-y ((view fundamental-view) y)
  (line-at-y (clim-base:output-history view) (clim-base:view-stream view) y))

(defmethod clim-base:view-column-x
    ((view fundamental-view) line-number column)
  (let* ((record (clim-base:output-history view))
         (contents (contents-of-line record line-number)))
    (if (null contents)
        0
        (column-x-of record (clim-base:view-stream view) line-number
                     contents column))))

(defmethod clim-base:view-column-at-x
    ((view fundamental-view) line-number x)
  "The item at X on LINE-NUMBER.  With wrapping, a line has several rows and the
row is only known from Y, so this answers for the line's first row; anything that
has a Y (pointer events) should call VIEW-POSITION-AT-PIXEL instead."
  (let* ((record (clim-base:output-history view))
         (contents (contents-of-line record line-number)))
    (if (null contents)
        0
        (column-at-x-of record (clim-base:view-stream view) line-number
                        contents x))))

(defmethod clim-base:view-position-at-pixel ((view fundamental-view) x y)
  "The (line, item) at the pixel (X, Y), row by row: the line from Y, the row
inside it from Y, and the item from X inside that row."
  (let* ((record (clim-base:output-history view))
         (stream (clim-base:view-stream view))
         (line-number (line-at-y record stream y))
         (contents (contents-of-line record line-number))
         (layout (and contents
                      (line-layout-for record stream line-number contents))))
    (if (null layout)
        (values line-number 0)
        (values line-number
                (column-at-x-of record stream line-number contents x
                                (- y (line-top-of record stream line-number)))))))

(defmethod clim-base:view-inline-object-at-pixel ((view fundamental-view) x y)
  "The inline object under (X, Y), with the click's local offset inside it.

The object's segment knows its own box and ascent, so this needs neither a
presentation record nor the object to remember where it was drawn.  The click
must be strictly inside the object's box: a click in the margin or in text
answers NIL and the normal click handling moves the caret."
  (let* ((record (clim-base:output-history view))
         (stream (clim-base:view-stream view))
         (line-number (line-at-y record stream y))
         (contents (contents-of-line record line-number))
         (layout (and contents
                      (line-layout-for record stream line-number contents))))
    (if (null layout)
        (values nil line-number nil nil nil)
        (let* ((line-top (line-top-of record stream line-number))
               (row (row-at-y-in-layout layout (- y line-top)))
               (segments (and row (row-segments row)))
               (relative-x (- x (line-inset stream))))
          (dolist (segment segments (values nil line-number nil nil nil))
            (when (and (eq (segment-kind segment) :object)
                       (<= (segment-x segment) relative-x)
                       (< relative-x (+ (segment-x segment)
                                        (segment-width segment))))
              (let* ((baseline (+ line-top
                                  (row-top-in-layout layout row)
                                  (row-ascent row)))
                     (top (- baseline (segment-ascent segment))))
                (return-from clim-base:view-inline-object-at-pixel
                  (values (segment-object segment)
                          line-number
                          (segment-start segment)
                          (- relative-x (segment-x segment))
                          (- y top))))))))))

(defmethod clim-base:view-position-pixels
    ((view fundamental-view) line-number column)
  "The caret before COLUMN as (values x y ascent descent), where X is a pane
coordinate - the margin is already in it - and Y is relative to LINE-NUMBER's
top."
  (let* ((record (clim-base:output-history view))
         (stream (clim-base:view-stream view))
         (contents (contents-of-line record line-number)))
    (if (null contents)
        (values 0 0 0 0)
        (multiple-value-bind (x y ascent descent)
            (caret-position-in-layout
             (line-layout-for record stream line-number contents)
             column)
          (values (+ (line-inset stream) x) y ascent descent)))))

(defgeneric draw-line (pane analyzer contents line-number))

(defun line-caret-style (layout)
  "The text style a caret past the end of the line should use: the last
segment's on the line's last row."
  (let* ((rows (line-layout-rows layout))
         (row (car (last rows)))
         (segments (and row (row-segments row)))
         (segment (car (last segments))))
    (and segment (segment-style segment))))

(defun caret-ink ()
  "The ink the block caret is filled with, from the theme's `cursor' face.

The default falls back to the same soft blue the editor used before themes:
filled at full strength a pure blue read as a heavy bar beside the chat input's
card (user 2026-10-19 asked for \"颜色稍微淡一点\")."
  (or (ignore-errors (theme:face-ink :cursor :background nil))
      (eikonal.clim:make-rgb-color 0.28 0.47 1.00)))

(defun caret-foreground-ink ()
  "The ink of the character under the block caret (reverse video)."
  (or (ignore-errors (theme:face-ink :cursor :foreground nil))
      eikonal.clim:+white+))

(defun caret-block-insets (ascent descent)
  "How far the caret block is pulled in from the line box, as (values TOP BOTTOM).

The block used to span the whole line box (ASCENT + DESCENT).  At the first line
of the chat input that put its top edge flush against the composer's border, and
38 pixels of solid blue next to a 26 pixel font read as too tall (user
2026-10-19 asked for \"高度稍微低一点\").  A share of the line height keeps the
proportions right at every UI scale."
  (let ((height (+ ascent descent)))
    (values (round (* height 0.10))
            (round (* height 0.05)))))

(defun draw-cursor (pane x y ascent descent width &optional item segment)
  "Draw point the way Emacs draws it: a solid block over most of the character
cell (Emacs' `box' cursor), with the character under it redrawn in the pane's
background ink -- reverse video.

Y is the baseline of the line, so the line box around it is ASCENT above the
baseline and DESCENT below it.  The block is pulled in a little at the top and
the bottom (see CARET-BLOCK-INSETS); the inset is small enough that the glyph
under point stays inside it.  Drawing it from (- Y HEIGHT) to Y - where HEIGHT
is ASCENT + DESCENT - put the whole block one DESCENT too high (6 pixels at
size 26).

WIDTH is the cell's width: the item under point, or a space at the end of the
line.  ITEM is the character under point, when there is one.  SEGMENT, when
given, is the one it was drawn in, so the reverse-video copy keeps its text
style instead of whatever was drawn last."
  (multiple-value-bind (top-inset bottom-inset)
      (caret-block-insets ascent descent)
    (eikonal.clim:draw-rectangle* pane
                                  x (+ (- y ascent) top-inset)
                                  (+ x width) (- (+ y descent) bottom-inset)
                                  :filled t :ink (caret-ink)))
  (when (characterp item)
    (flet ((reverse-video ()
             (eikonal.clim:with-drawing-options (pane :ink (caret-foreground-ink))
               (eikonal.clim:draw-text* pane (string item) x y))))
      (if segment
          (eikonal.clim:with-drawing-options (pane :text-style (segment-style segment))
            (reverse-video))
          (reverse-video)))))

(defun pane-text-editing (pane)
  "The composition (\"preedit\") the input method is editing in PANE, and the
position of the input method's own cursor within it, as (VALUES TEXT CARET).

The backend reports it while the user composes (see NOTE-TEXT-EDITING in CLIM):
SDL2 does not draw the composition itself, so the pane has to.  A backend without
an input method - or one which draws the composition on its own - reports
nothing, so this is NIL.  Reading must never break a redraw, hence the IGNORE-ERRORS
(the same reason NOTE-CARET-POSITION has one)."
  (ignore-errors
    (let ((port (eikonal.clim:port pane)))
      (when port
        (eikonal.clim:text-editing-state port pane)))))

(defun draw-text-editing (pane x baseline ascent descent text caret
                          &optional style segment)
  "Draw the composition TEXT at the text cursor (X, BASELINE), with the input
method's own cursor at CARET characters into it.

The composition stands where the text is about to be inserted - at the cursor,
over the text that follows it - in the style of the item at the cursor and
underlined, so it reads as \"not in the buffer yet\".  STYLE is the caret's
segment style (a heading or a code block has its own); SEGMENT is passed to
DRAW-CURSOR so the reverse-video glyph keeps the same font.  The rest of the line
is not moved out of the way: the layout would have to be re-measured for that,
and accepting the candidate inserts the text for real anyway."
  (let* ((text-style (or style (eikonal.clim:medium-text-style pane)))
         (caret (min (max 0 caret) (length text)))
         (caret-item (and (< caret (length text)) (char text caret))))
    (eikonal.clim:with-drawing-options (pane :text-style text-style)
      (let ((caret-x (+ x (if (plusp caret)
                              (eikonal.clim:stream-string-width
                               pane (subseq text 0 caret))
                              0))))
        (eikonal.clim:draw-text* pane text x baseline)
        ;; Underline the whole composition: it marks the text as being composed and
        ;; keeps it readable where it sits over the text after the cursor.
        (eikonal.clim:draw-line* pane x (- (+ baseline descent) 1)
                                 (+ x (eikonal.clim:stream-string-width pane text))
                                 (- (+ baseline descent) 1)
                                 :ink (or (ignore-errors
                                            (theme:face-ink :link :foreground nil))
                                          eikonal.clim:+blue+))
        ;; The input method's own cursor inside the composition replaces the common
        ;; caret: with a composition going on, that is where the next character goes.
        (draw-cursor pane caret-x baseline ascent descent
                     (eikonal.clim:stream-character-width
                      pane (or caret-item #\Space))
                     caret-item segment)))))

(defun note-caret-position (pane x y width height)
  "Tell the port where the text cursor is, so an input method (IME) can put its
candidate window next to the caret instead of at the top-left corner of the
window.  X, Y, WIDTH and HEIGHT are pane coordinates and Y is the top of the
caret box.

Reporting the position must never break a redraw, so a failure is ignored: a
backend without an input method does nothing (see the default method of
NOTE-TEXT-INPUT-POSITION), and a pane which is not grafted yet has no port and
no native transformation to map the coordinates with."
  (ignore-errors
    (let ((port (eikonal.clim:port pane)))
      (when port
        (eikonal.clim:note-text-input-position port pane x y width height)))))

(defun draw-text-segment (pane segment baseline)
  "Draw one text SEGMENT at BASELINE through the text-run renderer.

The segment is the view's measurement of a run (its style, ink, background and
presentation already resolved from decorations); RENDER-TEXT is the same
primitive a document view uses for a text-run node, so a run looks the same in
the editor and in a panel.  SEGMENT-X is relative to the row, so the margin is
added once, here and in the caret, and subtracted again wherever a pixel is
turned into an item."
  (clim-base:render-text pane (segment-string segment)
                         (+ (line-inset pane) (segment-x segment))
                         baseline
                         :text-style (segment-style segment)
                         :ink (segment-ink segment)
                         :background-ink (segment-background segment)
                         :presentation (segment-presentation segment)
                         ;; The segment already carries the measured box; do not
                         ;; measure the same string again for every repaint.
                         :width (segment-width segment)
                         :ascent (segment-ascent segment)
                         :descent (segment-descent segment)))

(defmethod draw-line (pane (analyzer output-history) contents line-number)
  "Draw one line from its layout, display row by display row, and the cursor over
the item it is on."
  (let* ((layout (line-layout-for analyzer pane line-number contents))
         (top (line-top-of analyzer pane line-number))
         (buffer (base:buffer analyzer))
         (cursor (edit:point buffer))
         (cursor-here-p (= (eikonal.cluffer:line-number cursor) line-number))
         (cursor-index (eikonal.cluffer:cursor-position cursor)))
    (dolist (row (line-layout-rows layout))
      (let ((baseline (+ top (row-top-in-layout layout row)
                         (row-ascent row))))
        (dolist (segment (row-segments row))
          (ecase (segment-kind segment)
            (:text (draw-text-segment pane segment baseline))
            (:object
             ;; Presented, not merely drawn: an object in a line reaches the
             ;; screen the same way the text around it does, through the same
             ;; entry point a document view uses for an inline-object node.
             (clim-base:render-inline-object (segment-object segment) pane
                                             (+ (line-inset pane) (segment-x segment))
                                             baseline
                                             (segment-ascent segment)))))))
    ;; Grey placeholder for an empty buffer (the chat input uses it; the editor leaves
    ;; it NIL). First empty line only; it is decoration, not part of the layout, hit
    ;; testing or the caret geometry.
    (let ((placeholder (line-placeholder pane)))
      (when (and placeholder
                 (zerop line-number)
                 (let ((text (base:buffer-text buffer)))
                   (and text (zerop (length text)))))
        (let ((row (first (line-layout-rows layout))))
          (when row
            ;; Start one character cell to the right: the block caret would otherwise
            ;; cover the first character of the placeholder text.
            (eikonal.clim:with-drawing-options
                (pane :ink (or (ignore-errors
                                 (theme:face-ink :shadow :foreground nil))
                               eikonal.clim:+gray+))
              (eikonal.clim:draw-text* pane placeholder
                                       (+ (line-inset pane)
                                          (eikonal.clim:stream-character-width
                                           pane #\Space))
                                       (+ top (row-top-in-layout layout row)
                                          (row-ascent row))))))))
    ;; Only the pane the keys go to draws a caret: a buffer's point belongs to the
    ;; buffer, so every pane displaying it would draw one - which is right for the
    ;; editor's split views (same buffer, same position) and wrong for the chat
    ;; input box, whose own point would light a second caret while the editor's is
    ;; still there (see CLIM-BASE:CARET-SHOWN-P).
    (when cursor-here-p
      ;; The caret sits at the left edge of the item it is on, in whichever row
      ;; that item is - with wrapping that is not always the first row.
      (multiple-value-bind (x y ascent descent)
          (caret-position-in-layout layout cursor-index)
        ;; Only the pane the keys go to draws the caret (see CARET-SHOWN-P).
        (when (clim-base:caret-shown-p pane)
          ;; The caret block: X is the caret position on the line, Y is the
          ;; baseline, so the block spans the line box around it (pulled in a
          ;; little at the top and the bottom, see DRAW-CURSOR).  Its width is
          ;; the item under point (a space past the end of the line), the way
          ;; Emacs' box cursor covers the character cell.
          (let* ((caret-x (+ (line-inset pane) x))
                 (caret-y (+ top y ascent))
                 (caret-row (row-of-item layout cursor-index))
                 (caret-segment (and caret-row
                                     (segment-of-item (row-segments caret-row)
                                                      cursor-index)))
                 (caret-item (and (< cursor-index (length contents))
                                  (aref contents cursor-index)))
                 (caret-width
                   (max 1
                        (if caret-segment
                            (item-width-in-segment caret-segment cursor-index)
                            ;; Past the end of the line there is no item to
                            ;; measure: a space, in the style the line ends in
                            ;; (the pane's current style is the default, not the
                            ;; one TEXT-STYLE-FUNCTION gave this line).
                            (let ((style (line-caret-style layout)))
                              (if style
                                  (eikonal.clim:with-drawing-options
                                      (pane :text-style style)
                                    (eikonal.clim:stream-character-width pane #\Space))
                                  (eikonal.clim:stream-character-width pane #\Space)))))))
            ;; While an input method composes, the composition is drawn at the
            ;; caret and carries the input method's own cursor - there is no
            ;; separate caret then (see DRAW-TEXT-EDITING).
            (multiple-value-bind (text editing-caret) (pane-text-editing pane)
              (if (and text (plusp (length text)))
                  (draw-text-editing
                   pane caret-x caret-y ascent descent text editing-caret
                   (or (and caret-segment (segment-style caret-segment))
                       (line-caret-style layout))
                   caret-segment)
                  (draw-cursor pane caret-x caret-y ascent descent
                               caret-width caret-item caret-segment)))
            ;; The input method (IME) draws its candidate window next to the text
            ;; cursor, so it has to be told where the caret is.  The rectangle
            ;; reported is the caret box: its top is ASCENT above the baseline
            ;; and its height is the whole line box.
            (note-caret-position pane caret-x (- caret-y ascent)
                                 caret-width (+ ascent descent))))))))

;;; ---------------------------------------------------------------------------
;;; Completion candidate overlay (M2)
;;; ---------------------------------------------------------------------------
;;;
;;; Drawn under the caret (above it when there is no room below), without taking
;;; part in layout or opening a new pane: the session and the candidates live in
;;; BASE's `COMPLETION-SESSION`; this layer only places them using the pixel
;;; geometry of lines and columns.
;;;
;;; Redraw strategy: whenever the session changes, COMPLETION.LISP asks the whole
;;; pane to `DISPATCH-REPAINT`.  The background wipes the old box and REPLAY draws
;;; the new one, so the overlay does not need to remember where it was last
;;; drawn.  The cost is one screen (a few dozen lines) per keystroke while the
;;; session is open; M2 starts with correctness, narrowing to a rectangle comes
;;; later.

(defparameter +completion-overlay-max-rows+ 8)
(defparameter +completion-overlay-padding+ 6)
(defparameter +completion-overlay-row-gap+ 2)
(defun completion-overlay-fill ()
  (or (ignore-errors (theme:face-ink :completion-overlay :background nil))
      (eikonal.clim:make-rgb-color 0.99 0.99 0.96)))

(defun completion-overlay-selected ()
  (or (ignore-errors
        (theme:face-ink :completion-overlay-selected :background nil))
      (eikonal.clim:make-rgb-color 0.86 0.92 1.00)))

(defun completion-overlay-foreground ()
  (or (ignore-errors (theme:face-ink :completion-overlay :foreground nil))
      eikonal.clim:+black+))

(defun completion-overlay-border-ink ()
  (or (ignore-errors
        (theme:face-ink :completion-overlay-border :foreground nil))
      eikonal.clim:+black+))

(defun completion-overlay-label-width (pane string)
  "STRING 在 PANE 上的像素宽。按字符量，CJK 的双宽字符不会被少算。"
  (loop for character across string
        sum (eikonal.clim:stream-character-width pane character)))

(defun draw-completion-overlay (pane)
  "把当前窗格上的补全会话画成候选框；没有会话、或者光标不归这个窗格时什么都不做。"
  (let* ((session (base:completion-session-for-pane pane))
         (buffer (and session (base:completion-session-buffer session)))
         (point (and buffer (edit:point buffer))))
    (when (and session buffer point
               (eq pane (base:completion-session-pane session))
               (clim-base:caret-shown-p pane)
               (= (eikonal.cluffer:line-number point)
                  (base:completion-session-line session)))
      (let* ((items (base:completion-session-items session))
             (pending (and (base:completion-session-pending session)
                           (null items)))
             ;; The async source has not answered yet: draw one "…" row so
             ;; "searching" has a visible place.
             (display-items (if pending (list "…") items))
             (count (length display-items))
             (index (base:completion-session-index session))
             (scroll (max 0 (min (base:completion-session-scroll session)
                                 (max 0 (- count +completion-overlay-max-rows+)))))
             (rows (if pending 1
                       (min +completion-overlay-max-rows+ (- count scroll))))
             (view (eikonal.clim:stream-default-view pane))
             (line (base:completion-session-line session))
             (column (eikonal.cluffer:cursor-position point)))
        (when (plusp rows)
          (multiple-value-bind (x y ascent descent)
              (clim-base:view-position-pixels view line column)
            (when (and x y ascent descent)
              (multiple-value-bind (left top right bottom)
                  (eikonal.clim:bounding-rectangle* (visible-region pane))
                (let* ((line-top (clim-base:view-line-top view line))
                       (caret-x (+ (line-inset pane) x))
                       (caret-top (+ line-top y))
                       (row-height (max 1 (+ ascent descent
                                             +completion-overlay-row-gap+)))
                       (height (+ (* rows row-height)
                                  (* 2 +completion-overlay-padding+)))
                       (labels (loop for i from 0 below rows
                                     for item = (nth (+ scroll i) display-items)
                                     collect (princ-to-string item)))
                       (content-width (loop for label in labels
                                            maximize (completion-overlay-label-width
                                                      pane label)))
                       (width (max 120
                                   (min (- right left 4)
                                        (+ content-width
                                           (* 2 +completion-overlay-padding+)))))
                       (below (+ caret-top ascent descent 4))
                       (above (- caret-top 4 height))
                       (popup-y (if (<= (+ below height) (- bottom 2))
                                    below
                                    (max (+ top 2) above)))
                       (popup-x (max (+ left 2)
                                     (min (- right width 2) caret-x))))
                  (when (and (plusp width) (plusp height)
                             (< popup-y (- bottom 1)))
                    (eikonal.clim:draw-rectangle* pane popup-x popup-y
                                                  (+ popup-x width)
                                                  (+ popup-y height)
                                                  :filled t
                                                  :ink (completion-overlay-fill))
                    (loop for i from 0 below rows
                          for item = (nth (+ scroll i) display-items)
                          for row-y = (+ popup-y
                                         +completion-overlay-padding+
                                         (* i row-height))
                          do (when (= (+ scroll i) index)
                               (eikonal.clim:draw-rectangle* pane
                                                             (+ popup-x 1) row-y
                                                             (+ popup-x width -1)
                                                             (+ row-y row-height)
                                                             :filled t
                                                             :ink
                                                             (completion-overlay-selected)))
                             (eikonal.clim:with-drawing-options
                                 (pane :ink (completion-overlay-foreground))
                               (eikonal.clim:draw-text* pane
                                                        (princ-to-string item)
                                                        (+ popup-x
                                                           +completion-overlay-padding+)
                                                        (+ row-y ascent))))
                    (eikonal.clim:draw-rectangle* pane popup-x popup-y
                                                  (+ popup-x width)
                                                  (+ popup-y height)
                                                  :filled nil
                                                  :ink (completion-overlay-border-ink))))))))))))

(defun display-lines (frame pane)
  "Display function of the text pane: draws the visible lines, one
UPDATING-OUTPUT record per line, so that CLIM's incremental redisplay (enabled
with the pane's :INCREMENTAL-REDISPLAY) re-draws only the lines whose contents -
or cursor state - actually changed.

Without it every repaint cleared the whole viewport and re-drew every visible
line, which made the command loop wait for a full repaint on each keystroke."
  (declare (ignore frame))
  (let* ((clim-view (eikonal.clim:stream-default-view pane))
         (view (clim-base:eikonal.view clim-view))
         (analyzer (base:analyzer view))
         (buffer (base:buffer analyzer))
         (cursor (edit:point buffer))
         (cursor-line (eikonal.cluffer:line-number cursor))
         (cursor-column (eikonal.cluffer:cursor-position cursor)))
    ;; The analyzer has to be up to date before the contents are read from it.
    (base:update-view-from-analyzer view analyzer)
    (multiple-value-bind (left top right bottom)
        (eikonal.clim:bounding-rectangle* (visible-region pane))
      (declare (ignore left right))
      (let* ((line-count (line-count analyzer))
             (first-line (line-at-y analyzer pane top))
             (last-line (min (line-at-y analyzer pane (max 0 (1- bottom)))
                             (1- line-count))))
        (unless (minusp last-line)
          (adjust-for-rendering analyzer last-line)
          (loop with prefix = (fundamental-syntax:prefix analyzer)
                for entry in prefix
                for line-number = (1- (fundamental-syntax:list-length entry))
                for contents = (fundamental-syntax:contents entry)
                until (< line-number first-line)
                do ;; Put the stream cursor at the top of the line instead of
                   ;; relying on the height the previous record reports: that
                   ;; keeps the top of every line where the layout says it is,
                   ;; whatever the line above is tall.
                   (setf (eikonal.clim:stream-cursor-position pane)
                         (values 0 (line-top-of analyzer pane line-number)))
                   (eikonal.clim:updating-output
                       (pane :unique-id line-number
                             ;; The cache value must cover everything DRAWL-LINE
                             ;; draws, the cursor included - otherwise moving the
                             ;; cursor would not repaint the lines involved.
                             ;; A STRING, not the item vector: EQUAL falls back
                             ;; to EQL for arrays that are not strings, so two
                             ;; vectors holding the same characters never
                             ;; compared equal and every visible line counted as
                             ;; changed.  As a string EQUAL compares the contents
                             ;; and only the line that really changed (plus the
                             ;; cursor's line) is re-drawn.
                             ;;
                             ;; The line's TOP is part of it too: the position
                             ;; does not come from the natural flow of output but
                             ;; from the STREAM-CURSOR-POSITION set above, so a
                             ;; line that only MOVED - the line above it grew or
                             ;; shrank - looks unchanged to the redisplay, which
                             ;; then wipes the old position and does not draw the
                             ;; row at the new one.  That is the blank line.
                             ;; Whether this pane draws the caret at all is part of
                             ;; the value: handing the keys to the chat input box
                             ;; must repaint the editor line that just lost its caret
                             ;; (and take it back when the keys come back).
                             :cache-value (list (line-top-of analyzer pane
                                                             line-number)
                                                (coerce contents 'string)
                                                (and (clim-base:caret-shown-p pane)
                                                     (= line-number cursor-line)
                                                     ;; The composition and its
                                                     ;; cursor change what is drawn
                                                     ;; on the caret's line (see
                                                     ;; DRAW-TEXT-EDITING).
                                                     (list cursor-column
                                                           (multiple-value-list
                                                            (pane-text-editing pane)))))
                             :cache-test #'equal)
                     (draw-line pane analyzer contents line-number))))))))

(defun adjust-for-rendering (analyzer last-line)
  (with-accessors ((prefix fundamental-syntax:prefix)
                   (suffix fundamental-syntax:suffix))
      analyzer
    (loop until (or (null suffix)
                    (>= (1- (fundamental-syntax:list-length prefix))
                        last-line))
          do (fundamental-syntax:suffix-to-prefix analyzer))
    (loop until (or (null prefix)
                    (<= (1- (fundamental-syntax:list-length prefix))
                        last-line))
          do (fundamental-syntax:prefix-to-suffix analyzer))))

(defgeneric render (analyzer pane first-line last-line))

(defmethod render ((analyzer output-history) pane first-line last-line)
  (adjust-for-rendering analyzer last-line)
  (loop with prefix = (fundamental-syntax:prefix analyzer)
        for entry in prefix
        for line-number = (1- (fundamental-syntax:list-length entry))
        for contents = (fundamental-syntax:contents entry)
        until (< line-number first-line)
        do (draw-line pane analyzer contents line-number)))

(defun line-count (analyzer)
  (with-accessors ((prefix fundamental-syntax:prefix)
                   (suffix fundamental-syntax:suffix))
      analyzer
    (+ (if (null prefix)
           0
           (fundamental-syntax:list-length (first prefix)))
       (if (null suffix)
           0
           (fundamental-syntax:list-length (first suffix))))))

;;; Incremental redraw.
;;;
;;; Replaying the history used to clear the whole viewport and draw every
;;; visible line again, so a keystroke cost a full repaint of the window
;;; (measured at ~38 ms for 40 lines in a 1600x1300 window at size 26 - it grows
;;; with the window area, which is why enlarging the window made typing feel
;;; slow).
;;;
;;; This is the scheme Lem uses (see LEM/SRC/DISPLAY/PHYSICAL-LINE.LISP): the
;;; framebuffer persists between redisplays, so a row whose drawing is still on
;;; screen does not have to be drawn again.  Each screen row keeps a fingerprint
;;; of everything that decides its pixels, and a row is re-drawn only when its
;;; fingerprint changes - one line per keystroke instead of the whole window.
;;; Two things make that consistent:
;;;
;;;   - a row is erased before it is drawn, so a line that got shorter does not
;;;     keep the tail of its old self;
;;;   - rows whose cached fingerprint no longer describes the pixels on screen
;;;     - below the last line of a shrunk buffer, or everything after a scroll,
;;;     a resize or a font change - are cleared and their fingerprints dropped.
;;;
;;; A fingerprint is only trusted for the same row of the same viewport, which
;;; is why PAINTED-TOP/PAINTED-WIDTH/PAINTED-STYLE are compared first: as long
;;; as they match, "same fingerprint" means "same pixels on screen".

(defun line-fingerprint (pane analyzer line-number contents)
  "Everything that decides the pixels DRAWL-LINE draws for LINE-NUMBER: where the
line is, its layout - the items and the decorations over them, which is what the
layout key holds - and whether the cursor is on it (and in which column, because
the cursor moves within the line).  Returns the fingerprint and, as two more
values, the line's top and height, so that the caller erases the same box the
line was measured into.

The position is part of the fingerprint.  A line's own contents and cursor can be
unchanged while a line above it grows or shrinks, which moves it; a fingerprint
of the contents alone stays the same, so the line is not redrawn and its pixels
stay where they were - the old cursor block is left behind on screen, and a line
that was cleared at its new position reads as a white band.

Whether this pane draws a caret at all is part of it too (see
CLIM-BASE:CARET-SHOWN-P): handing the keys to the chat input box takes the caret
away from the editor's line, and that line's contents and cursor are unchanged -
without this the row would look identical and the stale caret block would stay
on screen.  DISPLAY-LINES' per-line cache value carries the same thing, but this
is the copy the replay actually compares.

The layout comes first on purpose: asking for it is what re-measures the line
when its key changed, and a re-measured line can invalidate the tops of the lines
below it (see LINE-LAYOUT-FOR).  Reading the position afterwards is what makes
the box erased here the box DRAWL-LINE draws into."
  (let* ((layout-key (line-layout-key (line-layout-for analyzer pane line-number
                                                        contents)))
         (cursor (edit:point (base:buffer analyzer)))
         (top (line-top-of analyzer pane line-number))
         (height (line-height-of analyzer pane line-number)))
    (values (list top height layout-key
                  (and (clim-base:caret-shown-p pane)
                       (= (eikonal.cluffer:line-number cursor) line-number)
                       ;; The composition (if any) and its cursor are part of the
                       ;; pixels too: composing another letter must redraw this
                       ;; row even though the buffer did not change.
                       (list (eikonal.cluffer:cursor-position cursor)
                             (multiple-value-list (pane-text-editing pane)))))
            top
            height)))

(defun forget-fingerprints-from (analyzer line-number)
  "Drop cached rows for LINE-NUMBER and below, whose pixels were just wiped."
  (let ((table (line-fingerprints analyzer)))
    (loop for key being the hash-keys of table
          when (>= key line-number)
            do (remhash key table))))

(defun forget-painted-lines (analyzer first last)
  "Drop cached rows FIRST..LAST inclusive, whose pixels a repaint just wiped, so
the next replay draws them again.

A row's fingerprint records where and how it was drawn; as long as it stays in
the table the replay believes its pixels are on screen and skips it.  Only the
rows the repaint's region covers lost their pixels, so only those are dropped -
the rows outside keep their fingerprints, and the replay passes over them."
  (when first
    (loop for line-number from first to last
          do (remhash line-number (line-fingerprints analyzer))
             (remhash line-number (painted-heights analyzer)))))

(defun invalidate-line-cache (analyzer stream left top right bottom)
  "Blank the viewport and forget every cached row, so that the next replay draws
all of it.  Called when the cached rows may no longer describe what is on
screen."
  (clrhash (line-fingerprints analyzer))
  (clrhash (painted-heights analyzer))
  (eikonal.clim:medium-clear-area (eikonal.clim:sheet-medium stream) left top right bottom))

(defun forget-painted-state (analyzer)
  "Forget what the medium is believed to show, without touching the medium.

The replay below only ever draws a row whose fingerprint changed, so anything
that wipes the medium behind its back has to drop these first - otherwise every
row still looks painted and the pane stays blank."
  (clrhash (line-fingerprints analyzer))
  (clrhash (painted-heights analyzer))
  (setf (painted-top analyzer) nil
        (painted-width analyzer) nil
        (painted-style analyzer) nil
        (painted-bottom analyzer) nil))

(defmethod eikonal.clim:handle-repaint :after ((pane clim-base:text-pane) region)
  "Draw the editor's rows again after the repaint protocol has wiped them.

Every pane inherits ALWAYS-REPAINT-BACKGROUND-MIXIN, so a repaint - an expose
event, a scroll, an explicit DISPATCH-REPAINT - fills REGION with the background
*after* the rows were painted.  The fingerprints still claim the rows in REGION
are on screen, so the next replay would skip them and the pane would stay white
there until the buffer happened to change.

Only the rows REGION covers lost their pixels, so only those are dropped and the
replay at once draws them back.  The rows outside REGION still have their pixels
and keep their fingerprints, which the replay then passes over: repainting a
small area costs a redraw of that area rather than of the whole viewport."
  (let ((view (eikonal.clim:stream-default-view pane)))
    (when (typep view 'clim-base:eikonal.clim.view)
      (let ((history (eikonal.clim:stream-output-history pane)))
        (multiple-value-bind (first-line last-line)
            (region-line-range history pane region)
          (forget-painted-lines history first-line last-line))
        (eikonal.clim:replay history pane region)
        ;; What is on screen now is a picture drawn at the offset the pane is at,
        ;; which is what lets a later scroll move it (see SCROLL-TRUSTED-P).
        (setf (gethash pane *painted-scroll*) (pane-scroll-y pane))))))

(defmethod (setf eikonal.clim:sheet-transformation) :around
    (new-transformation (pane clim-base:text-pane))
  "Scroll by moving the picture, not by repainting the viewport.

A repaint goes through the whole protocol: the parent sheet paints its background
over the pane's area first, and only then does the pane draw.  By the time a
scrolled pane is asked to repaint, the pixels the scroll should have moved are
already gone - moving them then copies the background, which is what turned the
pane blank.  A scroll therefore must NOT be a repaint: the transformation is
changed with the repaint suppressed, the picture is moved by the distance the pane
moved, and only the rows that scrolled into view are drawn.

Anything that makes the picture untrustworthy - nothing painted yet, another width
or text style, an unknown offset, a scroll of a whole viewport - falls back to the
ordinary path, with the repaint dispatched by hand since it was suppressed."
  (let ((view (eikonal.clim:stream-default-view pane)))
    (cond ((not (typep view 'clim-base:eikonal.clim.view))
           (call-next-method))
          (*scroll-in-progress*
           ;; An inner scroll (the cursor being pulled back into view): suppress
           ;; its repaint as well and let the outermost call move the whole
           ;; distance in one go.
           (let ((eikonal.clim.internals::*skip-repaint-p* t))
             (call-next-method)))
          (t
           (let* ((medium (eikonal.clim:sheet-medium pane))
                  (history (eikonal.clim:stream-output-history pane)))
             (if (not (scroll-trusted-p pane history medium))
                 (call-next-method)
                 (let ((before (pane-scroll-y pane))
                       (*scroll-in-progress* t))
                   (let ((eikonal.clim.internals::*skip-repaint-p* t))
                     (call-next-method))
                   (unless (scroll-pane-pixels
                            pane history (- (pane-scroll-y pane) before))
                     ;; Nothing could be moved, so nothing has been drawn either.
                     (eikonal.clim:dispatch-repaint pane (visible-region pane)))
                   new-transformation)))))))

(defmethod eikonal.clim:replay-output-record
    ((analyzer output-history) stream &optional region x-offset y-offset)
  (declare (ignore x-offset y-offset region))
  ;; A decoration can have appeared, changed or gone since the last redisplay
  ;; (a font-lock pass, an image inserted, a formula replaced).  Those lines
  ;; have to be measured again, and because a line's height may have changed,
  ;; the rows below it have moved - so the painted viewport is dropped whole.
  ;; The buffer tells us the first line that can have changed; doing better than
  ;; "clear and redraw" means repainting only from that line, which needs the
  ;; rows below to be known to be unaffected.
  (multiple-value-bind (changed-from serial)
      (base:consume-decoration-change (base:buffer analyzer)
                                      (decoration-change-seen analyzer))
    (when changed-from
      (setf (decoration-change-seen analyzer) serial)
      ;; TOPS, not LAYOUT: the decorations a line's layout depends on are part
      ;; of its key, so a line this change did not touch reuses its measurement
      ;; and only the tops below are recomputed.  (An edit to a document with
      ;; decorations - a formula, rich text, anything font-locked - signals a
      ;; decoration change on every keystroke, so this path has to be cheap the
      ;; same way the plain-text one is.)
      (invalidate-layout-tops analyzer changed-from)
      (clrhash (line-fingerprints analyzer))
      (clrhash (painted-heights analyzer))
      (setf (painted-bottom analyzer) nil)))
  (multiple-value-bind (left top right bottom)
      (eikonal.clim:bounding-rectangle* (visible-region stream))
    (let* ((medium (eikonal.clim:sheet-medium stream))
           (text-style (eikonal.clim:medium-text-style stream))
           (line-count (line-count analyzer))
           ;; Which lines are visible now follows from the measured layout, not
           ;; from a division by one line height.
           (first-line (line-at-y analyzer stream top))
           (last-line (min (line-at-y analyzer stream (max 0 (1- bottom)))
                           (1- line-count))))
      ;; Scrolling, resizing and a change of the pane's text style move or
      ;; resize the rows, so nothing that is cached can be trusted any more.
      (unless (and (eql first-line (painted-top analyzer))
                   (eql right (painted-width analyzer))
                   (eql text-style (painted-style analyzer)))
        (setf (painted-top analyzer) first-line
              (painted-width analyzer) right
              (painted-style analyzer) text-style
              (painted-bottom analyzer) nil)
        (invalidate-line-cache analyzer stream left top right bottom))
      (let ((painted-end top)
            ;; Set when some line's height is not the height its pixels were
            ;; drawn with: every line below it has moved, so the rest of the
            ;; viewport has to be drawn again whether its fingerprint changed or
            ;; not.
            (repaint-rest nil))
        (unless (minusp last-line)
          (adjust-for-rendering analyzer last-line)
          ;; Three passes, and each one uses geometry read at the same point in
          ;; time:
          ;;
          ;;   A. measure the layout of every visible row - this is what can
          ;;      invalidate the measured tops of the rows BELOW - and decide
          ;;      which rows changed;
          ;;   B. erase, for every changed row, the union of the box it will be
          ;;      drawn into and the box it was last drawn into.  A row MOVES
          ;;      when a line above it grows or shrinks, and erasing only the new
          ;;      box leaves the old pixels behind: the cursor block drawn at the
          ;;      old position stays on screen as a second cursor, an old row
          ;;      stays as text smeared over text;
          ;;   C. draw the changed rows, plus every row that a box was erased
          ;;      over - such a box can stick out ABOVE the row it belongs to
          ;;      (the row came down) and cut into the row above it, which did
          ;;      not change; that is a line left on screen as the tops of its
          ;;      glyphs.  Every erase happens before any drawing, so a row that
          ;;      moved up cannot wipe a row that was just drawn.
          ;;
          ;; Nothing may be erased or drawn while the measuring is still going
          ;; on: a box read before some line was re-measured is a box DRAWL-LINE
          ;; will not draw into, and the difference between the two lands on
          ;; screen as a clipped line.
          (let ((rows '())                  ; (line contents fingerprint height ebox row-box)
                (boxes '())                 ; boxes erased, as (top bottom)
                (forget-from nil))
            ;; A: measure, then decide
            (loop with prefix = (fundamental-syntax:prefix analyzer)
                  for entry in prefix
                  for line-number = (1- (fundamental-syntax:list-length entry))
                  for contents = (fundamental-syntax:contents entry)
                  until (< line-number first-line)
                  when (<= line-number last-line)
                    do ;; The same measurement the row's fingerprint needs; it
                       ;; can invalidate the tops below, which is why it all
                       ;; happens before anything is erased or drawn.
                       (multiple-value-bind (fingerprint line-top line-height)
                           (line-fingerprint stream analyzer line-number contents)
                         (let* ((old (gethash line-number
                                              (line-fingerprints analyzer)))
                                (old-top (and (consp old) (first old)))
                                (old-height (and (consp old) (second old)))
                                (painted-height
                                  (gethash line-number (painted-heights analyzer)))
                                (changed (or repaint-rest
                                             (not (equal old fingerprint)))))
                           (when (and painted-height
                                      (/= painted-height line-height))
                             (setf repaint-rest t)
                             (setf forget-from (if forget-from
                                                   (min forget-from line-number)
                                                   line-number)))
                           (push (list line-number contents fingerprint line-height
                                       (and changed
                                            (list (if old-top
                                                      (min line-top old-top)
                                                      line-top)
                                                  (if old-top
                                                      (max (+ line-top line-height)
                                                           (+ old-top old-height))
                                                      (+ line-top line-height))))
                                       (list line-top (+ line-top line-height)))
                                 rows))))
            ;; B: erase - geometry is final by now, so these boxes are the boxes
            ;; the rows are drawn into
            (loop for (nil nil nil nil erase row-box) in rows
                  do (when erase
                       (eikonal.clim:medium-clear-area
                        medium left (first erase) right (second erase))
                       (push erase boxes)))
            (when forget-from
              (forget-fingerprints-from analyzer forget-from))
            ;; C: draw - from the BOTTOM up.  Drawing a row is what measures it,
            ;; and measuring can invalidate the tops of the rows BELOW; going
            ;; bottom-up means such an invalidation only ever touches rows that
            ;; are already drawn (and whose box on screen is right), never a row
            ;; whose erase box was computed a moment ago.
            (loop for (line-number contents fingerprint line-height erase row-box)
                    in rows
                  when (or erase
                           (loop for (top bottom) in boxes
                                 thereis (and (< top (second row-box))
                                              (< (first row-box) bottom))))
                    do (draw-line stream analyzer contents line-number)
                       (setf (gethash line-number (line-fingerprints analyzer))
                             fingerprint
                             (gethash line-number (painted-heights analyzer))
                             line-height)))
          (setf painted-end (+ (line-top-of analyzer stream last-line)
                               (line-height-of analyzer stream last-line))))
        ;; The buffer got shorter: blank the rows below the last line and make
        ;; sure a later line that lands there is drawn rather than skipped.
        (let ((old-bottom (painted-bottom analyzer)))
          (when (and old-bottom (< painted-end old-bottom))
            (eikonal.clim:medium-clear-area medium left painted-end right old-bottom)
            (forget-fingerprints-from analyzer (line-at-y analyzer stream painted-end))))
        (setf (painted-bottom analyzer) painted-end)
        ;; Draw the completion overlay last: it sits above the text and is
        ;; redrawn whole whenever the session changes.
        (draw-completion-overlay stream)))))

(defmethod eikonal.clim:bounding-rectangle* ((history output-history))
  (let* ((stream (climi::output-history-stream history))
         (buffer (ignore-errors
                  (base:buffer (base:analyzer
                                (clim-base:eikonal.view
                                 (eikonal.clim:stream-default-view stream)))))))
    (if (and buffer (base:buffer-lazy-layout-p buffer))
        ;; COMPOSE-SPACE asks the output history for its bounding rectangle, and
        ;; the old answer measured every line (LAYOUT-MAX-WIDTH / LAYOUT-HEIGHT
        ;; both call ENSURE-LAYOUT for the last line).  A 20k-line transcript
        ;; then cost seconds on every CHANGE-SPACE-REQUIREMENTS, even when the
        ;; pane only ever draws the first screenful.  For a lazy buffer answer
        ;; from the line count and the text style; REPLAY still measures the rows
        ;; it actually draws.
        (let* ((line-height (eikonal.clim:text-style-height
                             (eikonal.clim:medium-text-style stream) stream))
               (width (or (pane-viewport-width stream) 640))
               (height (max line-height
                            (* (line-count history) line-height))))
          (values 0 0 width height))
        (values 0
                0
                (layout-max-width history stream)
                (layout-height history stream)))))

;;; I don't know why this one is called at all
(defmethod eikonal.clim:clear-output-record ((history output-history))
  nil)

(defmethod clim-base:update-view (pane (view fundamental-view))
  (let* ((history (eikonal.clim:stream-output-history pane))
         (buffer (and (typep view 'clim-base:eikonal.clim.view)
                      (base:buffer
                       (base:analyzer (clim-base:eikonal.view view))))))
    ;; Lines wrap to what is visible, minus the margin on both sides.  This is
    ;; done here, in the redisplay, because reading the pane's viewport belongs to
    ;; the pane's thread.
    (setf (clim-base:view-wrap-width view)
          (let* ((kept (* 2 *text-margin*))
                 (width (pane-viewport-width pane)))
            (cond ((null width) nil)
                  ((> width (+ kept 32)) (- width kept))
                  (t width))))
    (base:update-view (clim-base:eikonal.view view))
    (if (and buffer (base:buffer-lazy-layout-p buffer))
        ;; A long transcript must not measure every line just to answer "how tall
        ;; is the output history": ENSURE-LAYOUT-for-the-last-line costs ~16
        ;; seconds on a 20k-line session.  Estimate the scrollable height from
        ;; the line count and let REPLAY measure only the rows it actually draws;
        ;; SHOW-BUFFER scrolls a lazy buffer to the top when it is first shown.
        (let* ((line-height (eikonal.clim:text-style-height
                             (eikonal.clim:medium-text-style pane) pane))
               (width (or (pane-viewport-width pane) 640))
               (height (max line-height
                            (* (line-count history) line-height))))
          (eikonal.clim:change-space-requirements pane
                                                 :width width
                                                 :height height)
          (eikonal.clim:replay history pane))
        (progn
          (eikonal.clim:with-bounding-rectangle* (x1 y1 x2 y2) history
            (declare (ignore x1 y1))
            (eikonal.clim:change-space-requirements
             (climi::output-history-stream history)
             :width x2
             :height y2))
          (eikonal.clim:replay history pane)))))

(defmethod eikonal.clim:map-over-output-records-containing-position
    (function
     (history output-history)
     x y
     &optional
       x-offset
       y-offset
     &rest function-args)
  (declare (ignore x-offset y-offset function-args))
  ;; For now, do nothing.
  nil)

(defun update-analyzer (view analyzer)
  (declare (ignore view))
  (let ((buffer (base:buffer analyzer)))
    (fundamental-syntax:scavenge analyzer buffer)))

(defmethod base:update-view-from-analyzer
    ((view fundamental-syntax:view)
     (analyzer fundamental-syntax:analyzer))
  (update-analyzer view analyzer))

(defmethod clim-base:command-table ((view fundamental-syntax:view))
  "这个视图的按键在哪张命令表里查：缓冲区当前模式（加开着的 minor mode）给的那张。

读的是**缓冲区**的模式，不是视图的：一个缓冲区可以在多个窗格里各有一个视图（窗口分区
就是这样），而模式是缓冲区的东西（见 BASE:MODE-LISP），所以分区出来的两块查到的按键
必须一样。改缓冲区的模式、开关 minor mode 都会让缓存失效，命令表不用另外去动。

叠表本身在 `CLIM-BASE:EFFECTIVE-COMMAND-TABLE` 里：局部 minor 优先于 major，major
优先于 global minor；没有模式、或模式都没带表时退回 FUNDAMENTAL-TABLE。"
  (let ((buffer (base:buffer (base:analyzer view))))
    (if buffer
        (clim-base:effective-command-table buffer)
        (eikonal.clim:find-command-table 'fundamental-table))))
