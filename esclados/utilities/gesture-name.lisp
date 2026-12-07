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
    ;; 顺序与 `HELP-MODIFIER-PREFIX'（`help-keys.lisp'）一致：C- M- S- s- H-。
    ;; 以前这里是 H- s- M- C-，于是同一个键在帮助页写 `C-M-S-x'、在未绑定消息里
    ;; 写 `M-C-S-x'（2026-12-07 写检查时撞出来的）。
    (loop for (modifier name) on (list
                                  ;;(+alt-key+ "A-")
                                  eikonal.clim:+control-key+ "C-"
                                  eikonal.clim:+meta-key+ "M-"
                                  eikonal.clim:+shift-key+ "S-"
                                  eikonal.clim:+super-key+ "s-"
                                  eikonal.clim:+hyper-key+ "H-")
          by #'cddr
          when (plusp (logand modifier modifiers))
            do (princ name s))
    (princ (cond ((typep key-name 'character)
                  (gesture-name key-name))
                 ((and (symbolp key-name)
                       (= (length (symbol-name key-name)) 1))
                  ;; C-f, not C-F: single-letter key names follow Emacs' spelling.
                  (string-downcase (symbol-name key-name)))
                 ;; 多字符键名写成 `:backspace' → `<backspace>'：`PRINC' 一个符号给的是
                 ;; 大写名（`C-S-BACKSPACE'），和帮助页（`BS'）、M-x（`<backspace>'）都
                 ;; 不一致。这里跟随那两处的**兜底**写法（`help-keys.lisp' 与
                 ;; `extended-command.lisp' 的 `format "<~(~a~)>"'）。
                 ((symbolp key-name)
                  (format nil "<~(~a~)>" key-name))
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
