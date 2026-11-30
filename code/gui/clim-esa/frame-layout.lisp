;;; FRAME-LAYOUT --- one model for the frame's horizontal geometry.
;;;
;;; Before this file, SYNC-PANE-WIDTHS and PLACE-WINDOWS each called
;;; WINDOW-COLUMN-WIDTHS themselves, and RELAYOUT-FRAME called both.  They could
;;; disagree if the frame flags changed between the two calls, and the same
;;; computation was paid twice.  COMPUTE-FRAME-LAYOUT is now the one pure
;;; computation; the two stages consume a FRAME-LAYOUT instead of re-deriving
;;; widths.  The stages are still separate functions on purpose: one sets CLIM
;;; space requirements, the other places sheets (CLIM's rack placement is not
;;; trustworthy here).
(cl:in-package #:eikonal.editor.base)

(defstruct (frame-layout (:constructor %make-frame-layout))
  "The frame geometry a relayout is based on.

Pure data: no CLIM calls happen in COMPUTE-FRAME-LAYOUT.  WIDTH/HEIGHT are the
window dimensions at computation time; the three column widths are what
WINDOW-COLUMN-WIDTHS answered for CHAT-VISIBLE/EDITOR-VISIBLE/HELP-FULL."
  frame
  width height
  chat-visible editor-visible help-full
  chat-panel-width
  chat-width separator-width editor-width)

(defun compute-frame-layout (frame &key width height)
  "Compute FRAME's geometry once; WIDTH/HEIGHT default to the live window size."
  (multiple-value-bind (default-width default-height)
      (frame-window-dimensions frame)
    (let* ((width (or width default-width))
           (height (or height default-height))
           (chat-visible (frame-chat-visible-p frame))
           (editor-visible (frame-editor-visible-p frame))
           (help-full (frame-help-full-window-p frame))
           (chat-panel-width (frame-chat-column-width* frame)))
      (multiple-value-bind (chat-width separator-width editor-width)
          (window-column-widths width chat-visible editor-visible
                                help-full chat-panel-width)
        (%make-frame-layout
         :frame frame :width width :height height
         :chat-visible chat-visible
         :editor-visible editor-visible
         :help-full help-full
         :chat-panel-width chat-panel-width
         :chat-width chat-width
         :separator-width separator-width
         :editor-width editor-width)))))
