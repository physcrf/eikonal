(cl:in-package #:eikonal.esclados.event.handling)

(defgeneric convert-to-gesture (eikonal.clim:event))

(setf (documentation 'convert-to-gesture 'function)
      (format nil "Convert `event' (which must be an input event) to~@
                   a CLIM gesture, or NIL, if this is not possible."))

(defmethod convert-to-gesture ((ev eikonal.clim:event))
  nil)

(defmethod convert-to-gesture ((ev character))
  ev)

(defmethod convert-to-gesture ((ev symbol))
  ev)

;;; This is dubious. -- jd 2022-12-22
;;;
;;; Local change: McCLIM's SDL2 backend deliberately reports no character on a
;;; key event - the character is delivered separately by the text input event
;;; (see Backends/SDL2/text-input.lisp and keyboard.lisp).  Editing keys such
;;; as Return, Backspace, Tab and Space are the exception: SDL2 emits no text
;;; input event for them, so their events carry only the standard key name.
;;; Commands bind those keys by character (i.e (#\Return)), which could never
;;; match the event, so translate the key name back to the character it
;;; produces.
;;; NOTE :SPACE is deliberately absent.  SDL2 DOES report a text input event
;;; for the space key, so an unmodified Space already arrives twice - once as a
;;; key event and once as a text input event.  Mapping the key name here would
;;; turn BOTH of them into #\space and insert two spaces.  A modified Space
;;; (C-Space) does need the character, because a command modifier suppresses
;;; the text input event, but that case cannot be expressed in this table -
;;; it needs the same modifier test as TEXT-INPUT-MODIFIER-P in
;;; Backends/SDL2/keyboard.lisp.  See also *KEY-NAME->CHARACTER* there, where
;;; the editing keys are handled on the backend side.
(defparameter *key-name->character*
  '((:return    . #\return)
    (:backspace . #\backspace)
    (:tab       . #\tab)
    (:delete    . #\delete)))

(defun key-event-character-or-name (event)
  "The character produced by EVENT, or its standard key name as a fallback."
  (or (eikonal.clim:keyboard-event-character event)
      (cdr (assoc (eikonal.clim:keyboard-event-key-name event)
                  *key-name->character*))
      event))

(defmethod convert-to-gesture ((eikonal.clim:event eikonal.clim:key-press-event))
  (let ((modifiers (eikonal.clim:event-modifier-state eikonal.clim:event)))
    (when (or (zerop modifiers)
              (eql modifiers eikonal.clim:+shift-key+))
      (let ((char (key-event-character-or-name eikonal.clim:event)))
        (if (eql char #\return)
            #\newline
            char)))))

(defmethod convert-to-gesture ((ev eikonal.clim:pointer-button-press-event))
  ev)
