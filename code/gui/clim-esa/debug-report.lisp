;;; DEBUG-REPORT --- one merged, bounded failure report (LD1.1).
;;;
;;; The condition lives in the debugger, restarts in COMMAND-OUTCOME, input in
;;; INPUT-TRACE, state in the document, and recent forms in EVAL-LOG.  This file
;;; joins them into one plist for an agent and a short text view for a human.
;;; Nothing is collected on the normal path: callers build a report only when a
;;; failure is already being examined, and every section is bounded so a report
;;; stays under *DEBUG-REPORT-MAX-BYTES*.
(cl:in-package #:eikonal.editor.platform)

(defparameter *debug-report-backtrace-limit* 20)
(defparameter *debug-report-input-limit* 20)
(defparameter *debug-report-eval-limit* 10)
(defparameter *debug-report-max-bytes* 8192)
(defparameter *debug-report-max-value-chars* 500
  "上限：command args/value 与 condition 槽值打印的字符数；超出截断。")

(defun %debug-time-string (&optional (universal-time (get-universal-time)))
  "Local ISO-8601 timestamp; the offset is spelled explicitly."
  (multiple-value-bind (second minute hour day month year dow dst zone)
      (decode-universal-time universal-time)
    (declare (ignore dow dst))
    (let* ((minutes (round (* 60 zone)))
           (offset (abs minutes)))
      (format nil "~4,'0d-~2,'0d-~2,'0dT~2,'0d:~2,'0d:~2,'0d~a~2,'0d:~2,'0d"
              year month day hour minute second
              (if (minusp minutes) "-" "+")
              (floor offset 60) (mod offset 60)))))

;;; ---------------------------------------------------------------------------
;;; Conditions
;;; ---------------------------------------------------------------------------

(defun %condition-slot-plist (condition)
  "Bound slots of CONDITION as a plist; values are printed bounded."
  (with-noted-errors ()
    (loop for slot in (sb-mop:class-slots (class-of condition))
          for name = (sb-mop:slot-definition-name slot)
          when (slot-boundp condition name)
            append (list name (eikonal.editor.platform:platform-runtime-print
                               (slot-value condition name) 500)))))

(defgeneric condition->plist (condition)
  (:documentation
   "CONDITION as data for an agent: class, message, report and bound slots.

`:REPORT` is still the human view; slots are the machine view.  Bounded on
purpose — a slot holding a document must not make the report enormous.")
  (:method ((condition condition))
    (list :class (string-downcase (symbol-name (class-name (class-of condition))))
          :message (eikonal.editor.platform:platform-runtime-truncate (princ-to-string condition) 1000)
          :slots (%condition-slot-plist condition)))
  (:method ((condition null))
    nil))

(defun %debug-print-value (value)
  (eikonal.editor.platform:platform-runtime-print value 500))

;;; ---------------------------------------------------------------------------
;;; Restarts / backtrace
;;; ---------------------------------------------------------------------------

(defun %debug-restarts (condition)
  "All restarts at the failure point, keyword-named ones first.

LIVE is NIL when the stack has already unwound; the names then come from the
command outcome and cannot be invoked any more."
  (if condition
      (loop for restart in (with-noted-errors () (compute-restarts condition))
            for name = (with-noted-errors () (restart-name restart))
            collect (list :name (and name (string-downcase (symbol-name name)))
                          :keyword (and name (keywordp name) t)
                          :description (eikonal.editor.platform:platform-runtime-truncate
                                        (princ-to-string restart) 300)
                          :live t))
      nil))

(defun %debug-backtrace (&key (limit *debug-report-backtrace-limit*))
  (when (fboundp 'eikonal.editor.platform:%eval-backtrace-frames)
    (with-noted-errors ()
      (funcall 'eikonal.editor.platform:%eval-backtrace-frames :limit limit))))
(defun %debug-outcome-restarts (outcome)
  "Restarts recorded on OUTCOME when the stack is already unwound; not live."
  (loop for entry in (and outcome (command-outcome-recoveries outcome))
        collect (list :name (string-downcase
                             (symbol-name (getf entry :name)))
                      :keyword t
                      :description (getf entry :label)
                      :live nil)))


;;; ---------------------------------------------------------------------------
;;; Document / command / eval state
;;; ---------------------------------------------------------------------------

(defun %debug-document-state ()
  "Current document's identity and counters; NIL when no session is current.

Counts are O(1) except annotations, which is a list length."
  (with-noted-errors ()
    (let* ((session (eikonal.editor.surface:current-document-session))
           (document (and session (base:session-document session))))
      (when document
        (list :class (string-downcase (class-name (class-of document)))
              :revision (with-noted-errors () (doc:document-revision document))
              :edit-epoch (with-noted-errors () (doc:document-edit-epoch document))
              :nodes (with-noted-errors () (doc:document-node-count document))
              :undo-depth (with-noted-errors () (doc:document-undo-depth document))
              :redo-depth (with-noted-errors () (doc:document-redo-depth document))
              :annotations (with-noted-errors ()
                             (length (doc:document-annotations document))))))))

(defun %debug-command-outcome (&optional frame)
  (or (and (boundp '*command-outcome*) *command-outcome*)
      (and frame (with-noted-errors () (frame-last-command-outcome frame)))))

(defun %debug-outcome-plist (outcome)
  (when outcome
    ;; Command args/value are user data and can be arbitrarily large; the
    ;; report is a summary, so print them bounded (LD1.6 polish: a 10k-element
    ;; arg list used to push the report past *DEBUG-REPORT-MAX-BYTES*).
    (list :status (command-outcome-status outcome)
          :command (let ((command (command-outcome-command outcome)))
                     (and command (string-downcase (string command))))
          :args (eikonal.editor.platform:platform-runtime-print (command-outcome-args outcome)
                                        *debug-report-max-value-chars*)
          :value (eikonal.editor.platform:platform-runtime-print (command-outcome-value outcome)
                                         *debug-report-max-value-chars*)
          :code (command-outcome-code outcome)
          :message (eikonal.editor.platform:platform-runtime-truncate (command-outcome-message outcome)
                                              1000)
          :recoveries (command-outcome-recoveries outcome)
          :undo-group (command-outcome-undo-group outcome)
          :backtrace (command-outcome-backtrace outcome))))

(defun %debug-recent-evals (&key (limit *debug-report-eval-limit*))
  "Recent eval results from the shared log; a single last result is the fallback."
  (let ((entries (and (fboundp 'eikonal.editor.platform:eval-log-entries)
                      (with-noted-errors () (eikonal.editor.platform:eval-log-entries :limit limit)))))
    (or entries
        (let ((result (and (boundp 'eikonal.editor.platform:*last-eval-result*) eikonal.editor.platform:*last-eval-result*)))
          (when result
            (list (with-noted-errors () (eikonal.editor.platform:eval-result-plist result))))))))

(defun %debug-input-trace (&optional frame &key (limit *debug-report-input-limit*))
  (and frame
       (with-noted-errors ()
         (eikonal.editor.surface:input-trace-entries-plist frame :limit limit))))

(defun %debug-editor-bridge-trace (&optional frame &key (limit 20))
  "最新在前的读桥事件：请求/进入 frame/结束/超时与当时正在执行的命令。"
  (and frame
       (with-noted-errors ()
         (eikonal.editor.platform:editor-bridge-trace frame :limit limit))))

;;; ---------------------------------------------------------------------------
;;; The report
;;; ---------------------------------------------------------------------------

(defun %debug-noted-errors ()
  "Swallowed failures seen by WITH-NOTED-ERRORS: count, last one, and the top
sites.  This is what makes a degraded path visible in the debug report instead
of only on stderr."
  (let ((summary (noted-error-summary)))
    (list :count (noted-error-count)
          :last (noted-error-last)
          :top (loop for (site . count) in summary
                     repeat 8
                     collect (list :site site :count count)))))

(defun debug-report (&key condition frame (live (not (null condition)))
                       (backtrace-limit *debug-report-backtrace-limit*)
                       (input-limit *debug-report-input-limit*)
                       (eval-limit *debug-report-eval-limit*))
  "Merge the current failure into a bounded plist (schema §4.1).

CONDITION is the live condition when called from a handler; FRAME is the
eikonal frame whose input trace and last command outcome should be read.  A
post-mortem call passes no CONDITION and still gets restarts/backtrace from the
command outcome."
  (let* ((outcome (%debug-command-outcome frame))
         (condition (or condition
                        (and outcome (command-outcome-condition outcome))))
         (report
           (list :format 1
                 :time (%debug-time-string)
                 :condition (condition->plist condition)
                 :restarts (if live
                               (%debug-restarts condition)
                               (%debug-outcome-restarts outcome))
                 :backtrace (if live
                                (%debug-backtrace :limit backtrace-limit)
                                (and outcome (command-outcome-backtrace outcome)))
                 :command (%debug-outcome-plist outcome)
                 :input (%debug-input-trace frame :limit input-limit)
                 :editor-bridge (%debug-editor-bridge-trace frame)
                 :document (%debug-document-state)
                 :noted-errors (%debug-noted-errors)
                 :evals (%debug-recent-evals :limit eval-limit)
                 :truncated nil)))
    (%debug-trim report)))

(defun %debug-report-size (report)
  (length (princ-to-string report)))

(defun %debug-trim (report)
  "Shrink REPORT until it prints under *DEBUG-REPORT-MAX-BYTES*.

The order is deliberate: drop recent evals, then input events, then halve the
backtrace.  `:TRUNCATED` records which sections were cut so a reader knows the
report is not the whole frame."
  (let ((report report)
        (truncated '()))
    (labels ((cut (key)
               (when (getf report key)
                 (setf report (list* key nil (remove-key report key)))
                 (push key truncated)
                 report))
             (remove-key (plist key)
               (loop for (k v) on plist by #'cddr
                     unless (eq k key) append (list k v))))
      (flet ((too-big-p () (> (%debug-report-size report) *debug-report-max-bytes*)))
        (when (too-big-p) (cut :evals))
        (when (too-big-p) (cut :input))
        (when (too-big-p) (cut :noted-errors))
        (when (too-big-p)
          (let ((backtrace (getf report :backtrace)))
            (when backtrace
              (setf report (list* :backtrace
                                  (subseq backtrace 0 (min 10 (length backtrace)))
                                  (remove-key report :backtrace)))
              (push :backtrace truncated)))
          (when (too-big-p)
            (let ((condition (getf report :condition)))
              (when condition
                (setf report (list* :condition
                                    (list* :message
                                           (eikonal.editor.platform:platform-runtime-truncate
                                            (getf condition :message) 300)
                                           (remove-key condition :message))
                                    (remove-key report :condition))))))))
      (setf (getf report :truncated) (nreverse truncated))
      report)))

(defun debug-report-text (report &key (limit *debug-report-backtrace-limit*))
  "Human-readable view of REPORT; the plist remains the machine view."
  (with-output-to-string (out)
    (format out "--- debug-report ---~%")
    (format out "time:     ~a~%" (getf report :time))
    (let ((condition (getf report :condition)))
      (format out "condition: ~a~@[ — ~a~]~%"
              (or (getf condition :class) "(none)")
              (getf condition :message)))
    (let ((restarts (getf report :restarts)))
      (if restarts
          (progn
            (format out "restarts:~%")
            (loop for restart in restarts
                  do (format out "  ~a~@[ — ~a~]~%"
                             (getf restart :name) (getf restart :description))))
          (format out "restarts: (none live)~%")))
    (let ((command (getf report :command)))
      (when command
        (format out "command:  ~a (~a)~@[ code=~a~]~%"
                (getf command :command) (getf command :status)
                (getf command :code))
        (format out "args:     ~a~%" (%debug-print-value (getf command :args)))))
    (let ((document (getf report :document)))
      (when document
        (format out "document: ~a revision=~a edit-epoch=~a nodes=~a undo=~a redo=~a annotations=~a~%"
                (getf document :class) (getf document :revision)
                (getf document :edit-epoch) (getf document :nodes)
                (getf document :undo-depth) (getf document :redo-depth)
                (getf document :annotations))))
    (let ((noted (getf report :noted-errors)))
      (when noted
        (let ((last (getf noted :last)))
          (format out "noted:    ~a recorded failure~:p~@[; last ~a: ~a~]~%"
                  (getf noted :count)
                  (getf last :class)
                  (getf last :message)))))
    (let ((backtrace (getf report :backtrace)))
      (format out "backtrace:~%")
      (if backtrace
          (loop for frame in (subseq backtrace 0 (min limit (length backtrace)))
                do (format out "  ~2d: ~a~@[ (~a)~]~%"
                           (getf frame :index) (getf frame :function)
                           (getf frame :source)))
          (format out "  (none)~%")))
    (let ((input (getf report :input)))
      (when input
        (format out "input:    ~a recent event~:p~%" (length input))))
    (let ((evals (getf report :evals)))
      (when evals
        (format out "evals:    ~a recent form~:p~%" (length evals))))
    (let ((truncated (getf report :truncated)))
      (when truncated
        (format out "truncated: ~{~a~^, ~}~%" truncated)))))

;;; ---------------------------------------------------------------------------
;;; Platform / harness entry
;;; ---------------------------------------------------------------------------

(defun platform-debug-report (&optional frame)
  "Report plist plus its `:TEXT` view for the platform query / lisp-debug-report."
  (let ((report (debug-report :frame frame)))
    (append report (list :text (debug-report-text report)))))
