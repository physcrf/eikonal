;;; check-chat-formula-input.lisp --- DR1: a formula-only message keeps its LaTeX.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-chat-formula-input.lisp
;;;
;;; CM3 T5 changed a formula's CONTENT projection (`DOCUMENT-OBJECT-PLAIN-TEXT')
;;; to the empty string; the LaTeX now lives in the DISPLAY projection
;;; (`DOCUMENT-OBJECT-DISPLAY-TEXT': $...$ inline, \[...\] display).  The chat
;;; input used `BASE:BUFFER-TEXT' / `DOCUMENT-PLAIN-TEXT' for both the send text
;;; and the "is the composer empty?" placeholder check, so a message consisting
;;; only of a formula was sent as nothing (and the placeholder was still drawn
;;; over it).  `CHAT-INPUT-TEXT' now uses `DOCUMENT-RENDERED-TEXT'.
;;;
;;; Manual probe, not part of `make test'.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(defvar *failures* 0)
(defvar *checks* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun formula-document (style)
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-inline-object
                 (eikonal.math:make-math-formula
                  (eikonal.math:seq #\x #\= 1)
                  :style style)))))

(let* ((inline (formula-document :inline))
       (display (formula-document :display))
       (empty (eikonal.document:make-simple-document)))
  (check "CM3 T5：公式的 content/plain 投影是空串"
         (and (string= "" (eikonal.document:document-plain-text inline))
              (string= "" (eikonal.document:document-plain-text display)))
         (format nil "inline=~s display=~s"
                 (eikonal.document:document-plain-text inline)
                 (eikonal.document:document-plain-text display)))
  (let ((text (eikonal.editor.chat::chat-input-text inline)))
    (check "行内公式的发送投影保留 $...$"
           (and text (search "$x=1$" text))
           text))
  (let ((text (eikonal.editor.chat::chat-input-text display)))
    (check "display 公式的发送投影保留 \\[...\\]"
           (and text (search "\\[x=1\\]" text))
           text))
  (check "空输入仍然是空串（占位还能出现）"
         (string= "" (eikonal.editor.chat::chat-input-text empty))
         (format nil "~s" (eikonal.editor.chat::chat-input-text empty))))

(format t "~&@@@ CHAT-FORMULA-INPUT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-FORMULA-INPUT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-FORMULA-INPUT-FAILED~%") (uiop:quit 1)))
