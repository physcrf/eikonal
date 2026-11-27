;;; pattern / box-object / placeholder 的现成行内对象实现
;;;（EX1.1 从 eikonal.editor.base 下沉；占位符插入仍留在 GUI）。
(cl:in-package #:eikonal.typesetting.clim)

(defmethod inline-object-p ((object clime:pattern)) t)

(defmethod inline-object-metrics ((object clime:pattern) stream)
  (declare (ignore stream))
  ;; An image sits on the baseline, like a character.
  (values (clim:pattern-width object) (clim:pattern-height object) 0))

(defmethod draw-inline-object ((object clime:pattern) stream x y ascent)
  (clim:draw-pattern* stream object x (- y ascent)))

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
                           (clim:medium-text-style stream))
      ;; 整段失败按源码画：宽度给一个上限，长表达式不把行撑破。
      (let* ((style (clim:medium-text-style stream))
             (label (placeholder-label object))
             (width (text-string-width stream label style)))
        (values (min width 420) 12 4))))

(defmethod inline-object-presentation-type ((object doc:placeholder-object))
  (clim:presentation-type-of object))

(defun foreign-object-ink ()
  "缺包/未知对象的占位墨色：走 `error` face，主题没给就退回红色。"
  (or (with-noted-errors () (theme:face-ink :error :foreground nil))
      clim:+red+))

(defun placeholder-ink ()
  "Placeholder ink; the retired FOREIGN-OBJECT-INK name forwards here."
  (foreign-object-ink))

(defmethod draw-inline-object ((object doc:placeholder-object) stream
                               x y ascent)
  (declare (ignore ascent))
  (let* ((display (doc:placeholder-object-display object))
         (label (placeholder-label object))
         (ink (placeholder-ink))
         (style (clim:medium-text-style stream)))
    (if (eq display :glyph)
        (progn
          (clim:draw-text* stream label x y :ink ink :text-style style)
          (clim:draw-rectangle* stream x (- y 2)
                                (+ x (max 8 (text-string-width stream label style)))
                                (+ y 4)
                                :filled nil :ink ink))
        (let* ((width (min (text-string-width stream label style)
                           420)))
          (clim:draw-rectangle* stream x (- y 10)
                                (+ x width 4) (+ y 6)
                                :filled nil :ink ink)
          (clim:draw-text* stream label (+ x 2) (- y 1)
                           :ink ink :text-style style
                           :end (min (length label) 120))))
    object))
