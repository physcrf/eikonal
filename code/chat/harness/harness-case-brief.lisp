;;; HARNESS-CASE-BRIEF --- turn-start facts for a repair prompt (EM4 S2).
;;;
;;; EM3 S1 put a small runtime snapshot in the system prompt.  The model still
;;; spent its first ~10 calls asking the same questions again: which probe is
;;; red, which file/form is involved, who last touched it.  This file prepends a
;;; bounded, *factual* brief to the user turn when the prompt names a probe or a
;;; Lisp source file.  It is part of the user message, not another system-prompt
;;; section: the model reads it before its first tool call.
;;;
;;; What it does NOT do: run the probe (that would add 40s to every turn).  It
;;; reports the last run's verdict and says so.  The acceptance probe is still
;;; the model's first reproduction step.
;;;
;;; Boundary: <= +CASE-BRIEF-MAX-CHARS+, at most two source files, no writes, no
;;; model calls.  A short follow-up ("continue") has no probe/path and gets no
;;; brief — unless there is an unclosed ticket (BL1.3): then the ticket lines plus
;;; the newest crash-log head are the brief, so a one-line symptom report ("the
;;; input box stutters") enters the loop without naming a probe or a file.

(cl:in-package #:eikonal.chat.harness)

(defparameter +case-brief-max-chars+ 2400
  "Hard character bound for the turn-start case brief.")

(defparameter +case-brief-max-files+ 2
  "How many source files named in the prompt get an outline + last-commit line.")

(defparameter +case-brief-max-forms+ 8
  "How many top-level forms per source file are listed.")

(defun case-brief-enabled-p ()
  "Default on; EIKONAL_CASE_BRIEF=0 turns it off (eval A/B)."
  (let ((value (uiop:getenv "EIKONAL_CASE_BRIEF")))
    (not (and value (plusp (length value))
              (member (string-downcase value) '("0" "no" "false" "off")
                      :test #'string=)))))

(defun %case-brief-tokens (prompt)
  (remove "" (uiop:split-string (or prompt "")
                                :separator '(#\Space #\Tab #\Newline #\Return
                                             #\, #\; #\: #\( #\) #\[ #\]
                                             #\" #\' #\` #\< #\>))
          :test #'string=))

(defun %case-brief-lisp-token-p (token)
  (and (stringp token)
       (let* ((lower (string-downcase token))
              (n (length lower)))
         (and (> n 5)
              (string= ".lisp" lower :start2 (- n 5))))))

(defun %case-brief-probe-token-p (token)
  (and (%case-brief-lisp-token-p token)
       (let ((lower (string-downcase token)))
         (or (search "dev/probes/" lower)
             (let ((name (file-namestring lower)))
               (and (>= (length name) 6)
                    (string= "check-" name :end2 6)))))))

(defun %case-brief-clean-token (token)
  "Strip prose punctuation the prompt glued to a path."
  (string-trim " \t\n\r。；，、：！？（）【】《》\"'`.,;:!?()[]{}<>" token))

(defun %case-brief-paths (prompt)
  "Return (VALUES PROBES FILES) named in PROMPT; probes are basenames."
  (let ((probes '())
        (files '()))
    (dolist (raw (%case-brief-tokens prompt))
      (let ((token (%case-brief-clean-token raw)))
        (when (%case-brief-lisp-token-p token)
          (cond
            ((%case-brief-probe-token-p token)
             (pushnew (file-namestring (string-downcase token)) probes
                      :test #'string=))
            ((not (search ".." token))
             (pushnew token files :test #'string=))))))
    (values (nreverse probes) (nreverse files))))

(defun %case-brief-resolve (root token)
  ; swallow-ok: case brief 路径解析回落
  (let ((path (ignore-errors (uiop:ensure-pathname token))))
    (when path
      (let ((full (if (uiop:absolute-pathname-p path)
                      path
                      (merge-pathnames path root))))
        (and (uiop:file-exists-p full) full)))))

(defun %case-brief-probe-line (probes)
  (bt:with-lock-held (*runtime-snapshot-lock*)
    (let ((last *last-probe-result*))
      (cond
        (last
         (format nil "probe ~a: last run ~a~@[ ~dms~]~@[ rev ~a~]~@[~%;  lines ~{~a~^; ~}~]~%"
                 (or (getf last :name) "?")
                 (if (getf last :pass) "PASS" "FAIL")
                 (getf last :elapsed-ms)
                 (getf last :rev)
                 (getf last :lines)))
        (probes
         (format nil "probe ~a: no run in this image yet; run it first.~%"
                 (first probes)))
        (t nil)))))

(defun %case-brief-platform-query (op args)
  "PLATFORM-QUERY with a NIL frame, via the platform package (headless-safe).

The harness loads without the editor; a missing platform answers NIL and the
caller omits the section."
  (let* ((package (find-package "EIKONAL.EDITOR.PLATFORM"))
         (symbol (and package (find-symbol "PLATFORM-QUERY" package))))
    (and symbol (fboundp symbol)
         (funcall symbol op args nil))))

(defun %case-brief-outline-row (path session)
  "The source outline for PATH: the open buffer when SESSION has a bridge.

An open buffer's revision is a buffer revision; the disk reader answers a file
stamp instead.  repair-attempt needs whichever revision
lisp-inspect {op:\"source-outline\"} answers for the same file, so ask the same
way the tool will.

The bridge can be busy at turn start (the window is still laying the page out),
so a failed outline must not remove the file section: fall back to READ-FILE for
the buffer revision, then to the disk outline, and let the caller label which
revision it got."
  (flet ((disk ()
           (%case-brief-platform-query :lisp-source-outline
                                       (list :path (namestring path)))))
    (if (and session (chat:editor-bridge-active-p))
        (or (handler-case
                (let ((row (chat:editor-query :lisp-source-outline
                                              (list :path (namestring path))
                                              session)))
                  (when (getf row :forms)
                    (setf (getf row :case-brief-buffer-revision) t)
                    row))
              (error () nil))
            (let* ((read (handler-case
                             (chat:editor-query :read-file
                                                (list :path (namestring path))
                                                session)
                           (error () nil)))
                   (row (disk)))
              (when (and row
                         (eq (getf read :source) :buffer)
                         (getf read :revision))
                (setf (getf row :revision) (getf read :revision))
                (setf (getf row :case-brief-buffer-revision) t))
              row))
        (disk))))

(defun %case-brief-outline-line (path session)
  (handler-case
      (let* ((row (%case-brief-outline-row path session))
             (forms (getf row :forms)))
        (when forms
          (with-output-to-string (out)
            (format out "file ~a (~a outline, revision ~a; use this revision):~%"
                    (namestring path)
                    (if (getf row :case-brief-buffer-revision) "buffer" "disk")
                    (getf row :revision))
            (loop for form in (subseq forms 0 (min +case-brief-max-forms+ (length forms)))
                  do (format out "  [~a] ~a~@[ ~a~] L~a-~a~%"
                             (getf form :index) (getf form :kind)
                             (getf form :name)
                             (getf form :start-line) (getf form :end-line))))))
    (error () nil)))

(defun %case-brief-git-line (root path)
  (handler-case
      (let ((output
              (uiop:run-program
               (list "git" "-C" (namestring root)
                     "log" "-1" "--format=%h %s" "--" (namestring path))
               :output '(:string :stripped t)
               :error-output :output
               :ignore-error-status t)))
        (when (and output (plusp (length output)))
          (format nil "  last commit: ~a~%"
                  (subseq output 0 (min 200 (length output))))))
    (error () nil)))

(defun %case-brief-ledger-lines (root)
  (handler-case
      (let* ((dir (merge-pathnames "documentation/tasks/bugs/" root))
             (files (and (uiop:directory-exists-p dir)
                         (remove-if (lambda (file)
                                      (string-equal (file-namestring file) "README.md"))
                                    (directory (merge-pathnames "*.md" dir))))))
        (when files
          (with-output-to-string (out)
            (format out "recent bug ledgers:~%")
            (dolist (file (subseq (sort (copy-list files) #'>
                                       :key (lambda (file)
                                              (or (file-write-date file) 0)))
                                  0 (min 2 (length files))))
              (format out "  ~a~%" (file-namestring file))))))
    (error () nil)))

(defun %case-brief-image-line (action-space)
  (let ((image (%snapshot-image-line)))
    (when (or image action-space)
      (with-output-to-string (out)
        (when image (format out "~a~%" image))
        (let ((budgets (and action-space (repair-turn-budgets action-space))))
          (when budgets
            (format out "budget: steps 0/~a, tokens ~a~%"
                    (or (getf budgets :max-steps) "off")
                    (or (getf budgets :max-tokens) "off"))))))))

(defun %case-brief-bound (text)
  (if (<= (length text) +case-brief-max-chars+)
      text
      (let* ((cut (subseq text 0 +case-brief-max-chars+))
             (newline (position #\Newline cut :from-end t)))
        (concatenate 'string
                     (if newline (subseq cut 0 newline) cut)
                     (string #\Newline) "[truncated]"))))

(defun %case-brief-symptom-lines (tickets)
  "未收口的 TICKETS 一行一张 + 最近一条 crash log 的头部（BL1.3）；都没有给 NIL。

  一句「输入框卡顿」既没有 probe 名也没有文件路径，全靠这两样进环：票说「查到哪
  一步」，crash 头部说「哪个线程、什么条件、什么时候」。只读，不开票、不写文件。

  触发条件只是**未收口的票**：临时目录/旧状态目录里躺着几天前的 crash log 不该让每个回合
  都带一段 brief。"
  (handler-case
      (multiple-value-bind (crash lines) (%symptom-crash-head)
        (when (or tickets crash)
          (with-output-to-string (out)
            (when tickets
              (format out "open tickets (not closed):~%")
              (dolist (ticket tickets)
                (format out "  ~a~%" (chat:bug-ticket-one-line ticket))))
            (when crash
              (format out "latest crash ~a:~%" (file-namestring crash))
              (dolist (line lines)
                (format out "  ~a~%" line))))))
    (error () nil)))

(defun case-brief-text (prompt &key action-space session)
  "A bounded factual brief for PROMPT, or \"\" when there is nothing to say.

Reads the last probe result, the source outline (open buffer first) and the last
commit for at most +CASE-BRIEF-MAX-FILES+ files.  With no probe/path in PROMPT it
still answers a brief when there is an unclosed ticket (BL1.3: the ticket lines
plus the newest crash-log head); a plain follow-up with no probe, no path and no
open ticket gets \"\".  Never runs the probe and never writes."
  (unless (case-brief-enabled-p)
    (return-from case-brief-text ""))
  (multiple-value-bind (probes files) (%case-brief-paths prompt)
    (let ((tickets (handler-case (%symptom-open-tickets) (error () nil))))
      (when (and (null probes) (null files) (null tickets))
        (return-from case-brief-text ""))
      (let* ((root (%probe-checkout-root))
             (symptoms (%case-brief-symptom-lines tickets))
             (resolved (loop for file in files
                             for full = (%case-brief-resolve root file)
                             when full collect full
                             repeat +case-brief-max-files+)))
        (%case-brief-bound
         (with-output-to-string (out)
           (format out "Case brief (auto; last run, not a reproduction):~%")
           (let ((probe-line (%case-brief-probe-line probes)))
             (when probe-line (write-string probe-line out)))
           (when symptoms (write-string symptoms out))
           (dolist (path resolved)
             (let ((outline (%case-brief-outline-line path session))
                   (git (%case-brief-git-line root path)))
               (when outline (write-string outline out))
               (when git (write-string git out))))
           (let ((ledgers (%case-brief-ledger-lines root)))
             (when ledgers (write-string ledgers out)))
           (let ((image (%case-brief-image-line action-space)))
             (when image (write-string image out)))))))))

(defun maybe-prepend-case-brief (prompt backend session)
  "Prepend the brief to PROMPT for :repair/:runtime-dev; otherwise return PROMPT.

SESSION lets the brief read the open buffer's revision instead of the disk stamp."
  (let ((action-space (harness.chat.backend.action-space backend)))
    (if (and (member action-space '(:repair :runtime-dev) :test #'eq)
             (case-brief-enabled-p))
        (let ((brief (handler-case
                         (case-brief-text prompt :action-space action-space
                                                 :session session)
                       (error () ""))))
          (if (plusp (length brief))
              (concatenate 'string brief
                           "--- user report ---" (string #\Newline)
                           prompt)
              prompt))
        prompt)))
