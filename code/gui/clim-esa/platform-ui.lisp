;;;; platform-ui.lisp --- the live UI snapshot and synthetic input.
;;;;
;;;; Two things the agent could not do before 2026-12-11: see what the window
;;;; currently shows (focus, per-pane caret/scroll, composer, overlays), and
;;;; press keys / type / click through the same SDL path a user does and observe
;;;; the result.  Both live here so the tool layer, the turn-start prompt, and
;;;; the self tests read one shape.
;;;;
;;;; The snapshot walks the frame on its own thread.  Synthetic input pushes
;;;; SDL events (SDL_PushEvent is thread-safe) and reads state through
;;;; EDITOR-CALL-ON-FRAME; it never draws and never calls a document-surface
;;;; function from its caller's thread (that was the 2026-12-11 crash).

(in-package #:eikonal.editor.platform)

;;; ---------------------------------------------------------------------------
;;; Pane inspection
;;; ---------------------------------------------------------------------------

(defun platform-ui-position-pair (position)
  (when position
    (list (doc:document-position-index position)
          (doc:document-position-offset position))))

(defun platform-ui-pane-window-rect (pane rect)
  "RECT (pane coordinates) as window pixels on PANE, or NIL."
  (when rect
    (with-noted-errors ()
      (let ((transformation (eikonal.clim:sheet-native-transformation pane)))
        (multiple-value-bind (x1 y1 x2 y2)
            (eikonal.clim:bounding-rectangle* rect)
          (multiple-value-bind (wx1 wy1)
              (eikonal.clim:transform-position transformation x1 y1)
            (multiple-value-bind (wx2 wy2)
                (eikonal.clim:transform-position transformation x2 y2)
              (list (round wx1) (round wy1) (round wx2) (round wy2)))))))))

(defun platform-ui-records-summary (frame pane)
  "A compact record summary for PANE (see EDITOR {op:\"records\"} for the detail)."
  (let ((report (with-noted-errors () (platform-output-record-report frame pane))))
    (when report
      (let* ((highlights (getf report :highlights))
             (roles (make-hash-table :test #'eq)))
        (dolist (highlight highlights)
          (incf (gethash (getf highlight :role) roles 0)))
        (list :count (getf report :records)
              :max-depth (getf report :max-depth)
              :highlights (length highlights)
              :roles (loop for role being the hash-keys of roles using (hash-value count)
                           collect (cons role count))
              :duplicates (getf report :duplicate-highlight-roles))))))

(defun platform-ui-scope-summary (session caret)
  "caret 所在子环境的有界摘要（CE4）：document / table r,c / formula path。

只把 `NAVIGABLE-FOCUS-SUMMARY` 的纯值转成 JSON 友好的形状（路径向量 → list，
字符串截 80 字符）；GUI 不认识内容类型。
"
  (when (and session caret)
    (let* ((document (with-noted-errors () (base:session-document session)))
           (state (with-noted-errors () (base:session-view-state session)))
           (navigable (and document
                           (with-noted-errors ()
                             (eikonal.base:document-navigable-at
                              document caret :view-state state))))
           (summary (and navigable
                         (with-noted-errors ()
                           (eikonal.focus:navigable-focus-summary
                            navigable caret)))))
      (when summary
        (loop for (key value) on summary by #'cddr
              collect key
              collect (cond
                        ((vectorp value) (coerce value 'list))
                        ((stringp value)
                         (subseq value 0 (min 80 (length value))))
                        (t value)))))))

(defun platform-ui-pane-state (frame pane role &key records)
  "The live state of one PANE; ROLE is :TRANSCRIPT, :INPUT or :EDITOR."
  (let* ((region (with-noted-errors ()
                   (multiple-value-list (eikonal.clim:bounding-rectangle* pane))))
         (session (with-noted-errors ()
                    (eikonal.editor.surface:document-surface-session pane)))
         (document (and session (with-noted-errors ()
                                  (base:session-document session))))
         (state (and session (with-noted-errors ()
                               (base:session-view-state session))))
         (caret (and state (with-noted-errors () (base:view-state-caret state))))
         (selection (and state (with-noted-errors ()
                                 (base:view-state-selection state))))
         (mark (and state (with-noted-errors () (base:view-state-mark state))))
         (caret-rect (with-noted-errors ()
                       (eikonal.editor.surface:document-surface-caret-rect pane)))
         (width (and region (- (third region) (first region))))
         (height (and region (- (fourth region) (second region)))))
    (list :pane role
          :region (and region (mapcar #'round region))
          :grafted (and (with-noted-errors () (eikonal.clim:sheet-grafted-p pane)) t)
          :visible (and width height (plusp width) (plusp height) t)
          :revision (and document (with-noted-errors ()
                                    (doc:document-revision document)))
          :caret (and caret
                      (list :index (doc:document-position-index caret)
                            :offset (doc:document-position-offset caret)
                            :screen (platform-ui-pane-window-rect pane caret-rect)
                            :rect (and caret-rect
                                       (mapcar #'round
                                               (multiple-value-list
                                                (eikonal.clim:bounding-rectangle*
                                                 caret-rect))))))
          :selection (and selection
                          (list (platform-ui-position-pair
                                 (doc:document-range-start selection))
                                (platform-ui-position-pair
                                 (doc:document-range-end selection))))
          :mark (platform-ui-position-pair mark)
          :scope (platform-ui-scope-summary session caret)
          :scroll (and state (with-noted-errors ()
                               (base:view-state-scroll state)))
          :follow (and (eq role :transcript)
                       (with-noted-errors ()
                         (eikonal.editor.chat::chat-transcript-surface-follow-p pane)))
          :text (and (eq role :input) document
                     (with-noted-errors ()
                       (let ((text (doc:document-plain-text document)))
                         (and text
                              (subseq text 0 (min (length text) 200))))))
          :records (and records (platform-ui-records-summary frame pane)))))

(defun platform-ui-candidate-panes (frame)
  "Role/pane pairs for every surface the UI snapshot covers."
  (let ((pairs (list (cons :transcript (platform-pane-for-name frame :transcript))
                     (cons :input (platform-pane-for-name frame :input))
                     (cons :editor (platform-pane-for-name frame :editor)))))
    (remove-duplicates (remove nil pairs :key #'cdr) :key #'cdr :test #'eq)))

(defun platform-ui-window-size (frame)
  (let ((top (with-noted-errors () (eikonal.clim:frame-top-level-sheet frame))))
    (when top
      (with-noted-errors ()
        (multiple-value-bind (x1 y1 x2 y2)
            (eikonal.clim:bounding-rectangle* top)
          (declare (ignore x1 y1))
          (list (round x2) (round y2)))))))

(defun platform-ui-overflow-panes (top)
  "Panes whose minimum requirement is larger than the region they were given.

A pane that overflows is where a hand-written size or a missed clipping slot
shows up; the SDL3 backend then scales the whole frame down to the window and
1px lines disappear (see the 2026-12-11 rounded-corner report)."
  (let ((out '()))
    (eikonal.clim:map-over-sheets
     (lambda (pane)
       (when (and (eikonal.clim:sheet-grafted-p pane)
                  ;; Only the structural containers: a document surface whose
                  ;; current wrap is wider than its region is normal (the pane
                  ;; clips it), a rack/slot that cannot fit its children is not.
                  (let ((name (string (type-of pane))))
                    (or (search "RACK" name) (search "SLOT" name))))
         (handler-case
             (multiple-value-bind (width height)
                 (eikonal.clim:bounding-rectangle-size pane)
               (let ((req (eikonal.clim:compose-space pane)))
                 (when (or (> (eikonal.clim:space-requirement-min-width req)
                              (round width))
                           (> (eikonal.clim:space-requirement-min-height req)
                              (round height)))
                   (push (list :pane (type-of pane)
                               :min-width (eikonal.clim:space-requirement-min-width req)
                               :min-height (eikonal.clim:space-requirement-min-height req)
                               :width (round width)
                               :height (round height))
                         out))))
           (error () nil))))
     top)
    (nreverse out)))

(defun platform-ui-frame-geometry (frame)
  "Frame geometry as the scene must record it (2026-12-11 blur postmortem).

:SHEET is the top-level sheet size the layout runs at.  The port keeps the
sheet equal to the window interior (the SDL3 backend rewrites it on every
configuration event); a sheet larger than the window is what makes the backend
scale the whole frame texture down and erase 1px hairlines (see
NOTE-UNEXPECTED-DOWNSCALE in medium-hw.lisp, which is the authority on that
mismatch).  :PANES lists the panes whose minimum requirement is larger than the
region they were given - the hand-written-size seams this scene is used to
find."
  (let ((top (with-noted-errors () (eikonal.clim:frame-top-level-sheet frame))))
    (when top
      (multiple-value-bind (width height)
          (eikonal.clim:bounding-rectangle-size top)
        (let ((panes (platform-ui-overflow-panes top)))
          (list :sheet (list :width (round width) :height (round height))
                :overflow (and panes t)
                :panes panes))))))

(defun platform-paint-trace (frame &key (limit 50))
  "The last paint decisions on FRAME: who painted which rectangle, on which
thread, through which entry point.  Answers \"who erased it\" without reading
code; a deferred entry means a worker asked and the frame thread drew."
  (list :entries (eikonal.editor.surface:paint-trace-entries frame :limit limit)
        :last-writers (eikonal.editor.surface:paint-trace-last-writers
                       frame :limit limit)))

(defun platform-paint-trace-text (trace)
  "Render PLATFORM-PAINT-TRACE for the agent: newest first, one line per decision."
  (with-output-to-string (out)
    (let ((entries (getf trace :entries)))
      (if (null entries)
          (format out "paint-trace: no recorded paint events (recording is on; the frame may not have painted yet)~%")
          (progn
            (format out "paint-trace: ~d newest-first entr~:p (thread pane kind source region)~%"
                    (length entries))
            (dolist (entry entries)
              (format out "  ~a  ~a  ~a  ~a  ~s~@[  deferred~]~%"
                      (getf entry :thread)
                      (or (getf entry :pane) "?")
                      (or (getf entry :kind) "?")
                      (or (getf entry :source) "?")
                      (getf entry :region)
                      (getf entry :deferred))))))
    (let ((last (getf trace :last-writers)))
      (when last
        (format out "last writer per pane/region/source:~%")
        (dolist (entry last)
          (format out "  ~a  ~a  ~s~%"
                  (or (getf entry :pane) "?")
                  (or (getf entry :source) "?")
                  (getf entry :region)))))))

;;; ---------------------------------------------------------------------------
;;; GE1.1: paint report — painted vs presented in one call
;;; ---------------------------------------------------------------------------
;;;
;;; The 2026-12-14 ghost hunt needed three layers of hand instrumentation
;;; (`%NOTIFY-IMAGE-UPDATED`, `CAPTURE-MIRROR-FRAME` and the paint trace) and a
;;; manual diff every round.  This report joins the two sides the renderer
;;; already knows:
;;;
;;;   PAINTED   — the newest paint-trace entry per (pane region source): what the
;;;               repaint entry claims it covered, mapped to window coordinates.
;;;   PRESENTED — the rectangles the SDL staging step actually copied for the
;;;               window (clim paint recorder, :PRESENT kind).
;;;   NOTIFY    — the rectangles the renderer was told changed (clim paint
;;;               recorder, :NOTIFY kind), with their union bounding rectangle.
;;;
;;; UNPRESENTED is PAINTED minus PRESENTED (per-rectangle coverage check): the
;;; pixels that were (claimed) painted but never handed to the window — exactly
;;; the ghost mechanism.  The report only compares rectangles; it never infers
;;; pixels.

(defun %paint-report-transform-rect (pane region)
  "Translate REGION (pane coordinates) to a rounded window rectangle."
  (multiple-value-bind (x1 y1 x2 y2)
      (eikonal.clim:bounding-rectangle*
       (eikonal.clim:transform-region
        (eikonal.clim:sheet-native-transformation pane)
        region))
    (list (round x1) (round y1) (round x2) (round y2))))

(defun %paint-report-pane-rects (pane region)
  "Painted rectangles for PANE/REGION in window coordinates."
  (when pane
    (cond
      ((eq region :everywhere)
       (list (%paint-report-transform-rect pane
                                           (eikonal.clim:sheet-region pane))))
      ((and (listp region) (= 4 (length region)))
       (list (%paint-report-transform-rect
              pane
              (apply #'eikonal.clim:make-bounding-rectangle region))))
      (t nil))))

(defun %paint-rect-covered-p (rect cover)
  "Is RECT fully inside COVER?  Both are (x1 y1 x2 y2)."
  (and cover
       (<= (first cover) (first rect))
       (<= (second cover) (second rect))
       (>= (third cover) (third rect))
       (>= (fourth cover) (fourth rect))))

(defun %paint-rect-empty-p (rect)
  "Zero/negative-area rectangle (some paint entries have no region)."
  (or (null rect)
      (>= (first rect) (third rect))
      (>= (second rect) (fourth rect))))

(defun %paint-mirror-pending (mirror)
  "The mirror's current (not yet presented) dirty region as a rounded rect."
  (when mirror
    ; swallow-ok: 平台 UI 诊断/状态/截图元数据回落；主场景不受影响
    (let ((dirty (ignore-errors (eikonal.clim.render:image-dirty-region mirror))))
      (when (and dirty (not (eq dirty eikonal.clim:+nowhere+)))
        (multiple-value-bind (x1 y1 x2 y2)
            ; swallow-ok: 平台 UI 诊断/状态/截图元数据回落；主场景不受影响
            (ignore-errors (eikonal.clim:bounding-rectangle* dirty))
          (when (and x1 y1 x2 y2)
            (list (floor x1) (floor y1) (ceiling x2) (ceiling y2))))))))

(defun %paint-rect-union (rects)
  "Bounding rectangle of RECTS, or NIL."
  (when rects
    (list (reduce #'min rects :key #'first)
          (reduce #'min rects :key #'second)
          (reduce #'max rects :key #'third)
          (reduce #'max rects :key #'fourth))))

(defun platform-paint-report (frame &key (limit 200) enable clear)
  "One call of ghost-class evidence for FRAME (GE1.1).

ENABLE starts the clim paint recorder (clearing old entries); CLEAR just drops
entries.  Without either, the report reads whatever the recorder kept and the
paint trace.  See the comment above for the three sides and UNPRESENTED."
  (when clear
    (eikonal.clim.render:paint-recorder-clear))
  (when enable
    (eikonal.clim.render:paint-recorder-start :limit (max limit (* 4 limit))))
  (let* ((top (and frame (eikonal.clim:frame-top-level-sheet frame)))
         (mirror (and top
                      (or (eikonal.clim:sheet-direct-mirror top)
                          (let ((ancestor (eikonal.clim:sheet-mirrored-ancestor top)))
                            (and ancestor
                                 (eikonal.clim:sheet-direct-mirror ancestor))))))
         (notify (and mirror
                      (eikonal.clim.render:paint-recorder-entries
                       :mirror mirror :kind :notify :limit limit)))
         (present (and mirror
                       (eikonal.clim.render:paint-recorder-entries
                        :mirror mirror :kind :present :limit limit)))
         (writers (eikonal.editor.surface:paint-trace-last-writers
                   frame :limit (min limit 50)))
         (painted (loop for entry in writers
                        for kind = (getf entry :kind)
                        when (member kind '(:refresh :partial :expose :display))
                          append (%paint-report-pane-rects
                                  (getf entry :pane-object)
                                  (getf entry :region))))
         (painted (remove-duplicates (remove-if #'%paint-rect-empty-p painted)
                                     :test #'equal))
         (pending (%paint-mirror-pending mirror))
         (notify-rects (loop for entry in notify
                             for region = (getf entry :region)
                             when (and (listp region) (= 4 (length region)))
                               collect region))
         (present-rects (loop for entry in present
                              for region = (getf entry :region)
                              when (and (getf entry :staged)
                                        (listp region)
                                        (= 4 (length region)))
                                collect region))
         (present-rects (remove-duplicates present-rects :test #'equal))
         ;; A painted rect is accounted for when it was staged (PRESENTED) or is
         ;; still waiting in the renderer dirty region (PENDING): both mean the
         ;; window will get those pixels.  Only the remainder is a ghost.
         (unpresented (remove-if
                       (lambda (rect)
                         (some (lambda (cover)
                                 (%paint-rect-covered-p rect cover))
                               (if pending
                                   (cons pending present-rects)
                                   present-rects)))
                       painted)))
    (list :enabled (eikonal.clim.render:paint-recorder-enabled-p)
          :painted painted
          :pending pending
          :presented present-rects
          :notify notify-rects
          :notify-union (%paint-rect-union notify-rects)
          :unpresented unpresented
          :painted-count (length painted)
          :presented-count (length present-rects)
          :unpresented-count (length unpresented)
          :last-writers writers)))

(defun platform-paint-report-text (report)
  "Render PLATFORM-PAINT-REPORT for the agent: counts first, then the rects."
  (with-output-to-string (out)
    (format out "paint-report: recorder ~a; painted ~d / presented ~d / UNPRESENTED ~d~%"
            (if (getf report :enabled) "ON" "off (pass enable:true first)")
            (getf report :painted-count)
            (getf report :presented-count)
            (getf report :unpresented-count))
    (format out "  painted (newest paint-trace entry per pane):~{ ~s~}~%"
            (getf report :painted))
    (format out "  presented (staged for the window):~{ ~s~}~%"
            (getf report :presented))
    (format out "  pending (dirty, next present): ~s~%"
            (getf report :pending))
    (let ((union (getf report :notify-union)))
      (format out "  notify union: ~s (~d rects)~%"
              union (length (getf report :notify))))
    (when (getf report :unpresented)
      (format out "  UNPRESENTED (painted, never presented):~{ ~s~}~%"
              (getf report :unpresented)))
    (let ((writers (getf report :last-writers)))
      (when writers
        (format out "  last writer per pane/region/source:~%")
        (dolist (entry writers)
          (format out "    ~a  ~a  ~s~%"
                  (or (getf entry :pane) "?")
                  (or (getf entry :source) "?")
                  (getf entry :region)))))))

(defun platform-ui-focus-state (frame)
  (let* ((focus (with-noted-errors () (eikonal.editor.surface:focus-target frame)))
         (kind (and focus (with-noted-errors ()
                            (eikonal.editor.surface:focus-target-kind focus))))
         (pane (and focus (with-noted-errors ()
                            (eikonal.editor.base:focus-target-pane focus))))
         (caret-pane (and focus (with-noted-errors ()
                                  (eikonal.editor.base:focus-target-caret-pane focus))))
         (owner (and focus (with-noted-errors ()
                             (eikonal.editor.base:focus-target-owner focus))))
         ;; FM1.2/1.3：问题框的 modal binding 与最后一次 transition 也是焦点状态
         ;; 的一部分（C17：回答“为什么是这个焦点”）。UC2：编辑焦点（:editor）时
         ;; :binding 报主编辑 frame 的 manager 叶子投影；聊天输入/对话区不在这张
         ;; manager 的 pane 表里（windows 排除了输入框），没有叶子可报。
         (question-frame (with-noted-errors ()
                           (eikonal.editor.base::frame-question-focus frame)))
         (binding (or (and question-frame
                           (with-noted-errors ()
                             (eikonal.focus:current-binding question-frame)))
                      (and (eq kind :editor)
                           (with-noted-errors ()
                             (eikonal.editor.surface:frame-focus-binding frame)))))
         (transition (and question-frame
                          (with-noted-errors ()
                            (eikonal.focus:frame-last-transition question-frame))))
         (frame-focus (with-noted-errors ()
                        (eikonal.focus:frame-focus-state frame)))
         (binding-stack
           (and question-frame
                (with-noted-errors ()
                  (loop for entry in (eikonal.focus:frame-binding-stack question-frame)
                        collect (list :kind (eikonal.focus:binding-kind entry)
                                      :cursor-id (princ-to-string
                                                  (eikonal.focus:cursor-id
                                                   (eikonal.focus:binding-cursor entry)))
                                      :pane (and (eikonal.focus:binding-pane entry)
                                                 (platform-pane-name
                                                  frame
                                                  (eikonal.focus:binding-pane entry)))
                                      :generation
                                      (eikonal.focus:binding-generation entry)))))))
    (list :kind kind
          :pane (and pane (platform-pane-name frame pane))
          :caret-pane (and caret-pane (platform-pane-name frame caret-pane))
          :owner owner
          :frame-focus frame-focus
          :binding (and binding
                        (list :kind (eikonal.focus:binding-kind binding)
                              :cursor-id (and (eikonal.focus:binding-cursor binding)
                                              (princ-to-string
                                               (eikonal.focus:cursor-id
                                                (eikonal.focus:binding-cursor binding))))
                              :pane (and (eikonal.focus:binding-pane binding)
                                         (platform-pane-name
                                          frame (eikonal.focus:binding-pane binding)))
                              :generation (eikonal.focus:binding-generation binding)))
          :binding-stack binding-stack
          :last-transition
          (and transition
               (list :status (eikonal.focus:transition-status transition)
                     :generation (eikonal.focus:transition-generation transition)
                     :reason (eikonal.focus:focus-plan-reason
                              (eikonal.focus:transition-plan transition)))))))

(defun platform-ui-chat-state (frame)
  (let* ((session (with-noted-errors ()
                    (eikonal.editor.chat::frame-chat-session frame)))
         (transcript (platform-pane-for-name frame :transcript)))
    (list :state (and session (with-noted-errors ()
                                (eikonal.chat:chat-session-state session)))
          :follow (and transcript (with-noted-errors ()
                                    (eikonal.editor.chat::chat-transcript-surface-follow-p
                                     transcript))))))

(defun platform-ui-overlay-state (frame)
  (list :help-full (and (with-noted-errors ()
                          (eikonal.editor.base:frame-help-full-window-p frame))
                        t)
        :pending-question (and (with-noted-errors ()
                                 (eikonal.editor.base:frame-user-question frame))
                               t)
        ;; C17/FM1.2：覆盖层栈与 binding 栈要对得上。
        :stack (loop for entry in (with-noted-errors ()
                                    (eikonal.editor.base:frame-chat-overlays frame))
                     collect (list :kind (getf entry :kind)
                                   :pane (and (getf entry :pane)
                                              (platform-pane-name
                                               frame (getf entry :pane)))
                                   :modal (and (getf entry :modal) t)))))

;;; ---------------------------------------------------------------------------
;;; The snapshot
;;; ---------------------------------------------------------------------------

(defun platform-ui-state (frame &key pane (records t) (trace 20))
  "The live UI state of FRAME, as one plist (schema 3).

PANE narrows the snapshot to :TRANSCRIPT, :INPUT or :EDITOR; RECORDS adds the
per-pane record summary (the tool wants it, the turn-start prompt does not);
TRACE bounds the input-trace entries (NIL/0 omits them)."
  (let* ((panes (if pane
                    (let ((target (platform-pane-for-name frame pane)))
                      (and target (list (cons pane target))))
                    (platform-ui-candidate-panes frame)))
         (window (platform-ui-window-size frame))
         (pane-states (loop for (role . candidate) in panes
                            when candidate
                              collect (platform-ui-pane-state
                                       frame candidate role :records records)))
         (active-caret-pane
           (with-noted-errors ()
             (eikonal.editor.base:focus-target-caret-pane
              (eikonal.editor.surface:focus-target frame)))))
    (list :schema-version +platform-schema-version+
          :window (and window (list :width (first window) :height (second window)))
          :ime (let ((anchor (with-noted-errors ()
                               (eikonal.editor.base:frame-ime-anchor frame))))
                 (and anchor
                      (list :pane (platform-pane-name frame (getf anchor :pane))
                            :rect (getf anchor :rect))))
          :layout (list :chat-visible (and (with-noted-errors ()
                                             (eikonal.editor.base:frame-chat-visible-p frame))
                                           t)
                        :editor-visible (and (with-noted-errors ()
                                               (eikonal.editor.base:frame-editor-visible-p frame))
                                             t)
                        :help-full (and (with-noted-errors ()
                                          (eikonal.editor.base:frame-help-full-window-p frame))
                                        t))
          :focus (platform-ui-focus-state frame)
          :page (with-noted-errors ()
                  (eikonal.editor.chat:editor-page-description frame))
          :chat (platform-ui-chat-state frame)
          :panes pane-states
          :cursors (loop for (role . candidate) in panes
                         for pane-state in pane-states
                         for caret = (getf pane-state :caret)
                         when caret
                           collect (list :pane role
                                         :position (getf caret :index)
                                         :offset (getf caret :offset)
                                         :revision (getf pane-state :revision)
                                         :active-p (eq candidate active-caret-pane)
                                         :rect (getf caret :rect)
                                         :space :pane))
          :overlays (platform-ui-overlay-state frame)
          :input-trace (and trace (plusp trace)
                            (with-noted-errors ()
                              (eikonal.editor.surface:input-trace-entries-plist
                               frame :limit trace))))))

(defun platform-ui-pane-state-text (pane)
  (let ((caret (getf pane :caret)))
    (format nil "  ~a ~:[(not visible)~;~ax~a~]  caret ~a~@[ screen ~a~]  scroll ~a~@[  follow ~a~]~@[  text ~s~]~@[  records ~a~]~%"
            (string-upcase (string (getf pane :pane)))
            (getf pane :visible)
            (or (third (getf pane :region)) 0)
            (or (fourth (getf pane :region)) 0)
            (if caret
                (format nil "(~a,~a)" (getf caret :index) (getf caret :offset))
                "none")
            (getf caret :screen)
            (getf pane :scroll)
            (getf pane :follow)
            (and (getf pane :text)
                 (subseq (getf pane :text) 0 (min (length (getf pane :text)) 60)))
            (getf (getf pane :records) :count))))

(defun platform-ui-state-text (state)
  "Render PLATFORM-UI-STATE as a compact report for the agent."
  (with-output-to-string (out)
    (let ((window (getf state :window))
          (focus (getf state :focus))
          (page (getf state :page))
          (chat (getf state :chat)))
      (format out "window ~ax~a  chat ~:[off~;on~]  editor ~:[off~;on~]  focus ~a~@[  caret-pane ~a~]~%"
              (or (getf window :width) "?") (or (getf window :height) "?")
              (getf (getf state :layout) :chat-visible)
              (getf (getf state :layout) :editor-visible)
              (or (getf focus :kind) "?")
              (getf focus :caret-pane))
      (when page
        (format out "page ~a~@[ (~a)~]  rev ~a~@[  [unsaved]~]~%"
                (or (getf page :name) "?") (getf page :path)
                (getf page :revision) (getf page :modified)))
      (format out "chat ~a~@[  follow-bottom~]~@[  pending question~]~%"
              (or (getf chat :state) "?")
              (getf chat :follow)
              (getf (getf state :overlays) :pending-question))
      (dolist (pane (getf state :panes))
        (princ (platform-ui-pane-state-text pane) out))
      (when (getf state :input-trace)
        (format out "input trace (newest first)~%")
        (dolist (entry (getf state :input-trace))
          (format out "  ~a ~a~@[ ~a~]~%"
                  (or (getf entry :time) "?")
                  (or (getf entry :type) "?")
                  (getf entry :detail)))))))

(defun platform-image-text (image)
  "The identity half of the turn prompt: mode, id, hot changes, drift, loads.

HOT is DERIVED from drift/load-generation, not from UNVERIFIED-P: a clean cold
boot also answers unverified (nothing has been run-test'd yet), but it is not the
state the composer bug needed to distinguish.  A hot-loaded image gets the extra
unverified/restart hint."
  (when image
    (let* ((raw-drift (getf image :drift))
           (drift (if (integerp raw-drift) raw-drift 0))
           (raw-loads (getf image :load-generation))
           (loads (if (integerp raw-loads) raw-loads 0))
           (hot (or (plusp drift) (plusp loads))))
      (format nil "Image: mode=~a id=~a hot=~:[no~;yes~] drift=~a loads=~a~:[~; unverified~]~:[~; (restart to load source)~]"
              (or (getf image :boot-mode) "?")
              (or (getf image :image-id) "?")
              hot drift loads
              (and hot (getf image :unverified-p))
              hot))))

(defun platform-image-line ()
  "One line naming the live image and whether it still matches its source.

Cheap fields only: IMAGE-IDENTITY never computes the whole-tree hash.  The turn
prompt puts this next to the worktree line so a hot-loaded image and a cold start
are visibly different targets; the last minute of the composer bug was spent
discovering exactly that difference."
  ; swallow-ok: 平台 UI 诊断/状态/截图元数据回落；主场景不受影响
  (let ((image (ignore-errors (image-identity))))
    (when image
      (format nil "~a~%" (platform-image-text image)))))

(defun platform-ui-summary-text (state)
  "The compact turn-start UI block: image, focus, panes, record layer, last input.

The record counts (and duplicate caret roles) are here on purpose: a ghost or a
blank pane is a record/refresh question first, a pixel question last.  The last
input events let the model see the user's real key path instead of asking for a
screenshot."
  (with-output-to-string (out)
    (let ((image-line (platform-image-line)))
      (when image-line (write-string image-line out)))
    (let ((focus (getf state :focus))
          (page (getf state :page))
          (chat (getf state :chat))
          (panes (getf state :panes)))
      (format out "UI: chat ~:[off~;on~], editor ~:[off~;on~], focus ~a"
              (getf (getf state :layout) :chat-visible)
              (getf (getf state :layout) :editor-visible)
              (or (getf focus :kind) "?"))
      (when page
        (format out ", page ~a rev ~a~:[~; [unsaved]~]"
                (or (getf page :name) "?")
                (getf page :revision)
                (getf page :modified)))
      (format out ", chat ~a~@[ (follows bottom)~].~%"
              (or (getf chat :state) "?")
              (getf chat :follow))
      (dolist (pane panes)
        (let ((caret (getf pane :caret))
              (records (getf pane :records)))
          (when (and (getf pane :visible) caret)
            (format out "  ~a caret (~a,~a) screen ~a scroll ~a~@[ follow ~a~]"
                    (getf pane :pane)
                    (getf caret :index) (getf caret :offset)
                    (getf caret :screen)
                    (getf pane :scroll)
                    (getf pane :follow))
            (when records
              (let ((roles (getf records :roles)))
                (format out " records ~d~@[ caret ~d~]~@[ dupes ~s~]"
                        (getf records :count)
                        (cdr (assoc :caret roles))
                        (getf records :duplicates))))
            (terpri out))))
      (let ((trace (getf state :input-trace)))
        (when trace
          (format out "  last input: ~{~a~^ ; ~}~%"
                  (loop for entry in (subseq trace 0 (min 3 (length trace)))
                        collect (format nil "~a~@[ ~a~]"
                                        (getf entry :type)
                                        (let ((detail (getf entry :detail)))
                                          (when detail
                                            (let ((*print-length* 6)
                                                  (*print-level* 3))
                                              (prin1-to-string detail))))))))))))

;;; ---------------------------------------------------------------------------
;;; Scene: image identity + the UI target in one call
;;; ---------------------------------------------------------------------------

(defun platform-ui-composer-state (frame)
  "The composer card/input geometry, or NIL when FRAME has no composer.

RING is the device-pixel outer/inner rectangle, REGION the sheet region.  On a
cold start the region can be 0 while the card is still drawn; that mismatch is
exactly what a repaint fix must see before it chooses a layer."
  (let ((composer (with-noted-errors ()
                    (eikonal.editor.chat::frame-chat-composer frame))))
    (when composer
      (let ((region (with-noted-errors ()
                      (eikonal.clim:sheet-region composer))))
        (multiple-value-bind (outer-l outer-t outer-r outer-b
                              inner-l inner-t inner-r inner-b)
            (with-noted-errors ()
              (eikonal.editor.chat:chat-composer-ring-device-rect composer))
          (list :ring (and outer-l (list outer-l outer-t outer-r outer-b))
                :inner (and inner-l (list inner-l inner-t inner-r inner-b))
                :region (and region
                             (list (round (eikonal.clim:bounding-rectangle-width region))
                                   (round (eikonal.clim:bounding-rectangle-height region))))
                ; swallow-ok: 平台 UI 诊断/状态/截图元数据回落；主场景不受影响
                :expanded (and (ignore-errors
                                 (eikonal.editor.chat:chat-composer-expanded-p composer))
                               t)
                ; swallow-ok: 平台 UI 诊断/状态/截图元数据回落；主场景不受影响
                :task-bar (and (ignore-errors
                                 (eikonal.editor.chat:chat-task-bar-visible-p frame :peek t))
                               t)))))))

(defun platform-scene (frame)
  "One call that identifies the live target: image, window, layout, focus, panes, composer.

A UI claim must name this target.  A hot-loaded image and a cold start answer the
same tool but are different states; SCENE keeps the identity next to the
geometry so the model does not silently validate the wrong one."
  (let ((ui (platform-ui-state frame :records nil :trace 0)))
    ; swallow-ok: 平台 UI 诊断/状态/截图元数据回落；主场景不受影响
    (list :image (ignore-errors (image-identity))
          :window (getf ui :window)
          :frame (platform-ui-frame-geometry frame)
          :layout (getf ui :layout)
          :focus (getf ui :focus)
          :page (getf ui :page)
          :chat (getf ui :chat)
          :panes (getf ui :panes)
          :overlays (getf ui :overlays)
          :composer (platform-ui-composer-state frame))))

(defun %json-list-vector (value)
  "A list as a JSON array, or VALUE unchanged."
  (if (listp value) (coerce value 'vector) value))

(defun platform-scene-summary (scene)
  "A JSON-safe summary of SCENE for a screenshot sidecar / evidence file.

Only the identity fields the claim must name are kept; the full pane state is
already huge and would make a 20 KB evidence file out of a 1120x910 window."
  (let ((image (getf scene :image))
        (window (getf scene :window))
        (frame (getf scene :frame))
        (focus (getf scene :focus))
        (composer (getf scene :composer)))
    (list :image (list :id (getf image :image-id)
                       :boot-mode (getf image :boot-mode)
                       :hot (and (getf image :unverified-p) t)
                       :drift (getf image :drift))
          :window (list :width (getf window :width)
                        :height (getf window :height))
          :frame (list :sheet (let ((sheet (getf frame :sheet)))
                                (list :width (getf sheet :width)
                                      :height (getf sheet :height)))
                       :overflow (and (getf frame :overflow) t))
          :focus (list :kind (getf focus :kind)
                       :pane (getf focus :pane))
          :panes (coerce
                  (loop for pane in (getf scene :panes)
                        collect (list :pane (getf pane :pane)
                                      :region (%json-list-vector (getf pane :region))
                                      :visible (and (getf pane :visible) t)))
                  'vector)
          :composer (list :ring (%json-list-vector (getf composer :ring))
                          :region (%json-list-vector (getf composer :region))
                          :expanded (and (getf composer :expanded) t)))))

(defun platform-file-sha256 (path)
  "SHA-256 of PATH, via sha256sum; NIL when the file cannot be hashed."
  ; swallow-ok: 平台 UI 诊断/状态/截图元数据回落；主场景不受影响
  (let ((line (ignore-errors
                (uiop:run-program (list "sha256sum" (namestring path))
                                  :output '(:string :stripped t)
                                  :ignore-error-status t))))
    (and line (plusp (length line))
         (first (uiop:split-string line :separator '(#\Space #\Tab))))))

(defun platform-write-screenshot-scene (path scene)
  "Write <PNG>.scene.sexp next to a screenshot and return its facts.

Capturing the scene at snapshot time is the only way a later finish call can
tell whether the PNG shows the window the claim is about.  The sidecar is 0600:
it carries the window/page identity but not the user's text."
  (let* ((path (uiop:ensure-pathname path))
         (sidecar (concatenate 'string (namestring path) ".scene.sexp"))
         (sha (platform-file-sha256 path))
         ; swallow-ok: 平台 UI 诊断/状态/截图元数据回落；主场景不受影响
         (mtime (ignore-errors (file-write-date path)))
         (summary (platform-scene-summary scene))
         (data (list :schema 1
                     :screenshot (namestring path)
                     :mtime mtime
                     :sha256 sha
                     :scene summary)))
    (ensure-directories-exist sidecar)
    (with-open-file (out sidecar :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (let ((*print-readably* t))
        (write data :stream out)
        (terpri out)))
    ; swallow-ok: 平台 UI 诊断/状态/截图元数据回落；主场景不受影响
    (ignore-errors (sb-posix:chmod (namestring sidecar) #o600))
    (list :sidecar (namestring sidecar) :sha256 sha :mtime mtime :scene summary)))

(defun platform-read-screenshot-scene (path)
  "The sidecar written by PLATFORM-WRITE-SCREENSHOT-SCENE, or NIL."
  (let ((sidecar (concatenate 'string (namestring (uiop:ensure-pathname path))
                              ".scene.sexp")))
    (when (probe-file sidecar)
      (handler-case
          (with-open-file (in sidecar :external-format :utf-8)
            (read in))
        (error () nil)))))

(defun platform-scene-text (scene)
  "Render PLATFORM-SCENE for the agent: identity + geometry, one compact block."
  (with-output-to-string (out)
    (let ((image (getf scene :image))
          (window (getf scene :window))
          (layout (getf scene :layout))
          (focus (getf scene :focus))
          (composer (getf scene :composer)))
      (when image
        (format out "~a~%" (platform-image-text image)))
      (format out "Window: ~ax~a  chat ~:[off~;on~]  editor ~:[off~;on~]  focus ~a~%"
              (or (getf window :width) "?") (or (getf window :height) "?")
              (getf layout :chat-visible)
              (getf layout :editor-visible)
              (or (getf focus :kind) "?"))
      (let ((frame (getf scene :frame)))
        (when frame
          (format out "Frame: sheet=~ax~a overflow=~:[no~;YES~]~@[ (~d pane(s))~]~%"
                  (getf (getf frame :sheet) :width)
                  (getf (getf frame :sheet) :height)
                  (getf frame :overflow)
                  (and (getf frame :panes) (length (getf frame :panes))))))
      (when composer
        (format out "Composer: ring=~s inner=~s region=~s expanded=~:[no~;yes~] task-bar=~:[no~;yes~]~%"
                (getf composer :ring) (getf composer :inner) (getf composer :region)
                (getf composer :expanded) (getf composer :task-bar)))
      (dolist (pane (getf scene :panes))
        (princ (platform-ui-pane-state-text pane) out)))))

;;; ---------------------------------------------------------------------------
;;; Synthetic input (real SDL events, no drawing off the frame thread)
;;; ---------------------------------------------------------------------------

(defparameter +input-modifier-masks+
  '(("C" . #x40) ("M" . #x100) ("S" . #x01) ("s" . #x400))
  "Token prefix -> SDL_Keymod mask (left control, alt, shift, super).")

(defparameter +input-key-aliases+
  '(("bs" "backspace" 0)
    ("ret" "return" 0)
    ("/" "slash" 0)
    ("<" "comma" 1)
    (">" "period" 1)
    ("?" "slash" 1)
    (":" "semicolon" 1)
    ("\"" "apostrophe" 1))
  "Common key spelling aliases -> (base name extra modifier mask).

Symbol names such as C-/ and M-< are written as the physical key with the
required shift bit, so they reach the same editor binding as the terminal key.")

(defparameter +input-key-scancodes+
  '(("up" . :scancode-up) ("down" . :scancode-down)
    ("left" . :scancode-left) ("right" . :scancode-right)
    ("home" . :scancode-home) ("end" . :scancode-end)
    ("pageup" . :scancode-pageup) ("pagedown" . :scancode-pagedown)
    ("insert" . :scancode-insert) ("delete" . :scancode-delete)
    ("del" . :scancode-delete) ("backspace" . :scancode-backspace)
    ("return" . :scancode-return) ("enter" . :scancode-return)
    ("escape" . :scancode-escape) ("esc" . :scancode-escape)
    ("tab" . :scancode-tab) ("space" . :scancode-space)
    ("minus" . :scancode-minus) ("equals" . :scancode-equals)
    ("leftbracket" . :scancode-leftbracket)
    ("rightbracket" . :scancode-rightbracket)
    ("backslash" . :scancode-backslash)
    ("semicolon" . :scancode-semicolon)
    ("apostrophe" . :scancode-apostrophe)
    ("grave" . :scancode-grave) ("comma" . :scancode-comma)
    ("period" . :scancode-period) ("slash" . :scancode-slash))
  "Named keys; letters, digits and F1-F12 are derived from their names.")

(defun platform-input-scancode-for-name (name)
  (or (cdr (assoc name +input-key-scancodes+ :test #'string=))
      (when (and (= 1 (length name))
                 (or (alpha-char-p (char name 0))
                     (digit-char-p (char name 0))))
        (intern (format nil "SCANCODE-~a" (string-upcase name)) :keyword))
      (when (and (> (length name) 1)
                 (char= (char name 0) #\f)
                 (every #'digit-char-p (subseq name 1))
                 (<= 1 (parse-integer (subseq name 1)) 24))
        (intern (format nil "SCANCODE-~a" (string-upcase name)) :keyword))))

(defun platform-parse-key-token (token)
  "TOKEN -> (values SCANCODE-KEY MODIFIER-MASK); signals on an unknown key."
  (let* ((parts (uiop:split-string token :separator "-"))
         (raw-name (string-downcase (car (last parts))))
         (alias (assoc raw-name +input-key-aliases+ :test #'string=))
         (name (if alias (second alias) raw-name))
         (extra-mask (if alias (third alias) 0))
         (prefixes (butlast parts))
         (mask 0)
         (scancode (platform-input-scancode-for-name name)))
    (dolist (prefix prefixes)
      (let ((entry (assoc prefix +input-modifier-masks+ :test #'string=)))
        (unless entry
          (error "Unknown key modifier ~s in ~s; modifiers are C, M, S or s."
                 prefix token))
        (setf mask (logior mask (cdr entry)))))
    (unless scancode
      (error "Unknown key ~s in ~s; named keys are ~{~a~^, ~}, plus single ~
letters/digits and f1-f24. Symbol aliases include /, <, >, ?, : and \"."
             raw-name token (mapcar #'car +input-key-scancodes+)))
    (values scancode (logior mask extra-mask))))

(defun %sdl-backend-package-name (mirror)
  (dolist (entry '(("EIKONAL.CLIM.SDL3" "SDL3.MIRROR")))
    (let* ((package (find-package (first entry)))
           (symbol (and package (find-symbol (second entry) package)))
           (class (and symbol (find-class symbol nil))))
      (when (and class (typep mirror class))
        (return-from %sdl-backend-package-name (first entry))))))

(defun %sdl-backend-function (name mirror)
  (let* ((package-name (%sdl-backend-package-name mirror))
         (package (and package-name (find-package package-name)))
         (symbol (and package (find-symbol name package))))
    (and symbol (fboundp symbol) (symbol-function symbol))))

(defun %frame-mirror (frame)
  (let* ((top (eikonal.clim:frame-top-level-sheet frame))
         (mirror (or (eikonal.clim:sheet-direct-mirror top)
                     (eikonal.clim:sheet-mirrored-ancestor top))))
    (or mirror
        (error "The frame has no SDL mirror yet."))))

(defun %ui-signature (state)
  "A cheap equality key for settling: focus + each pane's caret/scroll/revision."
  (list (getf (getf state :focus) :kind)
        (loop for pane in (getf state :panes)
              collect (list (getf pane :pane)
                            (getf (getf pane :caret) :index)
                            (getf (getf pane :caret) :offset)
                            (getf pane :scroll)
                            (getf pane :revision)))))

(defun %clip-for-report (text limit)
  (and text (subseq text 0 (min (length text) limit))))

(defun %restore-input-state-in-frame (frame role old-focus before before-text)
  "The frame-thread half of %RESTORE-INPUT-STATE; see that function."
  (let* ((role (or role old-focus :transcript))
         (target (platform-pane-for-name frame role))
         (old (find role (getf before :panes)
                    :key (lambda (item) (getf item :pane))))
         (session (and target
                       (eikonal.editor.surface:document-surface-session target)))
         (document (and session (base:session-document session)))
         (state (and session (base:session-view-state session)))
         (current-text (and document
                            (with-noted-errors ()
                              (doc:document-plain-text document))))
         (restored nil))
    (when (and old session state (getf old :caret))
      (base:session-set-caret
       session
       (doc:make-document-position
        (getf (getf old :caret) :index)
        (getf (getf old :caret) :offset))))
    (when (and old state (getf old :scroll))
      (setf (base:view-state-scroll state) (getf old :scroll)))
    (when (and before-text current-text
               (member role '(:input :editor) :test #'eq)
               (typep document 'base:buffer)
               (string/= before-text current-text))
      (handler-case
          (progn
            (doc:document-replace
             document
             (doc:make-document-range
              (doc:make-document-position 0 0)
              (doc:document-end-position document))
             (list (doc:make-text-run before-text)))
            (setf restored t))
        (error () nil)))
    (when target
      (eikonal.editor.surface:document-surface-refresh target))
    (eikonal.editor.surface:focus-frame-on frame (or old-focus :editor))
    (let ((after-text (and document
                           (with-noted-errors ()
                             (doc:document-plain-text document)))))
      (list :text-restored (and restored t)
            :text-before (%clip-for-report before-text 200)
            :text-after (%clip-for-report after-text 200)
            :left-text
            (and before-text after-text
                 (string/= before-text after-text)
                 (not restored)
                 (list :pane role
                       :before (%clip-for-report before-text 200)
                       :after (%clip-for-report after-text 200)))))))

(defun %restore-input-state (frame role old-focus before before-text)
  "Restore the caret/scroll/focus a probe disturbed, and its typed text (EA1 S3).

Text restore is deliberately narrow: a BUFFER in the :INPUT or :EDITOR role is
replaced with BEFORE-TEXT, because those are the panes a probe types into.  A
tree document (or a read-only transcript) is not rewritten; the result reports
:LEFT-TEXT instead of pretending nothing leaked.  Never signals."
  (handler-case
      (editor-call-on-frame
       frame
       (lambda () (%restore-input-state-in-frame frame role old-focus before before-text))
       :seconds 10)
    (error (condition)
      (list :restore-failed (princ-to-string condition)))))

(defparameter +ui-settle-stable-polls+ 2
  "How many consecutive equal snapshots count as settled (EA1).

One equal pair is not enough: right after the events are pushed the first sample
can still equal BEFORE because the redraw timer has not fired yet.  Requiring a
second equal sample means a delayed redraw (the 60 ms timer case) resets the
streak and is actually seen."
)

(defun %wait-ui-quiet (frame before &key (timeout-ms 2000) (settle-ms 40))
  "Poll FRAME until +UI-SETTLE-STABLE-POLLS+ snapshots agree, or TIMEOUT-MS.

SETTLE-MS is the minimum gap between samples, not a licence to stop after two.
Returns a plist (:STATE :SETTLED :POLLS :ELAPSED-MS); :SETTLED is NIL when the
timeout won, so callers can say the state never settled instead of pretending."
  (let* ((start (get-internal-real-time))
         (deadline (+ start (* (/ timeout-ms 1000)
                               internal-time-units-per-second)))
         (previous before)
         (current before)
         (polls 0)
         (stable 0))
    (loop
      (incf polls)
      (sleep (/ settle-ms 1000.0))
      (setf current (editor-call-on-frame
                     frame
                     (lambda () (platform-ui-state frame :records nil :trace 0))
                     :seconds 10))
      (if (equal (format nil "~s" (%ui-signature previous))
                 (format nil "~s" (%ui-signature current)))
          (incf stable)
          (setf stable 0))
      (setf previous current)
      (let ((elapsed-ms (round (* 1000 (- (get-internal-real-time) start))
                               internal-time-units-per-second)))
        (when (>= stable +ui-settle-stable-polls+)
          (return (list :state current :settled t :polls polls
                        :elapsed-ms elapsed-ms)))
        (when (> (get-internal-real-time) deadline)
          (return (list :state current :settled nil :polls polls
                        :elapsed-ms elapsed-ms)))))))

(defun platform-input (frame &key keys text click wheel pane steps
                                 (settle-ms 40) (timeout-ms 2000)
                                 dry-run restore)
  "Push real SDL input at FRAME and answer the before/after UI state.

KEYS is a space-separated token string (\"up up C-a\", \"S-Tab\"); TEXT is typed
as committed text-input events; CLICK is a plist (:x :y :button); WHEEL is
(:dx :dy).  PANE (:transcript/:input/:editor) is focused first.

The event push and the settle wait run on the caller's thread; every state read
goes through EDITOR-CALL-ON-FRAME, and no document-surface function is called
from here.  DRY-RUN parses and reports without touching the window."
  (let* ((events (when (and keys (plusp (length keys)))
                   (loop for token in (uiop:split-string keys)
                         collect (multiple-value-bind (scancode mask)
                                     (platform-parse-key-token token)
                                   (list :key scancode mask token)))))
         (text (and text (plusp (length text)) text))
         (click (and click (list :x (getf click :x) :y (getf click :y)
                                 :button (or (getf click :button) 1))))
         (wheel (and wheel (list :dx (or (getf wheel :dx) 0)
                                 :dy (or (getf wheel :dy) 0))))
         (before (editor-call-on-frame
                  frame
                  (lambda () (platform-ui-state frame :records t :trace 20))
                  :seconds 10))
         (old-focus (getf (getf before :focus) :kind))
         (before-text
           (editor-call-on-frame
            frame
            (lambda ()
              (let* ((role (or pane old-focus))
                     (target (and role (platform-pane-for-name frame role)))
                     (session (and target
                                   (eikonal.editor.surface:document-surface-session
                                    target))))
                (and session
                     (doc:document-plain-text (base:session-document session)))))
            :seconds 10)))
    (when (and (null events) (null text) (null click) (null wheel))
      (error "Nothing to send: give keys, text, click or wheel."))
    (when (and events (> (length events) 200))
      (error "Too many key events (~d); the limit is 200." (length events)))
    (when (and text (> (length text) 2000))
      (error "Text is too long (~d chars); the limit is 2000." (length text)))
    (when (and steps (null events))
      (error "STEPS needs KEYS."))
    (when (and steps (or text click wheel))
      (error "STEPS only applies to KEYS."))
    (if dry-run
        (list :pane pane
              :dry-run t
              :sent (list :keys (length events) :text (and text (length text))
                          :click (and click t) :wheel (and wheel t))
              :before before
              :plan (loop for event in events
                          collect (list :key (fourth event) :modifier (third event))))
        (progn
          (when pane
            (editor-call-on-frame
             frame
            (lambda ()
              (unless (platform-pane-for-name frame pane)
                (error "No ~a pane." pane))
              (eikonal.editor.surface:focus-frame-on frame pane))
             :seconds 10))
          (let* ((mirror (editor-call-on-frame frame (lambda () (%frame-mirror frame))
                                               :seconds 10))
                 (push-key (or (%sdl-backend-function "PUSH-KEY-EVENT" mirror)
                               (error "This image has no SDL input backend.")))
                 (push-text (%sdl-backend-function "PUSH-TEXT-EVENT" mirror))
                 (push-motion (%sdl-backend-function "PUSH-MOUSE-MOTION-EVENT" mirror))
                 (push-button (%sdl-backend-function "PUSH-MOUSE-BUTTON-EVENT" mirror))
                 (push-wheel (%sdl-backend-function "PUSH-MOUSE-WHEEL-EVENT" mirror))
                 (start (get-internal-real-time))
                 ;; STEPS: push one key, settle, record the **screen** caret.
                 ;; Model position/affinity can change while the caret stays in
                 ;; the same screen cell (table-cell offsets); only the screen
                 ;; trajectory proves the user saw movement.
                 (step-log
                   (when steps
                     (loop for event in events
                           collect (progn
                                     (funcall push-key mirror (second event)
                                              :modifier (third event))
                                     (sleep (/ settle-ms 1000.0))
                                     (editor-call-on-frame
                                      frame
                                      (lambda ()
                                        (let* ((state (platform-ui-state
                                                       frame :records nil :trace 0))
                                               (role (or pane
                                                         (getf (getf before :focus) :kind)))
                                               (target (find role (getf state :panes)
                                                             :key (lambda (item)
                                                                    (getf item :pane)))))
                                          (list :key (fourth event)
                                                :caret (getf target :caret)
                                                :scroll (getf target :scroll)
                                                :follow (getf target :follow)
                                                :revision (getf target :revision))))
                                      :seconds 10))))))
            (unless steps
              (dolist (event events)
                (funcall push-key mirror (second event) :modifier (third event))))
            (when text
              (unless push-text (error "This image has no SDL text-input backend."))
              (funcall push-text mirror text))
            (when click
              (unless (and push-motion push-button)
                (error "This image has no SDL pointer backend."))
              (funcall push-motion mirror (getf click :x) (getf click :y))
              (funcall push-button mirror :mousebuttondown
                       (getf click :x) (getf click :y) :button (getf click :button))
              (funcall push-button mirror :mousebuttonup
                       (getf click :x) (getf click :y) :button (getf click :button)))
            (when wheel
              (unless push-wheel (error "This image has no SDL wheel backend."))
              ;; JSON 里的数是 double-float，而 SDL 的 PUSH-MOUSE-WHEEL-EVENT 只收
              ;; single-float：以前原样转发，于是 `editor-act {op:"input", wheel:{…}}`
              ;; 直接 TYPE-ERROR（The value 0.5d0 is not of type SINGLE-FLOAT）。
              (funcall push-wheel mirror 0 0
                       :delta-x (coerce (or (getf wheel :dx) 0) 'single-float)
                       :delta-y (coerce (or (getf wheel :dy) 0) 'single-float)))
            (let* ((settle (%wait-ui-quiet frame before :timeout-ms timeout-ms
                                           :settle-ms settle-ms))
                   (after (editor-call-on-frame
                           frame
                           (lambda () (platform-ui-state frame :records t :trace 20))
                           :seconds 10)))
              (let ((restore-outcome
                      (when restore
                        (%restore-input-state frame pane old-focus before
                                              before-text))))
                (list :pane pane
                    :sent (list :keys (length events) :text (and text (length text))
                                :click (and click t) :wheel (and wheel t))
                    :elapsed-ms (round (* 1000 (- (get-internal-real-time) start))
                                       internal-time-units-per-second)
                    :settled (getf settle :settled)
                    :polls (getf settle :polls)
                    :settled-ms (getf settle :elapsed-ms)
                    :before before
                    :after after
                    :restore restore-outcome
                    :steps step-log
                    :moved (not (equal (format nil "~s" (%ui-signature before))
                                       (format nil "~s" (%ui-signature after))))))))))))

(defun platform-input-text (result)
  "Render PLATFORM-INPUT's result for the agent."
  (with-output-to-string (out)
    (let* ((before (getf result :before))
           (after (getf result :after))
           (focus (getf (getf after :focus) :kind)))
      (when (getf result :steps)
        (format out "per-key screen trajectory:~%")
        (let ((previous nil))
          (loop for step in (getf result :steps)
                for i from 1
                do (let* ((caret (getf step :caret))
                          (screen (getf caret :screen))
                          (same (and previous (equal previous screen))))
                     (format out "  ~2d ~a caret (~a,~a) screen ~a scroll ~a~@[ follow ~a~]~a~%"
                             i (getf step :key)
                             (getf caret :index) (getf caret :offset)
                             screen (getf step :scroll)
                             (getf step :follow)
                             (if same "  SAME-SCREEN" ""))
                     (setf previous screen)))))
      (format out "target pane ~a  sent ~a key(s)~@[ + ~a char(s)~]~@[, click~]~@[, wheel~]  elapsed ~ams~%"
              (or (getf result :pane) "current")
              (getf (getf result :sent) :keys)
              (getf (getf result :sent) :text)
              (getf (getf result :sent) :click)
              (getf (getf result :sent) :wheel)
              (getf result :elapsed-ms))
      (format out "focus ~a -> ~a~%"
              (getf (getf before :focus) :kind) focus)
      (dolist (pane (getf after :panes))
        (let* ((role (getf pane :pane))
               (old (find role (getf before :panes) :key (lambda (item) (getf item :pane))))
               (new-caret (getf (getf pane :caret) :index))
               (old-caret (getf (getf old :caret) :index)))
          (format out "~a caret ~a -> ~a  scroll ~a -> ~a  rev ~a -> ~a~@[ follow ~a~]~%"
                  role old-caret new-caret
                  (getf old :scroll) (getf pane :scroll)
                  (getf old :revision) (getf pane :revision)
                  (getf pane :follow))))
      (format out "moved: ~:[no~;yes~]~%" (getf result :moved)))))
