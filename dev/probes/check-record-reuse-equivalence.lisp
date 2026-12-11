;;; check-record-reuse-equivalence.lisp --- RK1: paragraph reuse key has placement.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-record-reuse-equivalence.lisp
;;;
;;; CG5.1 keyed a paragraph record by content only (LINE-BOX-PARAGRAPH-KEY).  A
;;; right-aligned chat bubble group computes its x from the widest line in the
;;; whole group; when another paragraph in the group got wider, every line's
;;; box-x moved while the measured paragraph's content key stayed the same, so
;;; the old record was reused at the old x (the user saw their text outside the
;;; bubble).  RK1 adds the placement half: a snapshot of each line's box x.
;;;
;;; This probe changes only the group width (600 -> 580) with the document and
;;; the paragraph text unchanged, then asserts:
;;;   * content keys stay equal, placement keys differ;
;;;   * the changed placement forces a re-record (reused = 0) and a full
;;;     re-record produces the same absolute text positions;
;;;   * a second layout with the same placement reuses again;
;;;   * `editor {op:"records"}' reports content and placement separately.
;;;
;;; Manual probe, not part of `make test'.  On the pre-RK1 parent it fails at
;;; the placement-accessor check (and would reuse all 38 paragraphs).
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

;;; --- the placement API must exist before opening a window ------------------

(let ((content (find-symbol "DOCUMENT-PARAGRAPH-RECORD-CONTENT-KEY" "EIKONAL.EDITOR.SURFACE"))
      (placement (find-symbol "DOCUMENT-PARAGRAPH-RECORD-PLACEMENT-KEY" "EIKONAL.EDITOR.SURFACE"))
      (line-placement (find-symbol "LINE-BOX-PARAGRAPH-PLACEMENT-KEY" "EIKONAL.TYPESETTING")))
  (unless (and content (fboundp content) placement (fboundp placement)
               line-placement (fboundp line-placement))
    (format t "~&@@@ 失败 RK1 placement 键未实现（content=~s placement=~s line=~s）~%"
            content placement line-placement)
    (format t "~&@@@ RECORD-REUSE-EQUIVALENCE：检查数 = 1，失败数 = 1~%")
    (format t "~&@@@ RECORD-REUSE-EQUIVALENCE-FAILED~%")
    (uiop:quit 1)))

;;; --- a short corpus; all paragraphs share one right-aligned group ----------

