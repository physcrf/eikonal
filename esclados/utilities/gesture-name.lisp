(cl:in-package #:eikonal.esclados.utils)

;;; This definition of gesture-name is not great.  It gives a strange
;;; result for gestures like (<char> :control).

(defgeneric gesture-name (gesture))

(defmethod gesture-name ((char character))
  (if (and (graphic-char-p char)
           (not (char= char #\Space)))
      (string char)
      (or (char-name char)
          char)))

(defun translate-name-and-modifiers (key-name modifiers)
  (with-output-to-string (s)
    (loop for (modifier name) on (list
                                  ;;(+alt-key+ "A-")
                                  eikonal.clim:+hyper-key+ "H-"
                                  eikonal.clim:+super-key+ "s-"
                                  eikonal.clim:+meta-key+ "M-"
                                  eikonal.clim:+control-key+ "C-")
          by #'cddr
          when (plusp (logand modifier modifiers))
            do (princ name s))
    (princ (cond ((typep key-name 'character)
                  (gesture-name key-name))
                 ((and (symbolp key-name)
                       (= (length (symbol-name key-name)) 1))
                  ;; C-f, not C-F: single-letter key names follow Emacs' spelling.
                  (string-downcase (symbol-name key-name)))
                 (t key-name))
           s)))

(defmethod gesture-name ((ev eikonal.clim:keyboard-event))
  (let* ((key-name (eikonal.clim:keyboard-event-key-name ev))
         (modifiers (eikonal.clim:event-modifier-state ev))
         (character (eikonal.clim:keyboard-event-character ev))
         (shifted-p (plusp (logand modifiers eikonal.clim:+shift-key+))))
    ;; The SDL2 backend deliberately carries the shifted logical character
    ;; (#\> for Meta+Shift+Period) so explicit (#\> :meta) gestures can match.
    ;; Showing the unshifted key name here made such an event look like M-.
    ;; even though M-., not M->, is the bound gesture.  Render the character
    ;; when Shift is present so key help and unbound messages agree with the
    ;; physical key.
    (if (and shifted-p (characterp character) (graphic-char-p character))
        (translate-name-and-modifiers character
                                      (logandc2 modifiers eikonal.clim:+shift-key+))
        (translate-name-and-modifiers key-name modifiers))))

(defmethod gesture-name ((gesture list))
  (cond ((eq (car gesture) :keyboard)
         (translate-name-and-modifiers (second gesture) (third gesture)))
        ;; Assume `gesture' is a list of gestures.
        (t (format nil "~{~A~#[~; ~; ~]~}"
                   (mapcar #'gesture-name gesture)))))

;;; GESTURE might be something like :CONTROL or :META.
(defmethod gesture-name ((gesture symbol))
  gesture)
