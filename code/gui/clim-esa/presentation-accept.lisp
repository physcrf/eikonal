;;; ACCEPT: one pending presentation type, the next click (or a typed path)
;;; returns a handle.
;;;
;;; CLIM's own ACCEPT is not usable here (the mini buffer is not an interactor
;;; pane; see EXTENDED-COMMAND.LISP).  The document surface already resolves
;;; node paths for the cursor, so accept is built on that: the target pane keeps
;;; a pending kind, the next left click resolves the deepest matching path
;;; prefix, and the keyboard falls back to typing a path or a kind name in the
;;; mini buffer.  Esc cancels; a click on the wrong kind is refused and the
;;; accept stays pending.
;;;
;;; The pending state is global because this process has one frame.  It is
;;; cleared in an unwind-protect, so a command error cannot leave a pane stuck
;;; waiting for an object.
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; Candidate segments (recorded by the last full frame)
;;; ---------------------------------------------------------------------------

(defun presentation-accept-candidate-segments (pane kind)
  "All painted segments whose kind is a KIND, or a subset of it.

Segments are (KIND HANDLE X1 Y1 X2 Y2) from the last recorded frame.  A text
node has one segment per painted line; all of them are returned so the highlight
covers every line, and they share one handle (the paint handle cache)."
  (remove-if-not
   (lambda (segment)
     (eikonal.presentation:presentation-kind-subtype-p (first segment) kind))
   (pane-presentation-segments pane)))