(defparameter *doc* (merge-pathnames ".scratch/rk1-reuse-equivalence.md" (uiop:getcwd)))
(ensure-directories-exist *doc*)
(with-open-file (out *doc* :direction :output :if-exists :supersede)
  (format out "First paragraph is deliberately short.~%~%")
  (dotimes (i 40)
    (format out "Paragraph ~d has a few words ~a.~%~%" i
            (make-string (mod i 6) :initial-element #\x))))

(defvar *frame* nil)
(defvar *process* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-open :command-table global-table)
    ((path 'string))
  (open-path path))
(cl:in-package #:cl-user)

;;; --- helpers ---------------------------------------------------------------

(defun make-para-style (align-width)
  "A fresh closure each call: TYPESET-DOCUMENT keys its layout on the function
object, so changing the captured width forces a real relayout."
  (lambda (nodes width)
    (declare (ignore nodes width))
    (list :group :probe :align :right :align-width align-width :before 3 :after 3)))

(defun record-text (record)
  (or (ignore-errors (eikonal.clim:text-displayed-output-record-string record))
      (ignore-errors (slot-value record 'climi::string))))

(defun text-snapshot (pane)
  "Absolute (x, y) + string for every painted text record, in tree order."
  (let ((history (eikonal.clim:stream-output-history pane))
        (rows '()))
    (labels ((walk (record ox oy)
               (multiple-value-bind (rx ry)
                   (eikonal.clim:output-record-position record)
                 (let ((ax (+ ox rx)) (ay (+ oy ry))
                       (text (record-text record)))
                   (when text
                     (push (list (round (* 16 ax)) (round (* 16 ay)) text) rows))
                   (dolist (child (ignore-errors
                                   (coerce (eikonal.clim:output-record-children record)
                                           'list)))
                     (walk child ax ay))))))
      (when history (walk history 0 0)))
    (nreverse rows)))

(defun first-paragraph-record (pane)
  (let ((history (eikonal.clim:stream-output-history pane)))
    (labels ((find-record (record)
               (if (typep record 'eikonal.editor.surface::document-paragraph-record)
                   record
                   (some #'find-record
                         (ignore-errors
                           (coerce (eikonal.clim:output-record-children record)
                                   'list))))))
      (and history (find-record history)))))

(defun paragraph-keys (record)
  (list (eikonal.editor.surface::document-paragraph-record-content-key record)
        (eikonal.editor.surface::document-paragraph-record-placement-key record)))

(defun counts (pane)
  (list :recorded (eikonal.editor.surface::document-surface-last-recorded-paragraph-count pane)
        :reused (eikonal.editor.surface::document-surface-last-reused-paragraph-count pane)))

(defun clear-and-refresh (pane)
  (eikonal.clim:window-clear pane)
  (clrhash (eikonal.editor.surface::document-surface-paragraph-record-cache pane))
  (eikonal.editor.surface:document-surface-invalidate-layout pane)
  (eikonal.editor.surface:document-surface-refresh pane)
  (sleep 0.1))

(defun probe-render (frame)
  "Runs on the frame thread; returns the measurements as a plist."
  (let ((pane (eikonal.editor.base:frame-main-surface-pane frame)))
    ;; Baseline: right-aligned group at 600.
    (setf (eikonal.editor.surface:document-surface-paragraph-style pane)
          (make-para-style 600))
    (clear-and-refresh pane)
    (let* ((baseline-record (first-paragraph-record pane))
           (baseline-keys (and baseline-record (paragraph-keys baseline-record)))
           (baseline-counts (counts pane))
           (baseline (text-snapshot pane)))
      ;; Same content, group width 600 -> 580: placement changes.
      (setf (eikonal.editor.surface:document-surface-paragraph-style pane)
            (make-para-style 580))
      (eikonal.editor.surface:document-surface-invalidate-layout pane)
      (eikonal.editor.surface:document-surface-refresh pane)
      (sleep 0.1)
      (let* ((changed-record (first-paragraph-record pane))
             (changed-keys (and changed-record (paragraph-keys changed-record)))
             (changed-counts (counts pane))
             (changed (text-snapshot pane)))
        ;; A full re-record of the same 580 layout must agree.
        (clear-and-refresh pane)
        (let* ((full-record (first-paragraph-record pane))
               (full-keys (and full-record (paragraph-keys full-record)))
               (full (text-snapshot pane)))
          ;; Same placement again: reuse should come back.
          (eikonal.editor.surface:document-surface-invalidate-layout pane)
          (eikonal.editor.surface:document-surface-refresh pane)
          (sleep 0.1)
          (let* ((repeat-counts (counts pane))
                 (report (eikonal.editor.platform::platform-output-record-report
                          frame pane)))
            (list :baseline-keys baseline-keys
                  :baseline-counts baseline-counts
                  :changed-keys changed-keys
                  :changed-counts changed-counts
                  :full-keys full-keys
                  :repeat-counts repeat-counts
                  :baseline-rows (length baseline)
                  :changed-rows (length changed)
                  :full-rows (length full)
                  :reuse-equals-full (equal changed full)
                  :report-paragraphs (getf report :paragraphs))))))))

;;; --- assertions ------------------------------------------------------------

(defun run-checks (result)
  (let* ((base (getf result :baseline-keys))
         (changed (getf result :changed-keys))
         (full (getf result :full-keys))
         (changed-counts (getf result :changed-counts))
         (repeat-counts (getf result :repeat-counts)))
    (format t "~&@@@ ~s~%" result)
    (check "基线/改宽都有内容键与放置键"
           (and base changed full (first base) (second base)
                (first changed) (second changed)))
    (check "内容键不变" (equal (first base) (first changed)))
    (check "放置键随组宽变化" (not (equal (second base) (second changed))))
    (check "组合键随之变化"
           (not (equal (list (first base) (second base))
                       (list (first changed) (second changed)))))
    (check "改宽后全部重录（不再复用旧位置）"
           (and (zerop (getf changed-counts :reused))
                (plusp (getf changed-counts :recorded)))
           (format nil "~s" changed-counts))
    (check "全量重录与改宽后的记录逐项一致"
           (getf result :reuse-equals-full)
           (format nil "rows baseline=~d changed=~d full=~d"
                   (getf result :baseline-rows)
                   (getf result :changed-rows)
                   (getf result :full-rows)))
    (check "同一放置再次刷新仍复用"
           (and (zerop (getf repeat-counts :recorded))
                (plusp (getf repeat-counts :reused)))
           (format nil "~s" repeat-counts))
    (let ((paragraphs (getf result :report-paragraphs)))
      (check "records 报告分别给出 content/placement"
             (and paragraphs
                  (getf (first paragraphs) :content-width)
                  (getf (first paragraphs) :placement-lines))
             (format nil "~s" (first paragraphs))))))

;;; --- main ------------------------------------------------------------------

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "rk1 reuse equivalence"))
       (check "离屏 editor frame 起来"
              (loop repeat 9000
                    until (and *frame* (eikonal.editor.api:editor-window *frame*))
                    do (sleep 0.01)
                    finally (return (and *frame*
                                         (eikonal.editor.api:editor-window *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* (list 'eikonal.editor.base::com-probe-open (namestring *doc*)))
       (sleep 1)
       (run-checks
        (eikonal.editor.platform::editor-call-on-frame
         *frame*
         (lambda () (probe-render *frame*))
         :seconds 180)))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ RECORD-REUSE-EQUIVALENCE：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ RECORD-REUSE-EQUIVALENCE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RECORD-REUSE-EQUIVALENCE-FAILED~%") (uiop:quit 1)))
