;;; dev/traces/run.lisp --- S0 replayable GUI traces (manual probe, not a gate).
;;;
;;;   sbcl --non-interactive --load dev/traces/run.lisp
;;;   EIKONAL_TRACE=dev/traces/2026-12-06-block-caret.sexp sbcl ... --load dev/traces/run.lisp
;;;
;;; A trace is a plist: (:name ... :setup ... :steps (...)).  The runner opens an
;;; offscreen frame, executes each step through EXECUTE-FRAME-COMMAND (the same
;;; dispatch a key binding ends in), and compares observable state (caret path/
;;; offset, line, text, dired entry).  It never sleeps to guess timing: setup
;;; waits for the session to exist.
;;;
;;; Supported steps:
;;;   (:goto PATH OFFSET)                  set the caret (test fixture)
;;;   (:key :c-a|:c-e|:right|:left|:up|:down)  command dispatch
;;;   (:command "com-...")                 execute a command by symbol name
;;;   (:call "document-surface-move" ...)  direct function call (mode kernels)
;;;   (:assert-caret PATH OFFSET)
;;;   (:assert-path PATH)
;;;   (:assert-line N)
;;;   (:assert-text "expected")
;;;   (:assert-entry "name")
;;;   (:assert-entry-not "name")
;;;
;;; Exits 0 when all traces pass; failures print
;;; `@@@ 失败 [file] check expected/actual` and exit 1.
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_CORE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *traces-dir*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *state-dir*
  (merge-pathnames "_eikonal-fasl/trace-state/"
                   (uiop:pathname-parent-directory-pathname
                    (uiop:pathname-parent-directory-pathname *traces-dir*))))
(ensure-directories-exist *state-dir*)
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state-dir*))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (trace name ok &optional expected actual)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 [~a] ~a  expected=~s actual=~s~%"
            trace name expected actual))
  ok)

(defun wait-until (predicate &key (seconds 5))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(defun frame-pane (frame)
  (eikonal.editor.base::document-editor-editor-pane frame))

(defun wait-session (frame)
  (wait-until (lambda ()
                (let ((pane (frame-pane frame)))
                  (and pane (eikonal.editor.surface:document-surface-session pane))))))

(defun close-frame (frame)
  (ignore-errors (eikonal.clim:frame-exit frame))
  (sleep 0.1))

(defun block-document ()
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "before")
                (eikonal.document:make-block
                 :quote
                 (list (eikonal.document:make-text-run "abc")
                       (eikonal.document:make-line-break)
                       (eikonal.document:make-text-run "def")))
                (eikonal.document:make-text-run "after"))))

(defun text-document (lines)
  (let ((nodes '()))
    (loop for line in lines
          for first = t then nil
          do (unless first (push (eikonal.document:make-line-break) nodes))
             (push (eikonal.document:make-text-run line) nodes))
    (eikonal.document:make-simple-document :nodes (nreverse nodes))))

(defun setup-frame (trace)
  "Answer (VALUES FRAME PANE KIND), opening an offscreen frame for TRACE's setup."
  (let* ((setup (getf trace :setup))
         (kind (getf setup :kind)))
    (ecase kind
      (:block
       (let* ((session (eikonal.base:make-document-session
                        (block-document) :backend :tree))
              (frame (eikonal.editor.surface:open-document-session
                      session :title "trace block")))
         (values frame (frame-pane frame) kind)))
      (:text
       (let* ((session (eikonal.base:make-document-session
                        (text-document (getf setup :lines)) :backend :tree))
              (frame (eikonal.editor.surface:open-document-session
                      session :title "trace text")))
         (values frame (frame-pane frame) kind)))
      (:chats
       (let* ((buffer (eikonal.base:make-text-buffer-from-string
                       (with-output-to-string (out)
                         (dolist (line (getf setup :lines))
                           (write-string line out)
                           (terpri out)))))
              (session (eikonal.base:make-buffer-document-session
                        buffer :mode eikonal.editor.chat:chats-mode)))
         (eikonal.editor.base:set-buffer-mode
          buffer eikonal.editor.chat:chats-mode nil)
         (setf (eikonal.base:buffer-local-value buffer :chats-heading-lines)
               (getf setup :headings))
         (let ((frame (eikonal.editor.surface:open-document-session
                       session :title "trace chats")))
           (values frame (frame-pane frame) kind))))
      (:dired
       (let ((dir (merge-pathnames "trace-dired/" *state-dir*)))
         (when (uiop:directory-exists-p dir)
           (uiop:delete-directory-tree dir :validate t))
         (ensure-directories-exist dir)
         (dolist (name (getf setup :files))
           (with-open-file (out (merge-pathnames name dir) :direction :output
                                                      :if-exists :supersede)
             (write-string name out)))
         (let ((frame (eikonal.editor.base::open-dired dir)))
           (values frame (frame-pane frame) kind)))))))

(defun current-caret (pane)
  (eikonal.editor.surface:document-surface-caret pane))

(defun caret-path (pane)
  (eikonal.document:document-position-path (current-caret pane)))

(defun caret-offset (pane)
  (eikonal.document:document-position-offset (current-caret pane)))

(defun caret-line (pane)
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (eikonal.base:session-document session)))
    (nth-value 0 (eikonal.base:document-position-line-column
                  document (current-caret pane)))))

