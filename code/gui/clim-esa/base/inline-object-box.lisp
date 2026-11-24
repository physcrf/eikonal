;;; pattern/box 对象（GB1：从 INLINE-OBJECT.LISP 拆出）。
(cl:in-package #:eikonal.editor.base)

(defmethod inline-object-p ((object clime:pattern)) t)

(defmethod inline-object-metrics ((object clime:pattern) stream)
  (declare (ignore stream))
  ;; An image sits on the baseline, like a character.
  (values (eikonal.clim:pattern-width object) (eikonal.clim:pattern-height object) 0))

(defmethod draw-inline-object ((object clime:pattern) stream x y ascent)
  (eikonal.clim:draw-pattern* stream object x (- y ascent)))

;;; A box object is for callers that do not want to define a class of their own
;;; just to put something in a line: give it its metrics and a function that
;;; draws it.

(defclass box-object ()
  ((%name :initarg :name :initform nil :reader box-object-name)
   (%width :initarg :width :initform 0 :reader box-object-width)
   (%ascent :initarg :ascent :initform 0 :reader box-object-ascent)
   (%descent :initarg :descent :initform 0 :reader box-object-descent)
   (%draw :initarg :draw :initform nil :reader box-object-draw)))

(defmethod print-object ((object box-object) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~@[~a ~]~ax~a~@[ (has a drawing function)~]"
            (box-object-name object)
            (box-object-width object) (box-object-ascent object)
            (box-object-draw object))))

(defun make-box-object (&key name width height ascent descent draw)
  "An inline object of WIDTH x HEIGHT.  ASCENT defaults to HEIGHT (it sits on
the baseline), DESCENT to 0.  DRAW is a function of (STREAM X Y ASCENT) that
draws it, or NIL for an empty box."
  (let ((height (or height (+ (or ascent 0) (or descent 0)))))
    (make-instance 'box-object
                   :name name
                   :width width
                   :ascent (or ascent height)
                   :descent (or descent 0)
                   :draw draw)))

(defmethod inline-object-p ((object box-object)) t)

(defmethod inline-object-metrics ((object box-object) stream)
  (declare (ignore stream))
  (values (box-object-width object)
          (box-object-ascent object)
          (box-object-descent object)))

(defmethod draw-inline-object ((object box-object) stream x y ascent)
  (let ((function (box-object-draw object)))
    (when function
      (funcall function stream x y ascent))))

;;; ---------------------------------------------------------------------------
;;; Placeholder objects
;;; ---------------------------------------------------------------------------
;;;
;;; A page element that could not be read or run: a missing provider, an
;;; unregistered operator, or a constructor that signalled.  The editor keeps
;;; the original form as data; an inline subexpression draws a small `?`, a
;;; whole/top-level failure draws its source.  Saving writes the source back
;;; (see FILE-IO.LISP, EF1 §3.4).

(defun placeholder-label (object)
  "What to draw for a PLACEHOLDER-OBJECT: `?` inline, source for whole forms."
  (case (doc:placeholder-object-display object)
    (:glyph "?")
    (t (or (doc:placeholder-object-source object)
           (format nil "[placeholder: ~a]"
                   (doc:placeholder-object-name object))))))

(defun foreign-object-label (object)
  "Retired name for PLACEHOLDER-LABEL; kept for callers that still ask."
  (placeholder-label object))

(defmethod inline-object-p ((object doc:placeholder-object))
  t)

(defmethod inline-object-metrics ((object doc:placeholder-object) stream)
  (if (eq (doc:placeholder-object-display object) :glyph)
      (text-render-metrics (placeholder-label object)
                           stream
                           (eikonal.clim:medium-text-style stream))
      ;; 整段失败按源码画：宽度给一个上限，长表达式不把行撑破。
      (let* ((style (eikonal.clim:medium-text-style stream))
             (label (placeholder-label object))
             (width (eikonal.clim:stream-string-width stream label :text-style style)))
        (values (min width 420) 12 4))))

(defmethod inline-object-presentation-type ((object doc:placeholder-object))
  (eikonal.clim:presentation-type-of object))

(defun foreign-object-ink ()
  "缺包/未知对象的占位墨色：走 `error` face，主题没给就退回红色。"
  (or (with-noted-errors () (theme:face-ink :error :foreground nil))
      eikonal.clim:+red+))

(defun placeholder-ink ()
  "Placeholder ink; the retired FOREIGN-OBJECT-INK name forwards here."
  (foreign-object-ink))

(defmethod draw-inline-object ((object doc:placeholder-object) stream
                               x y ascent)
  (declare (ignore ascent))
  (let* ((display (doc:placeholder-object-display object))
         (label (placeholder-label object))
         (ink (placeholder-ink))
         (style (eikonal.clim:medium-text-style stream)))
    (if (eq display :glyph)
        (progn
          (eikonal.clim:draw-text* stream label x y :ink ink :text-style style)
          (eikonal.clim:draw-rectangle* stream x (- y 2)
                                        (+ x (max 8 (eikonal.clim:stream-string-width
                                                     stream label :text-style style)))
                                        (+ y 4)
                                        :filled nil :ink ink))
        (let* ((width (min (eikonal.clim:stream-string-width
                            stream label :text-style style)
                           420)))
          (eikonal.clim:draw-rectangle* stream x (- y 10)
                                        (+ x width 4) (+ y 6)
                                        :filled nil :ink ink)
          (eikonal.clim:draw-text* stream label (+ x 2) (- y 1)
                                   :ink ink :text-style style
                                   :end (min (length label) 120))))
    object))

(defmethod insert-document-object (buffer cursor
                                   (object doc:placeholder-object))
  "Put a PLACEHOLDER-OBJECT into BUFFER as one inline-object node; it stays data."
  (base:insert-nodes-at-cursor
   buffer cursor
   (list (doc:make-inline-object object)))
  :object)

;;; ---------------------------------------------------------------------------
;;; CLIM constructors as core page operators
;;; ---------------------------------------------------------------------------
;;;
;;; CLIM objects embedded in a document (a formula's :INK, a rich-text
;;; :TEXT-STYLE) have MAKE-LOAD-FORM methods that return CLIM constructors.
;;; They are part of the editor runtime, not a page provider a header can load,
;;; so the whitelist registers them as :CORE here (EF1 §3.3/§3.6).

(eval-when (:load-toplevel :execute)
  (eikonal.page:define-page-operator 'eikonal.clim.internals::make-named-color
                                     :provider :core
                                     :documentation "CLIM 的命名颜色。")
  (eikonal.page:define-page-operator 'eikonal.clim:make-text-style
                                     :provider :core
                                     :documentation "CLIM 的文本样式。"))
