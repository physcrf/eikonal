(cl:in-package #:eikonal.esclados.help)

(defgeneric invoke-with-help-stream (esclados title continuation))

(setf (documentation 'invoke-with-help-stream 'function)
      (format nil "Invoke CONTINUATION with a single argument - a stream~@
                  for writing on-line help for ESCLADOS onto. The stream~@
                  should have the title, or name, TITLE (a string), but~@
                  the specific meaning of this is left to the respective~@
                  ESCLADOS."))

(defmethod invoke-with-help-stream (frame title continuation)
  (declare (ignore frame))
  (funcall continuation
           (eikonal.clim:open-window-stream
            :label title
            :input-buffer (climi::frame-event-queue eikonal.clim:*application-frame*)
            :width 600)))

(defmacro with-help-stream ((stream title) &body body)
  `(invoke-with-help-stream
    eikonal.clim:*application-frame* ,title #'(lambda (,stream) ,@body)))

(setf (documentation 'with-help-stream 'function)
      (format nil "Evaluate `body' with `stream' bound to a stream~@
                   suitable for writing help information on. `Title'~@
                   must evaluate to a string, and will be used for~@
                   naming the resulting stream, if that makes sense~@
                   for the ESCLADOS."))

(defun item-type (item)
  (eikonal.clim:command-menu-item-type item))

(defun item-value (item)
  (eikonal.clim:command-menu-item-value item))

(defun read-gestures-for-help (command-table)
  (eikonal.clim:with-input-focus (t)
    (loop for gestures = (list (cmd:read-gesture))
            then (nconc gestures (list (cmd:read-gesture)))
          for item
            = (cmd:find-gestures-with-inheritance gestures command-table)
          when (null item)
            do (return (values nil gestures))
          when (eq (item-type item) :command)
            do (return (values (item-value item) gestures)))))

(defun describe-key-briefly ()
  (let ((command-table frame:applicable-command-table))
    (multiple-value-bind (command gestures)
        (read-gestures-for-help command-table)
      (when (consp command)
        (setf command (car command)))
      (mini:display-message
       "~{~A ~}~:[is not bound~;runs the command ~:*~A~]"
       (mapcar #'utils:gesture-name gestures)
       (or (eikonal.clim:command-line-name-for-command
            command command-table :errorp nil)
           command)))))

(defun find-keystrokes-for-command (command command-table)
  (let ((keystrokes '()))
    (labels ((helper (command command-table prefix)
               (eikonal.clim:map-over-command-table-keystrokes
                #'(lambda (menu-name keystroke item)
                    (declare (ignore menu-name))
                    (cond ((and (eq (item-type item) :command)
                                (or (and (symbolp (item-value item))
                                         (eq (item-value item) command))
                                    (and (listp (item-value item))
                                         (eq (car (item-value item))
                                             command))))
                           (push (cons keystroke prefix) keystrokes))
                          ((eq (item-type item) :menu)
                           (helper command
                                   (item-value item)
                                   (cons keystroke prefix)))
                          (t nil)))
                command-table)))
      (helper command command-table nil)
      keystrokes)))

(defun find-keystrokes-for-command-with-inheritance (command start-table)
  (let ((keystrokes '()))
    (labels  ((helper (table)
                (let ((keys (find-keystrokes-for-command command table)))
                  (unless (null keys)
                    (push keys keystrokes))
                  (dolist (subtable (eikonal.clim:command-table-inherit-from
                                     (eikonal.clim:find-command-table table)))
                    (helper subtable)))))
      (helper start-table))
    keystrokes))

(defun find-all-keystrokes-and-commands (command-table)
  (let ((results '()))
    (labels ((helper (command-table prefix)
               (eikonal.clim:map-over-command-table-keystrokes
                #'(lambda (menu-name keystroke item)
                    (declare (ignore menu-name))
                    (cond ((eq (item-type item) :command)
                           (push (cons (cons keystroke prefix)
                                       (item-value item))
                                 results))
                          ((eq (item-type item) :menu)
                           (helper (item-value item)
                                   (cons keystroke prefix)))
                          (t nil)))
                command-table)))
      (helper command-table nil)
      results)))

(defun find-all-keystrokes-and-commands-with-inheritance (start-table)
  (let ((results '()))
    (labels  ((helper (table)
                (let ((res (find-all-keystrokes-and-commands table)))
                  (when res  (setf results (nconc res results)))
                  (dolist (subtable (eikonal.clim:command-table-inherit-from
                                     (eikonal.clim:find-command-table table)))
                    (helper subtable)))))
      (helper start-table))
    results))

(defun find-all-commands-and-keystrokes-with-inheritance (start-table)
  (let ((results '()))
    (eikonal.clim:map-over-command-table-commands
     (lambda (command)
       (let ((keys (find-keystrokes-for-command-with-inheritance command start-table)))
         (push (cons command keys) results)))
     start-table
     :inherited t)
    results))

(defun sort-by-name (list)
  (sort list #'string< :key (lambda (item)
                              (symbol-name (if (listp (cdr item))
                                               (cadr item)
                                               (cdr item))))))

(defun sort-by-keystrokes (list)
  (sort list (lambda (a b)
               (cond ((and (characterp a)
                           (characterp b))
                      (char< a b))
                     ((characterp a)
                      t)
                     ((characterp b)
                      nil)
                     (t (string< (symbol-name a)
                                 (symbol-name b)))))
        :key (lambda (item) (second (first (first item))))))

(defun describe-bindings (stream command-table
                          &optional (sort-function #'sort-by-name))
  (eikonal.clim:formatting-table (stream)
    (loop for (keys . command)
            in (funcall sort-function
                        (find-all-keystrokes-and-commands-with-inheritance
                         command-table))
          when (consp command) do (setq command (car command))
            do (eikonal.clim:formatting-row (stream)
                 (eikonal.clim:formatting-cell (stream :align-x :right)
                   (eikonal.clim:with-text-style (stream '(:sans-serif nil nil))
                     (eikonal.clim:present
                      command
                      `(eikonal.clim:command-name :command-table ,command-table)
                      :stream stream)))
                 (eikonal.clim:formatting-cell (stream)
                   (eikonal.clim:with-drawing-options
                       (stream :ink eikonal.clim:+dark-blue+
                               :text-style '(:fix nil nil))
                     (format stream "~&~{~A~^ ~}"
                             (mapcar #'utils:gesture-name (reverse keys))))))
          count command into length
          finally (eikonal.clim:change-space-requirements
                   stream
                   :height (* length (eikonal.clim:stream-line-height stream)))
                  (eikonal.clim:scroll-extent stream 0 0))))

(defun find-paragraphs (string)
  (loop for start = 0 then (+ 2 end)
        for end = (search '(#\Newline #\Newline) string :start2 start)
        collecting
        (nsubstitute #\Space #\Newline (subseq string start end))
        while end))

(defun find-words (paragraph)
  (loop with length = (length paragraph)
        with index = 0
        with start = 0
        while (< index length)
        do (loop until (>= index length)
                 while (member (char paragraph index) '(#\Space #\Tab))
                 do (incf index))
           (setf start index)
           (loop until (>= index length)
                 until (member (char paragraph index) '(#\Space #\Tab))
                 do (incf index))
        until (= start index)
        collecting (string-trim '(#\Space #\Tab #\Newline)
                                (subseq paragraph start index))))

(defun print-paragraph (paragraph stream)
  (terpri stream)
  (let ((words (find-words paragraph)))
    (loop ;; decrease the margin a bit
          with margin = (- (eikonal.clim:stream-text-margin stream) 10)
          with space-width = (eikonal.clim:stream-character-width stream #\Space)
          with current-width = 0
          for word in words
          for word-width = (eikonal.clim:stream-string-width stream word)
          when (> (+ word-width current-width)
                  margin)
            do (terpri stream)
               (setf current-width 0)
          do (princ word stream)
             (princ #\Space stream)
             (incf current-width (+ word-width space-width)))))

(defun print-docstring-for-command
    (command-name command-table &optional (stream *standard-output*))
  (declare (ignore command-table))
  (eikonal.clim:with-text-style (stream '(:sans-serif nil nil))
    (let* ((documentation (documentation command-name 'function))
           (command-documentation
             (if (stringp documentation)
                 documentation
                 "This command is not documented.")))
      (let ((paras (delete "" (find-paragraphs command-documentation)
                           :test #'string=)))
        (dolist (para paras)
          (print-paragraph para stream)
          (terpri stream))))))

(setf (documentation 'print-docstring-for-command 'function)
      (format nil "Print documentation for `command-name', which should~@
                   be a symbol bound to a function, to `stream'. If no~@
                   documentation can be found, this fact will be printed~@
                   to the stream."))

(defun describe-command-binding-to-stream
    (gesture
     command
     &key
       (command-table frame:applicable-command-table)
       (stream *standard-output*))
  "Describe `command' as invoked by `gesture' to `stream'."
  (let* ((command-name (if (listp command) (first command) command))
         (command-args (if (listp command) (rest command) '()))
         (real-command-table (or (eikonal.clim:command-accessible-in-command-table-p
                                  command-name
                                  command-table)
                                 command-table)))
    (eikonal.clim:with-text-style (stream '(:sans-serif nil nil))
      (princ "The gesture " stream)
      (eikonal.clim:with-drawing-options (stream :ink eikonal.clim:+dark-blue+
                                    :text-style '(:fix nil nil))
        (princ gesture stream))
      (princ " is bound to the command " stream)
      (if (eikonal.clim:command-present-in-command-table-p command-name real-command-table)
          (eikonal.clim:with-text-style (stream '(nil :bold nil))
            (eikonal.clim:present command-name
                          `(eikonal.clim:command-name :command-table ,command-table)
                          :stream stream))
          (eikonal.clim:present command-name 'symbol :stream stream))
      (princ " in " stream)
      (eikonal.clim:present real-command-table 'eikonal.clim:command-table :stream stream)
      (format stream ".~%")
      (when command-args
        (apply #'format stream
               "This binding invokes the command with these arguments: ~@{~A~^, ~}.~%"
               (mapcar #'(lambda (arg)
                           (cond ((eq arg eikonal.clim:*unsupplied-argument-marker*)
                                  "unsupplied-argument")
                                 ((eq arg eikonal.clim:*numeric-argument-marker*)
                                  "numeric-argument")
                                 (t arg)))
                       command-args)))
      (terpri stream)
      (print-docstring-for-command command-name command-table stream)
      (eikonal.clim:scroll-extent stream 0 0))))

(defun describe-command-to-stream
    (command-name
     &key
       (command-table frame:applicable-command-table)
       (stream *standard-output*))
  "Describe `command' to `stream'."
  (let ((keystrokes (find-keystrokes-for-command-with-inheritance
                     command-name command-table)))
    (eikonal.clim:with-text-style (stream '(:sans-serif nil nil))
      (eikonal.clim:with-text-style (stream '(nil :bold nil))
        (eikonal.clim:present command-name
                      `(eikonal.clim:command-name :command-table ,command-table)
                      :stream stream))
      (princ " calls the function " stream)
      (eikonal.clim:present command-name 'symbol :stream stream)
      (princ " and is accessible in " stream)
      (let ((accessible
              (eikonal.clim:command-accessible-in-command-table-p
               command-name command-table)))
        (if accessible
          (eikonal.clim:present accessible 'command-table :stream stream)
          (princ "an unknown command table" stream)))
      (format stream ".~%")
      (when (plusp (length keystrokes))
        (princ "It is bound to " stream)
        (loop for gestures-list on (first keystrokes)
              do (eikonal.clim:with-drawing-options (stream :ink eikonal.clim:+dark-blue+
                                               :text-style '(:fix nil nil))
                   (format stream "~{~A~^ ~}"
                           (mapcar #'utils:gesture-name
                                   (reverse (first gestures-list)))))
              when (not (null (rest gestures-list)))
                do (princ ", " stream))
        (terpri stream))
      (terpri stream)
      (print-docstring-for-command command-name command-table stream)
      (eikonal.clim:scroll-extent stream 0 0))))