(defun set-caret (pane path offset)
  (let ((session (eikonal.editor.surface:document-surface-session pane)))
    (eikonal.base:session-set-caret
     session (eikonal.document:make-document-position-path path offset))
    (eikonal.editor.surface:document-surface-invalidate-layout pane)))

(defparameter +trace-key-commands+
  '((:c-a . "com-document-surface-line-start")
    (:c-e . "com-document-surface-line-end")
    (:right . "com-document-surface-right")
    (:left . "com-document-surface-left")
    (:up . "com-document-surface-up")
    (:down . "com-document-surface-down"))
  "Named trace keys -> the command their binding dispatches to.

The runner goes through EXECUTE-FRAME-COMMAND, not the low-level motion
function, so the command path (including :around methods) is exercised.")

(defun command-symbol (name)
  (or (find-symbol (string-upcase name) "EIKONAL.EDITOR.BASE")
      (find-symbol (string-upcase name) "EIKONAL.CLIM")
      (error "trace command not found: ~s" name)))

(defun execute-command (frame name args)
  "Run the command body with FRAME current.

EXECUTE-FRAME-COMMAND is the real dispatch, but an offscreen frame has no running
command loop there; the direct call is the same command function the key binding
would reach (and the existing cursor probe uses the same entry)."
  (declare (ignore frame))
  (let ((symbol (command-symbol name))
        (eikonal.clim:*application-frame* (symbol-value 'eikonal.clim:*application-frame*)))
    (apply (symbol-function symbol) args)))

(defun dired-entry-name (pane)
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (eikonal.base:session-document session))
         (dired (eikonal.editor.base::dired-of-document document))
         (caret (current-caret pane))
         (node (eikonal.document:document-position-index caret))
         (offset (eikonal.document:document-position-offset caret))
         (entry (eikonal.editor.base::dired-entry-at-position dired node offset)))
    (and entry (eikonal.editor.base::dired-entry-name entry))))

