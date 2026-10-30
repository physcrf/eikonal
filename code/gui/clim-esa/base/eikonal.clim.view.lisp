;;; CLIM 侧的 view：EIKONAL.CLIM.VIEW 挂在文本窗格上，内装一个与 GUI 无关的语法 view
;;; 和该窗格的输出历史；这里还定义 view 的布局协议（行/列 <-> 像素）以及按固定网格
;;; 实现的默认方法，供其它 view 特化。
(cl:in-package #:eikonal.editor.base)

;;; When a visible window is updated, we need to know what is on
;;; display in that window.  This information can be read and written
;;; by the STREAM-DEFAULT-VIEW accessor for CLIM stream panes.  But
;;; Eikonal view classes are independent of the underlying GUI
;;; library, so we can't have Eikonal view classes be subclasses of
;;; the eikonal.clim:VIEW class.
;;;
;;; We solve this problem by defining a class EIKONAL.CLIM.VIEW which
;;; is a subclass of eikonal.clim:VIEW and that contains a slot holding an
;;; instance of the Eikonal view.
;;;
;;; When a Eikonal view is no longer on display in a pane, we simply
;;; discard the instance of this class referred to by the pane by
;;; setting the STREAM-DEFAULT-VIEW to +TEXTUAL-VIEW+.  In order for
;;; a Eikonal view to be displayed in some pane, we allocate a new
;;; instance of this class.

(defgeneric eikonal.view (clim-view))


(defgeneric (setf eikonal.view) (eikonal.view clim-view))

(defgeneric timestamp (clim-view))

(defgeneric (setf timestamp) (time-stamp clim-view))

(defclass eikonal.clim.view (eikonal.clim:view)
  ((%eikonal.view :initarg :eikonal.view :accessor eikonal.view)
   ;; This slot contains the output history to be used to
   ;; display the pane that this view is the default-view of.
   (%output-history :initarg :output-history :accessor output-history)
   ;; This slot contains the timestamp corresponding to the
   ;; last time this view was updated from the Cluffer buffer.
   (%timestamp :initform nil :accessor timestamp)
   ;; The width lines are wrapped to, in pixels, or NIL for no wrapping.  The
   ;; editor sets it from the pane's viewport when it redisplays (see
   ;; UPDATE-VIEW in VIEW/FUNDAMENTAL/VIEW.LISP); nothing that asks the view for
   ;; geometry touches the pane, so this stays safe to read from any thread.
   (%wrap-width :initform nil :accessor view-wrap-width)
   ;; A grey placeholder drawn at the start of the first line while the buffer
   ;; is empty - the chat input box sets it (see CHAT.LISP), the editor leaves
   ;; it NIL.  It is decoration only: it does not enter the layout, the cursor
   ;; geometry or the buffer text.
   (%placeholder :initform nil :accessor view-placeholder)))

;;; This function takes an instance of a Eikonal view and returns an
;;; instance of the corresponding subclass of EIKONAL.CLIM.VIEW.

(defgeneric make-eikonal.clim.view (eikonal.view))

;;; This generic function takes an instance of a Eikonal view, and
;;; returns a command table to be used for this particular view.

(defgeneric command-table (eikonal.view))

(defgeneric update-view (pane clim-view))

;;; Layout protocol: between a (line, column) position and pixels.
;;;
;;; A view used to answer both with a fixed grid - one character width and one
;;; line height, both read from the pane's text style.  That is right for a
;;; monospaced font with equal line heights and wrong for everything else: a
;;; proportional font, a line in a different size, a line that is not text at
;;; all.  The protocol is now the place that answers, and every view answers
;;; with the model it really uses:
;;;
;;;   * the fundamental view measures each line (see the layout engine in
;;;     VIEW/FUNDAMENTAL/VIEW.LISP), so unequal widths and heights come out
;;;     right;
;;;   * the Common Lisp view still lays its wads out on the grid and inherits
;;;     the default methods below.
;;;
;;; The defaults below ARE that grid, so a view that says nothing about layout
;;; keeps the behaviour it had before.

(defun view-stream (clim-view)
  "The pane CLIM-VIEW is displayed in, or NIL if it is not displayed."
  (let ((history (output-history clim-view)))
    (and history
         (ignore-errors (climi::output-history-stream history)))))

(defun view-buffer (clim-view)
  (let ((stream (view-stream clim-view)))
    (and stream
         (base:buffer (base:analyzer (eikonal.view clim-view))))))

(defun view-text-dimensions (clim-view)
  "The grid of CLIM-VIEW as two values: one column's width and one line's
height, taken from the pane's text style."
  (let* ((stream (view-stream clim-view))
         (style (eikonal.clim:medium-text-style stream)))
    (values (eikonal.clim:text-style-width style stream)
            (eikonal.clim:text-style-height style stream))))

