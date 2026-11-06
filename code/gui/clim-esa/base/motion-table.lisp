;;; The motion-table: scrolling, moving by item/word/sentence/expression, setting
;;; the mark, multi-cursor commands, and moving the cursor to the mouse.
(cl:in-package #:eikonal.editor.base)

(eikonal.clim:define-command-table motion-table)

(defmacro define-motion-command (name (&rest extra-parameters) &body body)
  `(define-buffer-command (,name motion-table) ,extra-parameters
     ,@body))

;;; View

(eikonal.editor.base:define-command (com-scroll :command-table motion-table)
    ((amount 'integer))
  (let ((pane   (frame:current-window))
        (buffer (current-buffer)))
    (scroll pane amount 0)
    (unless (> (edit:site-count buffer) 1)
      (move-cursor-to-viewport pane))))
(define-command-specializations (motion-table com-scroll)
  (com-scroll-down ( 10) (#\v :control))
  (com-scroll-up   (-10) (#\v :meta)))

;;; 翻页。和 C-v / M-v 一样只滚视口，但一次走一屏：视口首尾行号之差减一，留一行
;;; 重叠，和 Emacs 的 scroll-up / scroll-down 手感一致。PLAIN-TEXT 面板（帮助、补全）
;;; 走这张表；document surface 有自己的像素翻页命令，见 DOCUMENT-SURFACE-MOTION。
(defun viewport-page-line-count (pane)
  "PANE 一屏能滚多少行：视口首尾行号之差减一（留一行重叠），至少一行。"
  (multiple-value-bind (left-column top-line right-column bottom-line)
      (viewport-area pane)
    (declare (ignore left-column right-column))
    (max 1 (1- (- bottom-line top-line)))))

(eikonal.editor.base:define-command (com-scroll-page :command-table motion-table)
    ((direction 'direction))
  (let ((pane (frame:current-window)))
    (scroll pane
            (* (ecase direction (:forward 1) (:backward -1))
               (viewport-page-line-count pane))
            0)))
(define-command-specializations (motion-table com-scroll-page)
  (com-scroll-page-down (:direction :forward)  (:page-down))
  (com-scroll-page-up   (:direction :backward) (:page-up)))
(bind-key 'motion-table '(:next) 'com-scroll-page-down)
(bind-key 'motion-table '(:prior) 'com-scroll-page-up)

;;; Basic movement

(define-motion-command com-move (&key (unit 'unit) (direction 'direction))
  (edit:perform buffer 'edit:move unit direction))

(define-command-specializations (motion-table com-move)
  ;; Buffer structure units
  (com-forward-item                 (:unit edit:item                    :direction :forward))
  (com-backward-item                (:unit edit:item                    :direction :backward))
  (com-end-of-line                  (:unit edit:line-boundary           :direction :forward)  (#\e :control))
  (com-beginning-of-line            (:unit edit:line-boundary           :direction :backward) (#\a :control))
  (com-next-line                    (:unit edit:line                    :direction :forward))
  (com-previous-line                (:unit edit:line                    :direction :backward))
  (com-end-of-buffer                (:unit edit:buffer-boundary         :direction :forward)  (#\> :meta))
  (com-beginning-of-buffer          (:unit edit:buffer-boundary         :direction :backward) (#\< :meta))
  ;; Prose units
  (com-forward-word                 (:unit edit:word                    :direction :forward))
  (com-backward-word                (:unit edit:word                    :direction :backward))
  (com-forward-sentence             (:unit edit:sentence                :direction :forward)  (#\e :meta))
  (com-backward-sentence            (:unit edit:sentence                :direction :backward) (#\a :meta))
  (com-forward-paragraph            (:unit edit:paragraph               :direction :forward))
  (com-backward-paragraph           (:unit edit:paragraph               :direction :backward))
  ;; Expressions
  (com-forward-expression           (:unit edit.exp:expression          :direction :forward)  (#\f :control :meta))
  (com-backward-expression          (:unit edit.exp:expression          :direction :backward) (#\b :control :meta))
  (com-forward-toplevel-expression  (:unit edit.exp:toplevel-expression :direction :forward)  (#\e :control :meta))
  (com-backward-toplevel-expression (:unit edit.exp:toplevel-expression :direction :backward) (#\a :control :meta)))

;;; The arrow keys.  SDL2 reports them as the key names :LEFT and :RIGHT with no
;;; character (they produce no text input event), so a gesture written as the
;;; #\Left character could never match.  Until now only the control-modified
;;; forms had a binding (transform-table's eject/absorb), and a bare arrow key
;;; raised UNBOUND-GESTURE-SEQUENCE ("... is not bound").  The arrows
;;; move by one buffer item.
(bind-key 'motion-table '(:right) 'com-forward-item)
(bind-key 'motion-table '(:left) 'com-backward-item)

;;; The up/down arrow keys.  SDL2 reports them as the key names :UP / :DOWN with
;;; no character, the same as :LEFT / :RIGHT above.  They must **not** move by
;;; buffer line: a long line is shown as several display rows by soft wrap, so
;;; a buffer-line jump skips the rows in between.  Move by display row instead - the same geometry the pointer's hit
;;; test uses (VIEW-POSITION-AT-PIXEL): ask the view where the caret is, walk one
;;; row's height up or down, and ask it which (line, column) is there.  A row is
;;; one ascent plus one descent tall and the rows of a line are stacked without
;;; a gap, so the row's top plus its height is exactly the next row's top.
(defun display-row-neighbor (view line column direction)
  "The (line, column) one display row from (LINE, COLUMN) on VIEW, as two values.
DIRECTION is :forward (down) or :backward (up)."
  (multiple-value-bind (x y ascent descent)
      (view-position-pixels view line column)
    (view-position-at-pixel
     view x
     (+ (view-line-top view line) y
        (ecase direction
          (:forward (+ ascent descent))
          ;; One pixel into the row above: at the exact boundary Y is still
          ;; inside the caret's own row (see ROW-AT-Y-IN-LAYOUT).
          (:backward -1))))))

(define-motion-command com-move-display-line (&key (direction 'direction))
  (let ((view (eikonal.clim:stream-default-view (frame:current-window))))
    (dolist (site (edit:sites buffer))
      (let ((cursor (edit:point site)))
        (multiple-value-bind (line column)
            (display-row-neighbor view
                                  (eikonal.cluffer:line-number cursor)
                                  (eikonal.cluffer:cursor-position cursor)
                                  direction)
          (edit:move-cursor-to-line cursor line column)
          ;; The move did not go through PERFORM (see the helper above), so the
          ;; site's preferred column has to follow by hand - otherwise a later
          ;; C-n / C-p would jump back to a column from before the arrow.
          (setf (edit:preferred-column site) column))))))

(define-command-specializations (motion-table com-move-display-line)
  (com-next-display-line     (:direction :forward)  (:down))
  (com-previous-display-line (:direction :backward) (:up)))

;;; Global convenience keys (user 2026-10-22): C-up/down by paragraph; C-a / C-e are
;;; bound above (line start/end). fundamental-table inherits motion-table, so these
;;; work in plain text and every mode.
;;;
;;; C-left/right word motion is bound in WORD-MOTION.LISP: there the **same**
;;; COM-MOTION-WORD-* command serves document surfaces and plain buffers (both use
;;; `NEXT-WORD-BOUNDARY`, see WB1), instead of pointing motion-table at the
;;; EDIT:WORD unit.  `com-forward-word` / `com-backward-word` stay for M-x and
;;; library-internal paths.
(bind-key 'motion-table '(:up :control) 'com-backward-paragraph)
(bind-key 'motion-table '(:down :control) 'com-forward-paragraph)

(define-motion-command com-back-to-indentation ()
  (edit:perform buffer 'edit:back-to-indentation))
(bind-key 'motion-table '(#\m :meta) 'com-back-to-indentation)

(define-motion-command com-set-the-mark ()
  (edit:perform buffer 'edit:set-mark-or-toggle-active))
;;; C-SPC is deliberately unbound: Ctrl+Space toggles the IME and would clash
;;; (user 2026-10-26). The command stays for M-x; Shift+arrow selection still works.

(define-motion-command com-exchange-cursor-and-mark ()
  (edit:perform buffer 'edit:exchange-point-and-mark))
(tbl:set-key `(com-exchange-cursor-and-mark)
             'motion-table
             '((#\x :control) (#\x :control)))

(define-motion-command com-mark-object (&key (unit      'unit)
                                             (direction 'direction))
  (edit:perform buffer 'edit:mark-object unit direction))

(define-command-specializations (motion-table com-mark-object)
  ;; Buffer structure units
  (com-mark-item                (:unit edit:item                    :direction :forward))
  (com-mark-line                (:unit edit:line                    :direction :forward))
  (com-mark-whole-buffer        (:unit edit:buffer                  :direction :forward))
  ;; Prose units
  (com-mark-word                (:unit edit:word                    :direction :forward) (#\@ :meta))
  (com-mark-sentence            (:unit edit:sentence                :direction :forward))
  (com-mark-paragraph           (:unit edit:paragraph               :direction :forward) (#\h :meta))
  ;; Expression
  (com-mark-expression          (:unit edit.exp:expression          :direction :forward) (#\Space :meta :control))
  (com-mark-toplevel-expression (:unit edit.exp:toplevel-expression :direction :forward) (#\h :meta :control)))

;;; Cursor commands TODO: different table

(defun pointer-event-view (event)
  "The eikonal view of the pane a pointer EVENT was delivered to, or NIL.

A pointer event goes to the innermost sheet under the pointer, which is the text
pane for a click on the text and the menu bar, the left gutter, the info pane or
the minibuffer for a click anywhere else.  Those panes are ordinary CLIM panes
whose default view is +TEXTUAL-VIEW+, and VIEW-POSITION-AT-PIXEL has no method
for it: the error escaped the command loop and the window froze for good (see the
ERROR clause of TOP-LEVEL).  A click that is not on the text has nothing to
point at, so answer NIL and let the caller do nothing."
  (when event
    ;; T8d-3：视图层已删除，文本区不再有 presentation 可点。
    nil))

(define-motion-command com-add-cursor (&key (unit      'unit)
                                            (direction 'direction))
  (edit:push-site-relative buffer unit direction))
(bind-key 'motion-table '(#\+ :meta) 'com-add-cursor :unit edit:line :direction :forward)

(eikonal.editor.base:define-command (com-add-cursor-at-pointer :command-table motion-table)
    (&key (buffer 'buffer :default (current-buffer))
          (event  t))
  (let ((view (pointer-event-view event)))
    (when view
      ;; The view knows where its lines and columns are; dividing the pixel by
      ;; one text-style width is only right for a monospaced grid.
      (multiple-value-bind (line-number column-number)
          (view-position-at-pixel view
                                  (eikonal.clim:pointer-event-x event)
                                  (eikonal.clim:pointer-event-y event))
        (edit:push-site-at buffer line-number column-number)))))

(eikonal.clim:define-gesture-name :add-cursor :pointer-button-press
  (:left :shift :control))

(eikonal.clim:define-presentation-to-command-translator blank-area->com-add-cursor-at-pointer
    (eikonal.clim:blank-area com-add-cursor-at-pointer motion-table :gesture :add-cursor)
    (event)
  (list :event event))

(define-motion-command com-pop-cursor ()
  (edit:pop-site buffer))
(bind-key 'motion-table '(#\- :meta) 'com-pop-cursor)

;;; TODO: this will become more useful once we present cursors with
;;; the `cursor' presentation type.
(eikonal.editor.base:define-command (com-remove-cursor :command-table motion-table
                                        :name          t)
    ((site 'cursor :gesture (:delete))
     &key (buffer 'buffer :default (current-buffer)))
  (edit:remove-site site buffer))

;;; TODO: this will become more useful once we present cursors with
;;; the `cursor' presentation type.
(eikonal.editor.base:define-command (com-choose-primary-cursor :command-table motion-table
                                                :name          t)
    ((site 'cursor :gesture (:select))
     &key (buffer 'buffer :default (current-buffer)))
  (loop :until (eq site (edit:site buffer))
        :do (edit:rotate-sites buffer :forward)))

(define-motion-command com-rotate-cursors (&key (direction 'direction))
  (edit:rotate-sites buffer direction))
(bind-key 'motion-table '(#\= :meta) 'com-rotate-cursors :direction :forward)

(define-motion-command com-remove-other-cursors ()
  (edit:remove-other-sites buffer))

(eikonal.editor.base:define-command (com-move-to-pointer :command-table motion-table)
    (&key (buffer 'buffer :default (current-buffer))
          (event  t))
  (let ((view (pointer-event-view event)))
    (when view
      (let ((site (edit:site buffer)))
        (multiple-value-bind (line-number column-number)
            (view-position-at-pixel view
                                    (eikonal.clim:pointer-event-x event)
                                    (eikonal.clim:pointer-event-y event))
          (edit:perform site 'edit:move-cursor-to-line line-number column-number))))))

(eikonal.clim:define-presentation-to-command-translator blank-area->com-move-to-pointer
    (eikonal.clim:blank-area com-move-to-pointer motion-table :gesture :select)
    (event)
  (list :event event))

;;; An inline object under the pointer wins over the blank-area caret click.
;;; The text pane cannot use HANDLE-EVENT for this: pointer presses are read by
;;; the command loop and translated from BLANK-AREA, so the decision belongs in
;;; a translator.  The tester asks the view whether an object's box contains the
;;; pixel; when it does, the object gets INLINE-OBJECT-CLICK (a formula focuses
;;; the clicked subexpression).  An object with no click method (an image, a
;;; link) falls back to the ordinary caret move, so adding this translator does
;;; not make those objects swallow clicks.

(defun inline-object-at-event-p (event)
  (let ((view (pointer-event-view event)))
    (when view
      (multiple-value-bind (object line column x y)
          (view-inline-object-at-pixel
           view (eikonal.clim:pointer-event-x event)
           (eikonal.clim:pointer-event-y event))
        (declare (ignore line column x y))
        (not (null object))))))

(eikonal.editor.base:define-command (com-click-inline-object :command-table motion-table)
    (&key (event t))
  (let ((view (and event (pointer-event-view event))))
    (when view
      (multiple-value-bind (object line column x y)
          (view-inline-object-at-pixel
           view (eikonal.clim:pointer-event-x event)
           (eikonal.clim:pointer-event-y event))
        (when object
          (if (inline-object-click object (eikonal.clim:event-sheet event)
                                   line column x y)
              ;; The object owns the click.  Put the buffer caret on its item,
              ;; so the character/deletion commands that follow see the object
              ;; at point (the structural editor's remembered target is what
              ;; selects the subexpression).
              (let ((buffer (view-buffer view)))
                (when buffer
                  (edit:move-cursor-to-line (edit:point buffer) line column)))
              ;; The object does not handle clicks (image, link, ...): keep the
              ;; old behaviour and put the caret where the pointer is.
              (com-move-to-pointer :event event)))))))

(eikonal.clim:define-presentation-to-command-translator
    blank-area->com-click-inline-object
    (eikonal.clim:blank-area com-click-inline-object motion-table
     :gesture :select
     :priority 10
     :tester ((object event)
              (declare (ignore object))
              (inline-object-at-event-p event)))
    (event)
  (list :event event))

;;; TODO move to some other command table