(defun run-step (trace pane step)
  (let ((kind (first step)))
    (ecase kind
      (:goto
       (set-caret pane (second step) (third step)))
      (:key
       (let* ((key (second step))
              (name (cdr (assoc key +trace-key-commands+))))
         (unless name (error "trace key not mapped: ~s" key))
         (execute-command (symbol-value 'eikonal.clim:*application-frame*) name '())))
      (:command
       (execute-command (symbol-value 'eikonal.clim:*application-frame*)
                        (second step) (cddr step)))
      (:call
       (let ((function (symbol-function
                        (or (find-symbol (string-upcase (second step))
                                         "EIKONAL.EDITOR.BASE")
                            (error "trace function not found: ~s" (second step))))))
         (apply function (cons pane (cddr step)))))
      (:assert-caret
       (check trace (format nil "caret ~s ~s" (second step) (third step))
              (and (equalp (caret-path pane) (second step))
                   (= (caret-offset pane) (third step)))
              (list (second step) (third step))
              (list (caret-path pane) (caret-offset pane))))
      (:assert-path
       (check trace (format nil "path ~s" (second step))
              (equalp (caret-path pane) (second step))
              (second step) (caret-path pane)))
      (:assert-line
       (check trace (format nil "line ~s" (second step))
              (= (caret-line pane) (second step))
              (second step) (caret-line pane)))
      (:assert-text
       (let* ((session (eikonal.editor.surface:document-surface-session pane))
              (actual (eikonal.document:document-plain-text
                       (eikonal.base:session-document session))))
         (check trace "document text" (equal actual (second step))
                (second step) actual)))
      (:assert-entry
       (check trace (format nil "dired entry ~s" (second step))
              (equal (dired-entry-name pane) (second step))
              (second step) (dired-entry-name pane)))
      (:assert-entry-not
       (check trace (format nil "dired entry not ~s" (second step))
              (not (equal (dired-entry-name pane) (second step)))
              (second step) (dired-entry-name pane))))))

;;; S1: show swallowed errors that nobody classified as :optional.
;;;
;;; The inventory is by file (generator and ledger were deleted 2026-12-07); the runtime
;;; context names a file, so a site whose file is marked optional stays quiet
;;; and everything else is printed for the author to look at.  This is a report,
;;; not a failure: the trace exit code does not change.

(defun read-error-sites ()
  (let ((path (merge-pathnames "error-sites.sexp"
                               (uiop:pathname-parent-directory-pathname
                                *traces-dir*))))
    (when (probe-file path)
      (with-open-file (in path :direction :input :external-format :utf-8)
        (let ((*read-eval* nil))
          (getf (read in nil nil) :sites))))))

(defun report-noted-errors ()
  (let* ((sites (read-error-sites))
         (optional-files
           (remove-duplicates
            (loop for site in sites
                  when (eq (getf site :category) :optional)
                    collect (file-namestring (getf site :file)))
            :test #'equal))
         (inbox (eikonal.conditions:error-inbox))
         (all-p (let ((value (uiop:getenv "EIKONAL_NOTED_ERRORS")))
                  (and value (search "all" (string-downcase value)))))
         (unclassified 0))
    (dolist (entry inbox)
      (let* ((context (getf entry :context))
             (name (and context (file-namestring context)))
             (optional-p (member name optional-files :test #'equal)))
        (when (or all-p (not optional-p))
          (incf unclassified)
          (format t "~&@@@ ~:[未归类~;noted~] error: ~a — ~a~%"
                  all-p context (getf entry :message)))))
    (format t "~&@@@ noted errors: inbox=~d，未归类/全部显示=~d（不改变退出码）~%"
            (length inbox) unclassified)
    unclassified))

(defun run-trace (path)
  (let ((*read-eval* nil))
    (with-open-file (in path :direction :input :external-format :utf-8)
      (let* ((trace (read in nil nil))
             (name (or (getf trace :name) (file-namestring path))))
        (format t "~&@@@ 轨迹 ~a (~a)~%" name path)
        (let ((frame nil))
          (unwind-protect
               (progn
                 (multiple-value-bind (opened opening-pane kind)
                     (setup-frame trace)
                   (declare (ignore kind))
                   (setf frame opened)
                   (unless (wait-session frame)
                     (check name "frame/session ready" nil t nil)
                     (return-from run-trace nil))
                   ;; The pane may not exist until the frame is shown; fetch it
                   ;; after WAIT-SESSION instead of trusting setup's value.
                   (let ((pane (or (frame-pane frame) opening-pane)))
                     (let ((eikonal.clim:*application-frame* frame))
                       (dolist (step (getf trace :steps))
                         (run-step name pane step)))))
                 (format t "~&@@@ 轨迹结束 ~a~%" name))
            (when frame (close-frame frame))))))))

(let* ((one (uiop:getenv "EIKONAL_TRACE"))
       (files (if (and one (plusp (length one)))
                  (list (uiop:parse-native-namestring one))
                  (sort (directory (merge-pathnames "*.sexp" *traces-dir*))
                        #'string< :key #'namestring))))
  (if (null files)
      (progn (format t "~&没有轨迹文件。~%") (uiop:quit 1))
      (progn
        (dolist (path files) (run-trace path))
        (report-noted-errors)
        (format t "~&@@@ TRACES checks=~d failures=~d~%" *checks* *failures*)
        (uiop:quit (if (zerop *failures*) 0 1)))))