(defgeneric view-text-style (clim-view line-number contents)
  (:documentation
   "The text style LINE-NUMBER of the buffer is drawn with.
An extension that displays lines in different fonts or sizes specializes this
method (or sets FUNDAMENTAL-VIEW's TEXT-STYLE-FUNCTION).  The default is the
pane's text style, which is what a plain text view wants.")
  (:method ((view eikonal.clim.view) line-number contents)
    (declare (ignore line-number contents))
    (eikonal.clim:medium-text-style (view-stream view))))

(defgeneric view-line-top (clim-view line-number)
  (:documentation "Y of the top edge of LINE-NUMBER, in pane coordinates."))

(defgeneric view-line-height (clim-view line-number)
  (:documentation "Height of LINE-NUMBER's box in pixels."))

(defgeneric view-line-width (clim-view line-number)
  (:documentation "Width of LINE-NUMBER's content in pixels."))

(defgeneric view-layout-height (clim-view)
  (:documentation "Total height of the buffer's layout in pixels."))

(defgeneric view-layout-width (clim-view)
  (:documentation "Width of the widest line in pixels."))

(defgeneric view-line-at-y (clim-view y)
  (:documentation "The line whose box contains the pixel Y."))

(defgeneric view-column-x (clim-view line-number column)
  (:documentation "X of the left edge of COLUMN in LINE-NUMBER."))

(defgeneric view-column-at-x (clim-view line-number x)
  (:documentation "The column of LINE-NUMBER whose cell contains the pixel X."))

(defgeneric view-position-at-pixel (clim-view x y)
  (:documentation "The (line, column) at the pixel (X, Y), as two values."))

(defgeneric view-position-pixels (clim-view line-number column)
  (:documentation
   "Where the caret before COLUMN of LINE-NUMBER is, as (values x y ascent
descent).  Y is relative to the line's top, because a line may be displayed as
several rows (wrapped) and the caret's row is part of the answer."))

(defgeneric view-inline-object-at-pixel (clim-view x y)
  (:documentation
   "The inline object under the pixel (X, Y), as
(values OBJECT LINE COLUMN LOCAL-X LOCAL-Y).

LOCAL-X/LOCAL-Y are pixels from the object's left edge and top, which is what
INLINE-OBJECT-CLICK wants.  NIL when no object covers the point (text, the
margin, a gap).  A view that lays objects out itself answers; the grid has no
objects.")
  (:method ((view eikonal.clim.view) x y)
    (declare (ignore x y))
    (values nil nil nil nil nil)))

;;; The default methods: the grid.

(defmethod view-line-top ((view eikonal.clim.view) line-number)
  (* (nth-value 1 (view-text-dimensions view)) line-number))

(defmethod view-line-height ((view eikonal.clim.view) line-number)
  (declare (ignore line-number))
  (nth-value 1 (view-text-dimensions view)))

(defmethod view-line-width ((view eikonal.clim.view) line-number)
  (let ((buffer (view-buffer view)))
    (* (nth-value 0 (view-text-dimensions view))
       (if (null buffer)
           0
           (eikonal.cluffer:item-count (eikonal.cluffer:find-line buffer line-number))))))

(defmethod view-layout-height ((view eikonal.clim.view))
  (let ((buffer (view-buffer view)))
    (* (nth-value 1 (view-text-dimensions view))
       (if (null buffer) 0 (eikonal.cluffer:line-count buffer)))))

(defmethod view-layout-width ((view eikonal.clim.view))
  (let ((buffer (view-buffer view)))
    (if (null buffer)
        0
        (loop with width = (nth-value 0 (view-text-dimensions view))
              for line-number from 0 below (eikonal.cluffer:line-count buffer)
              maximize (* width (eikonal.cluffer:item-count
                                 (eikonal.cluffer:find-line buffer line-number)))
                into widest
              finally (return widest)))))

(defmethod view-line-at-y ((view eikonal.clim.view) y)
  (max 0 (floor y (nth-value 1 (view-text-dimensions view)))))

(defmethod view-column-x ((view eikonal.clim.view) line-number column)
  (declare (ignore line-number))
  (* column (nth-value 0 (view-text-dimensions view))))

(defmethod view-column-at-x ((view eikonal.clim.view) line-number x)
  (declare (ignore line-number))
  (max 0 (floor x (nth-value 0 (view-text-dimensions view)))))

(defmethod view-position-at-pixel ((view eikonal.clim.view) x y)
  (let ((line-number (view-line-at-y view y)))
    (values line-number (view-column-at-x view line-number x))))

(defmethod view-position-pixels ((view eikonal.clim.view) line-number column)
  ;; The grid: one row per line, so the caret is on the line's single baseline.
  (values (view-column-x view line-number column)
          0
          (nth-value 1 (view-text-dimensions view))
          0))