(defun presentation-accept-candidate-handles (pane kind)
  "The distinct live handles among PANE's candidate segments, in paint order.

A handle whose document moved under it (an edit landed while the accept was
pending) is dropped here rather than offered as a candidate; the click path
always builds a fresh handle, so a stale cache cannot make a command act on the
wrong node."
  (remove-if-not
   #'eikonal.presentation:presentation-handle-valid-p
   (remove-duplicates
    (mapcar #'second (presentation-accept-candidate-segments pane kind))
    :test #'eq)))

(defun presentation-accept-content-y (pane-y scroll)
  "Convert a pane Y from a click to layout Y.

The display paints with `draw-y = INSET - SCROLL`, so a click at PANE-Y is at
layout `PANE-Y - INSET + SCROLL`.  Kept as a function so the scroll sign has one
testable answer (see CHECK-PRESENTATION)."
  (- pane-y (- +document-surface-inset+ scroll)))

;;; ---------------------------------------------------------------------------
;;; Click resolution
;;; ---------------------------------------------------------------------------

(defun presentation-accept-object-click (pane x y content-y layout document kind)
  "对象内部 kind（公式子式/算子）的点击：优先用上一帧记录的段矩形。

段缓存里的 X1/Y1/X2/Y2 已经是 pane 坐标，handle 也带着 :INTERNAL-PATH；
这比再按对象盒的局部坐标猜一遍可靠。公式整体（:MATH-FORMULA）只接受整条公式
的段，不会把子式段当成整条公式。"
  (let ((found nil))
    ;; 段缓存是 pane 坐标；对象盒回退用 content-y（layout 坐标）。
    (dolist (segment (pane-presentation-segments pane))
      (destructuring-bind (segment-kind handle x1 y1 x2 y2) segment
        (when (and (<= x1 x) (<= x x2) (<= y1 y) (<= y y2))
          (setf found
                (cond
                  ((eq kind :math-formula)
                   (and (eq segment-kind :math-formula) handle))
                  ((eikonal.presentation:presentation-kind-subtype-p
                    segment-kind kind)
                   handle)))
          (when found (return)))))
    (or found
        ;; 段缓存可能还没有（例如刚 set session 没画过）：退回对象盒 + 子盒命中。
        (multiple-value-bind (box object index)
            (document-surface-object-box-at-pixel layout x content-y document)
          (when box
            (let* ((local-x (- x (document-layout-box-x box)))
                   (local-y (- content-y (document-layout-box-y box)))
                   (source (ignore-errors
                            (inline-object-sub-box-source-at object local-x local-y
                                                             :stream pane)))
                   (actual (and source
                                (eikonal.presentation:inline-object-sub-box-presentation-kind
                                 object source))))
              (cond
                ((and actual
                      (eikonal.presentation:presentation-kind-subtype-p actual kind))
                 (eikonal.presentation:make-presentation-handle
                  document (vector index)
                  (eikonal.presentation:document-presentation-revision document)
                  actual
                  :parameters (list :internal-path source)))
                ((eq kind :math-formula)
                 (eikonal.presentation:make-presentation-handle
                  document (vector index)
                  (eikonal.presentation:document-presentation-revision document)
                  :math-formula))
                (t nil))))))))

(defmethod presentation-accept-click ((pane document-surface-pane) x y)
  "Resolve a click on PANE while an accept is pending.

Always consumes the click: a wrong-kind click must not move the caret or start
a selection underneath the pending accept."
  (let ((state *presentation-accept-state*))
    (when (and state (eq pane (presentation-accept-state-pane state)))
      (let* ((layout (document-surface-layout pane))
             (session (document-surface-session pane))
             (document (and session (base:session-document session)))
             (scroll (and session
                          (base:view-state-scroll (base:session-view-state session)))))
        (cond
          ((or (null document) (null layout))
           (eikonal.clim:beep)
           (mini:display-message "这一块还没有文档，没法取对象。"))
          (t
           ;; Pane Y -> layout Y: pane-y = line-y + (INSET - SCROLL), so
           ;; layout-y = pane-y - INSET + SCROLL.  Writing (INSET + SCROLL) here
           ;; is off by 2*SCROLL once the document is scrolled.
           (let* ((content-y (presentation-accept-content-y y scroll))
                  (kind (presentation-accept-state-kind state))
                  (layout-x (- x +document-surface-inset+)))
             (if (eikonal.presentation:presentation-kind-object-internal-p kind)
                 (let ((handle (presentation-accept-object-click
                                pane x y content-y layout document kind)))
                   (if handle
                       (setf (presentation-accept-state-result state) handle)
                       (progn
                         (eikonal.clim:beep)
                         (mini:display-message "这里不是 ~a。"
                                               (presentation-kind-label kind)))))
                 (multiple-value-bind (path offset)
                     (eikonal.typesetting:layout-path-at layout layout-x content-y)
                   (declare (ignore offset))
                   (let ((handle (and path
                                      (presentation-handle-at-layout-path
                                       document path kind))))
                     (cond
                       (handle
                        (setf (presentation-accept-state-result state) handle))
                       (path
                        (eikonal.clim:beep)
                        (mini:display-message "这里不是 ~a。"
                                              (presentation-kind-label kind)))
                       (t
                        (eikonal.clim:beep)
                        (mini:display-message "请点一个 ~a。"
                                              (presentation-kind-label kind)))))))))))
      t)))

;;; ---------------------------------------------------------------------------
;;; Candidate highlight (not CLIM's default black box)
;;; ---------------------------------------------------------------------------

(defun presentation-candidate-ink ()
  "A thin blue outline for accept candidates."
  (or (ignore-errors (theme:face-ink :link :foreground nil))
      eikonal.clim:+blue+))

(defmethod paint-presentation-candidates ((pane document-surface-pane) layout draw-y)
  "Outline every accepted-kind segment recorded in PANE's last full frame.

The segments already carry pane coordinates (the paint stream's x/y), so this is
a draw-only pass: it does not remeasure the layout and does not record anything.
CLIM's default hover highlight is suppressed for node types (see GUI-COMMANDS)."
  (declare (ignore layout draw-y))
  (let ((state *presentation-accept-state*))
    (when (and state (eq pane (presentation-accept-state-pane state)))
      (let ((ink (presentation-candidate-ink)))
        (dolist (segment (presentation-accept-candidate-segments
                          pane (presentation-accept-state-kind state)))
          (destructuring-bind (kind handle x1 y1 x2 y2) segment
            (declare (ignore kind handle))
            (when (and (< x1 x2) (< y1 y2))
              (eikonal.clim:draw-rectangle* pane x1 y1 x2 y2
                                            :filled nil
                                            :line-thickness 2
                                            :ink ink))))))))

;;; ---------------------------------------------------------------------------
;;; Keyboard fallback and the accept loop
;;; ---------------------------------------------------------------------------

(defun %accept-redraw-prompt (state)
  "Show the prompt plus what the user has typed in the mini buffer."
  (let* ((stream (presentation-accept-state-stream state))
         (text (presentation-accept-state-text state))
         (line (format nil "~a~@[ [~a]~]"
                       (presentation-accept-state-prompt state)
                       (and (plusp (length text)) text))))
    (eikonal.clim:window-clear stream)
    (format stream "~a" line)
    (finish-output stream)
    (ignore-errors (mini:show-minibuffer-prompt line :pane stream))))

(defun %parse-internal-path-string (text)
  "把 "0.0" / "0/0" 读成公式内部路径列表；空串 NIL。"
  (when (and text (plusp (length text)))
    (let ((parts (remove "" (uiop:split-string text :separator '(#\. #\/))
                         :test #'string=)))
      (when parts
        (mapcar (lambda (part)
                  (or (parse-integer part :junk-allowed t)
                      (error "读不出子式路径 ~a。" text)))
                parts)))))

(defun %accept-object-internal-handle (document text kind)
  "对象内部 kind 的键盘路径：DOCPATH:INTERNAL，如 1:0.0。

返回 (values HANDLE MESSAGE)。公式整体仍可只输 DOCPATH。"
  (let ((colon (position #\: text)))
    (cond
      ((null colon)
       (if (eq kind :math-formula)
           (values (presentation-handle-at-layout-path
                    document (parse-presentation-path-string text) kind)
                   nil)
           (values nil "子式路径要写成 文档路径:子式路径，如 1:0.0。")))
      (t
       (let* ((document-path (parse-presentation-path-string
                              (subseq text 0 colon)))
              (internal (ignore-errors
                         (%parse-internal-path-string
                          (subseq text (1+ colon)))))
              (node (and document-path
                         (eikonal.document:document-node-at-path
                          document document-path))))
         (cond
           ((or (null node)
                (not (eq (eikonal.document:node-kind node) :inline-object)))
            (values nil (format nil "路径 ~a 不是行内对象。" text)))
           ((and (eq kind :math-formula) (null internal))
            (values (eikonal.presentation:make-presentation-handle
                     document document-path
                     (eikonal.presentation:document-presentation-revision document)
                     :math-formula)
                    nil))
           ((null internal)
            (values nil "缺少子式路径。"))
           (t
            (let* ((object (eikonal.document:node-object node))
                   (actual (eikonal.presentation:inline-object-sub-box-presentation-kind
                            object internal)))
              (if (and actual
                       (eikonal.presentation:presentation-kind-subtype-p actual kind))
                  (values (eikonal.presentation:make-presentation-handle
                           document document-path
                           (eikonal.presentation:document-presentation-revision document)
                           actual :parameters (list :internal-path internal))
                          nil)
                  (values nil (format nil "子式 ~a 不是 ~a。"
                                      (subseq text (1+ colon))
                                      (presentation-kind-label kind))))))))))))

(defun %accept-handle-for-path (document path kind)
  "A handle for PATH when its node is accepted by KIND, else NIL."
  (presentation-handle-at-layout-path document path kind))

(defun %accept-resolve-typed (state)
  "Resolve the typed text to (values HANDLE MESSAGE); HANDLE NIL on failure."
  (let* ((document (let* ((session (document-surface-session
                                   (presentation-accept-state-pane state))))
                     (and session (base:session-document session))))
         (kind (presentation-accept-state-kind state))
         (text (string-trim '(#\Space #\Tab #\Return #\Newline)
                            (presentation-accept-state-text state)))
         (candidates (presentation-accept-candidate-handles
                      (presentation-accept-state-pane state) kind)))
    (cond
      ((null document)
       (values nil "这一块还没有文档，没法取对象。"))
      ((zerop (length text))
       (cond ((= 1 (length candidates)) (values (first candidates) nil))
             ((null candidates) (values nil "没有候选对象；请点一个或输入路径。"))
             (t (values nil (format nil "有 ~d 个候选；请输入路径或名字。"
                                    (length candidates))))))
      (t
       (if (eikonal.presentation:presentation-kind-object-internal-p kind)
           (%accept-object-internal-handle document text kind)
           (let ((path (parse-presentation-path-string text)))
             (cond
               (path
                (let ((handle (%accept-handle-for-path document path kind)))
                  (if handle
                      (values handle nil)
                      (values nil (format nil "路径 ~a 不是 ~a。"
                                          text (presentation-kind-label kind))))))
               ((eikonal.presentation:presentation-kind-for-type
                 (intern (string-upcase text) :keyword))
                (let* ((wanted (eikonal.presentation:presentation-kind-for-type
                                (intern (string-upcase text) :keyword)))
                       (matching
                         (remove-if-not
                          (lambda (handle)
                            (eikonal.presentation:presentation-kind-subtype-p
                             (eikonal.presentation:presentation-handle-kind handle)
                             wanted))
                          candidates)))
                  (cond ((= 1 (length matching)) (values (first matching) nil))
                        ((null matching) (values nil (format nil "没有 ~a 候选。" text)))
                        (t (values nil (format nil "有 ~d 个 ~a 候选；请输入路径。"
                                               (length matching) text))))))
               (t
                (values nil (format nil "读不出 ~a：输入路径（如 1.0）或类型名。"
                                    text))))))))))

(defun accept-presentation (pane kind &key (prompt nil))
  "Wait for the next accepted presentation on PANE; return (values HANDLE CANCELLED).

PANE is a DOCUMENT-SURFACE-PANE.  KIND is a keyword from the kind table.  Clicks
are resolved by the pointer handler (PRESENTATION-ACCEPT-CLICK); the keyboard is
read from the frame's mini buffer, so the same interaction can type a path such
as 1.0.  Esc or C-g cancels.  The pane is refreshed when the accept starts and
ends so the candidate highlight is painted and then removed."
  (let* ((frame (eikonal.clim:pane-frame pane))
         (stream (eikonal.clim:frame-standard-input frame))
         (label (presentation-kind-label kind))
         (state (%make-presentation-accept-state
                 :pane pane
                 :kind kind
                 :stream stream
                 :prompt (or prompt
                             (format nil "点一个 ~a，或输入路径/名字（Esc 取消）: "
                                     label)))))
    (when *presentation-accept-state*
      (error "已经有 pending accept：~a"
             (presentation-accept-state-kind *presentation-accept-state*)))
    (setf *presentation-accept-state* state)
    (unwind-protect
         (progn
           (%accept-redraw-prompt state)
           (ignore-errors (document-surface-refresh pane))
           (loop
             (cond
               ((presentation-accept-state-cancelled state)
                (return-from accept-presentation (values nil t)))
               ((presentation-accept-state-result state)
                (return-from accept-presentation
                  (values (presentation-accept-state-result state) nil))))
             (let* ((raw (eikonal.clim:read-gesture :stream stream :timeout 0.05)))
               (when raw
                 (let ((gesture (gesture-char-or-key-name raw)))
                   (cond
                     ((or (and (characterp gesture) (char= gesture #\Escape))
                          (eq gesture :escape)
                          (gesture-control-key-p raw '(:g)))
                      (setf (presentation-accept-state-cancelled state) t))
                     ((or (eikonal.clim:activation-gesture-p raw)
                          (and (characterp gesture)
                               (or (char= gesture #\Return)
                                   (char= gesture #\Newline)))
                          (member gesture '(:return :newline :enter :kp-enter :linefeed)
                                  :test #'eq))
                      (multiple-value-bind (handle message)
                          (%accept-resolve-typed state)
                        (if handle
                            (setf (presentation-accept-state-result state) handle)
                            (progn
                              (eikonal.clim:beep)
                              (mini:display-message "~a" message)
                              (%accept-redraw-prompt state)))))
                     ((or (and (characterp gesture)
                               (char= gesture #\Tab))
                          (eq gesture :tab))
                      (let ((candidates (presentation-accept-candidate-handles
                                         pane kind)))
                        (if (= 1 (length candidates))
                            (setf (presentation-accept-state-result state)
                                  (first candidates))
                            (eikonal.clim:beep))))
                     ((or (and (characterp gesture)
                               (or (char= gesture #\Backspace)
                                   (char= gesture #\Rubout)))
                          (member gesture '(:backspace :delete) :test #'eq))
                      (let ((text (presentation-accept-state-text state)))
                        (when (plusp (length text))
                          (setf (presentation-accept-state-text state)
                                (subseq text 0 (1- (length text))))
                          (%accept-redraw-prompt state))))
                     ((and (characterp gesture) (graphic-char-p gesture))
                      (setf (presentation-accept-state-text state)
                            (concatenate 'string
                                         (presentation-accept-state-text state)
                                         (string gesture)))
                      (%accept-redraw-prompt state))
                     (t
                      (eikonal.clim:beep)))))))
           (values nil t))
      (setf *presentation-accept-state* nil)
      (ignore-errors (mini:clear-minibuffer-prompt))
      (ignore-errors (document-surface-refresh pane)))))

;;; ---------------------------------------------------------------------------
;;; Command argument adapter
;;; ---------------------------------------------------------------------------

(defun presentation-accept-target-pane (frame)
  "The surface an M-x argument should be accepted from, or NIL.

When the editor is the focused object, use its pane (multi-window keeps the
focused one); otherwise fall back to EDITOR-WINDOW.  We do not use the chat
input even when it has focus: BLOCK/TABLE-CELL commands are editor commands, and
the chat input is a different document."
  (let* ((target (ignore-errors (focus-target frame)))
         (focused (and target (focus-target-pane target)))
         (pane (if (and focused
                        (eq :editor (focus-target-kind target))
                        (typep focused 'document-surface-pane))
                   focused
                   (ignore-errors (editor-window frame)))))
    (and (typep pane 'document-surface-pane) pane)))

(defun read-presentation-argument (frame type prompt)
  "Read one presentation-typed command argument.

Returns (values VALUE CANCELLED AVAILABLE).  AVAILABLE is NIL when there is no
editor surface or TYPE is not a node presentation type; the caller then falls
back to the old text reader."
  (let* ((pane (presentation-accept-target-pane frame))
         (kind (presentation-argument-kind type)))
    (if (or (null pane) (null kind))
        (values nil nil nil)
        (multiple-value-bind (handle cancelled)
            (accept-presentation pane kind :prompt (format nil "~a: " prompt))
          (cond
            (cancelled
             (values nil t t))
            ((null handle)
             (values nil t t))
            (t
             (values (presentation-argument-value handle type) nil t)))))))
