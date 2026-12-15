;;; DEBUGGER --- *Debugger* buffer for the last failed eval (RP1 A4).
;;;
;;; A4's blocking "pick a restart while the condition is alive" loop needs a
;;; live condition; this first slice is the post-mortem half: after the stack
;;; unwound, show the condition, the restarts that *were* available, the
;;; structured backtrace and the form, and offer R (retry = evaluate the form
;;; again) plus quitting the debugger window.  The restart list is explicitly
;;; marked as no longer invokable so the UI does not pretend otherwise.
(cl:in-package #:eikonal.editor.platform)

(defvar *debugger-buffer* nil
  "The latest *Debugger* buffer.")
(defvar *debugger-pane* nil
  "The split pane showing *Debugger*, if one has been made.")

(defun debugger-failed-p (result)
  (and result (eq (eval-result-status result) :failed)))

(defun debugger-text (result)
  "Human-readable post-mortem for RESULT: condition, restarts, backtrace, form."
  (if (not (debugger-failed-p result))
      "--- debugger ---\n上次求值没有错误。\n"
      (let ((plist (eval-result-plist result)))
        (with-output-to-string (out)
          (format out "--- debugger ---~%")
          (format out "status:    ~a~%" (getf plist :status))
          (let ((condition (getf plist :condition)))
            (when condition
              (format out "condition: ~a: ~a~%"
                      (getf condition :code) (getf condition :message))
              (format out "class:     ~a~%" (getf condition :class))))
          (format out "form:      ~a~%" (or (getf plist :form) "(unknown)"))
          (let ((restarts (getf plist :restarts)))
            (format out "restarts:~%")
            (if (null restarts)
                (format out "  (none)~%")
                (loop for restart in restarts
                      for index from 0
                      do (format out "  ~d  ~a  ~a~%"
                                 index
                                 (getf restart :name)
                                 (or (getf restart :description) ""))))
            (when restarts
              (format out "  注：栈已展开，这些 restart 不能再调用；R 重跑整个 form。~%")))
          (format out "backtrace:~%~a~%"
                  (eikonal.editor.platform:eval-backtrace-text (getf plist :backtrace)))
          (format out "~%M-x lisp-debugger-retry 重跑，M-x lisp-debugger-quit 收起。~%")))))

(defun show-debugger (result)
  "Show RESULT's post-mortem in a *Debugger* text buffer (split pane)."
  (handler-case
      (let ((buffer (base:make-text-buffer-from-string
                     (debugger-text result) :mode (base:find-mode 'text-mode))))
        (setf (base:buffer-name buffer) "*Debugger*"
              (base:buffer-mode buffer) (base:find-mode 'debugger-mode)
              (base:buffer-read-only-p buffer) t
              *debugger-buffer* buffer)
        (let ((pane *debugger-pane*))
          (unless (and pane (eikonal.clim:sheet-grafted-p pane))
            (setf pane (split-window-in-frame)))
          (when pane
            (show-buffer buffer eikonal.clim:*application-frame* pane)
            (setf *debugger-pane* pane))
          buffer))
    (error (condition)
      (declare (ignore condition))
      nil)))

(defun debugger-retry-result (result &key package (thread :worker))
  "Evaluate RESULT's form again and answer the new EVAL-RESULT.

This is R in the post-mortem debugger: the whole form, not a restart.  Answers
NIL when RESULT has no form to re-run."
  (let ((form (and result (eval-result-form result))))
    (when form
      (eval-form form
                 :source :tool
                 :caller :human
                 :package (or package *package*)
                 :thread thread))))

(defun debugger-retry (result)
  "Retry RESULT and refresh the last-result / debugger UI; answer the new result."
  (let* ((package (and (current-buffer)
                       (handler-case (base:buffer-package (current-buffer))
                         (error () *package*))))
         (new (debugger-retry-result result :package package)))
    (cond
      ((null new)
       (display-message "没有可重跑的 form。"))
      (t
       (eikonal.editor.platform:present-eval-result (eval-result-form result) new)
       (if (debugger-failed-p new)
           (progn (show-debugger new)
                  (display-message "仍然失败：~a"
                                        (eikonal.editor.platform:eval-result-summary new)))
           (display-message "~a" (eikonal.editor.platform:eval-result-summary new)))))
    new))

;;; ---------------------------------------------------------------------------
;;; Blocking restart prompt (opt-in via M-x lisp-debugger-toggle)
;;; ---------------------------------------------------------------------------

(defun debugger-choice-options (restarts)
  "Label -> value alist for READ-DEBUGGER-CHOICE.

Each restart becomes \"INDEX: NAME\" mapped to INDEX; the last two entries are
\"q: abort\" -> :ABORT and \"R: retry\" -> :RETRY.
"
  (append
   (loop for restart in restarts
         for index from 0
         collect (cons (format nil "~d: ~a" index (getf restart :name)) index))
   (list (cons "q: abort" :abort)
         (cons "R: retry" :retry))))

(defun debugger-choice-items (options)
  "把 DEBUGGER-CHOICE-OPTIONS 的 (label . value) 转成选择卡条目。"
  (loop for (label . value) in options
        collect (list :label label :value value)))

(defun %read-debugger-choice-choose-one (condition options labels &key auto-submit)
  "旧的 CLIM CHOOSE-ONE 路径：无 frame/offscr 探针/同步适配不可用时回退。"
  (multiple-value-bind (label cancelled)
      (eikonal.editor.base:choose-one labels
                                      :prompt (format nil "~a | Restart: " condition)
                                      :default (first labels)
                                      :auto-submit auto-submit)
    (if cancelled
        :abort
        (or (cdr (assoc label options :test #'string=)) :abort))))

(defun read-debugger-choice (condition restarts &key auto-submit)
  "Choose a restart for CONDITION from RESTARTS.

Answers an index, :ABORT, or :RETRY (see DEBUGGER-CHOICE).  Interactive calls
from a worker thread use the shared chooser card on the frame thread and wait
for the answer; no frame / AUTO-SUBMIT probes fall back to CLIM CHOOSE-ONE.  A
cancelled prompt aborts; %EVAL-ASK-DEBUGGER turns a signalling chooser into
:ABORT as well.
"
  (let* ((options (debugger-choice-options restarts))
         (labels (mapcar #'car options))
         (frame (and (boundp 'eikonal.clim:*application-frame*)
                     (symbol-value 'eikonal.clim:*application-frame*))))
    (if (and (not auto-submit)
             (typep frame 'eikonal)
             (eikonal.clim:frame-process frame)
             (not (eq (eikonal.clim:frame-process frame)
                      (eikonal.clim.sys:current-process))))
        (multiple-value-bind (value cancelled available)
            (eikonal.editor.base::choose-from-list-sync
             frame
             (debugger-choice-items options)
             :eyebrow "重启"
             :title (format nil "~a" condition))
          (if available
              (if cancelled :abort value)
              (%read-debugger-choice-choose-one condition options labels
                                                :auto-submit auto-submit)))
        (%read-debugger-choice-choose-one condition options labels
                                          :auto-submit auto-submit))))

(setf eikonal.editor.platform:*eval-debugger-choice-function* #'read-debugger-choice)

(eikonal.editor.base:define-user-command
    (lisp-debugger-toggle :name "Toggle debugger prompt"
                          :command-table global-table
                          :safety :read
                          :approval :never
                          :undo-group nil
                          :agent-callable :no)
    ()
  "Turn the blocking restart prompt for eval errors on/off (M-x)."
  (setf eikonal.editor.platform:*eval-debugger-p* (not eikonal.editor.platform:*eval-debugger-p*))
  (display-message "求值错误时选择 restart：~a"
                        (if eikonal.editor.platform:*eval-debugger-p* "开" "关")))

(eikonal.editor.base:define-user-command
    (lisp-debugger :name "Show Lisp debugger"
                   :command-table global-table
                   :safety :read
                   :approval :never
                   :undo-group nil
                   :agent-callable :no)
    ()
  "Show the last failed eval in *Debugger* (post-mortem)."
  (if (debugger-failed-p eikonal.editor.platform:*last-eval-result*)
      (show-debugger eikonal.editor.platform:*last-eval-result*)
      (display-message "上次求值没有错误。")))

(eikonal.editor.base:define-user-command
    (lisp-debugger-retry :name "Retry last failed eval"
                         :command-table global-table
                         :safety :write
                         :approval :never
                         :undo-group nil
                         :agent-callable :no)
    ()
  "Re-evaluate the form from the last failed eval (R in *Debugger*)."
  (debugger-retry eikonal.editor.platform:*last-eval-result*))

(eikonal.editor.base:define-user-command
    (lisp-debugger-quit :name "Quit debugger window"
                        :command-table global-table
                        :safety :read
                        :approval :never
                        :undo-group nil
                        :agent-callable :no)
    ()
  "Hide the *Debugger* split pane (M-x)."
  (let ((pane *debugger-pane*))
    (if (and pane (eikonal.clim:sheet-grafted-p pane))
        (progn (delete-window-in-frame eikonal.clim:*application-frame* pane)
               (setf *debugger-pane* nil)
               (display-message "已收起 *Debugger*。"))
        (display-message "没有打开的 *Debugger*。"))))

;;; ---------------------------------------------------------------------------
;;; *Debugger* 的局部键表（R 重跑 / q 收起）
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-command-table debugger-table
  :inherit-from (text-editing-table))

(base:define-mode debugger-mode
    (:description "Debugger"
     :documentation "失败求值的事后视图：R 重跑整个 form，q 收起窗口。"
     :lighter "Debugger"
     :priority 10
     :command-table 'debugger-table)
  nil)

(bind-key 'debugger-table '(#\R) 'lisp-debugger-retry)
(bind-key 'debugger-table '(#\r) 'lisp-debugger-retry)
(bind-key 'debugger-table '(#\q) 'lisp-debugger-quit)


(eikonal.editor.base:define-user-command
    (lisp-command-restart-toggle :name "Toggle command restart prompt"
                                 :command-table global-table
                                 :safety :read
                                 :approval :never
                                 :undo-group nil
                                 :agent-callable :no)
    ()
  "Turn the minibuffer restart prompt for failed commands on/off (M-x)."
  (setf *command-restart-prompt-p* (not *command-restart-prompt-p*))
  (display-message "命令失败时问 restart：~a"
                   (if *command-restart-prompt-p* "开" "关")))
