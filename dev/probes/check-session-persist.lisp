;;; check-session-persist.lisp --- SP1 manual probe (not part of make test).
;;;
;;;   sbcl --non-interactive --load dev/probes/check-session-persist.lisp
;;;
;;; Runs two SBCL processes over one state directory (the master spawns both):
;;;   1. process A: changes the session package, records an eval, then resets;
;;;   2. process B: reads the same key back, checks package/transcript/:reset;
;;;   3. replay :dry-run does not execute a form that writes a file;
;;;   4. replay executes it and tags the new entry with :replay-of;
;;;   5. a corrupt snapshot is renamed .corrupt and a fresh session still works;
;;;   6. the snapshot is 0600 and a socket request's eval-log entry names its
;;;      session.
;;;
;;; Exits 0 with `@@@ SESSION-PERSIST-OK`, 1 otherwise.
(cl:in-package #:cl-user)

(require :sb-posix)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *root* (merge-pathnames "../../"
                                      (uiop:pathname-directory-pathname
                                       *load-truename*)))
(defparameter *state* (merge-pathnames "_eikonal-fasl/sp1-probe-state/" *root*))
(defparameter *marker* (merge-pathnames "replay-marker.txt" *state*))

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_EVAL_LOG") "1"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))

;; Load before the first package-qualified function: the probe source names
;; EIKONAL.EDITOR.BASE symbols, and the reader needs the package to exist.
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defun load-editor ()
  nil)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun stat-mode (path)
  (logand #o777 (sb-posix:stat-mode (sb-posix:stat path))))

(defun read-text (path)
  (if (probe-file path)
      (with-open-file (in path :external-format :utf-8)
        (with-output-to-string (out)
          (loop for character = (read-char in nil nil)
                while character
                do (write-char character out))))
      ""))

(defun run-eval (session form &key (source :tool))
  (eikonal.editor.platform:eval-session-eval-string
   session form :source source :caller :agent :approval :ask))

(defun marker-write-form ()
  (format nil "(with-open-file (out #P~s :direction :output :if-exists :supersede) ~
(write-string \"replayed\" out) :written)"
          (namestring *marker*)))

(defun phase-write ()
  (load-editor)
  (run-eval "chat:sp1-probe" "(in-package :eikonal.editor.base)")
  (run-eval "chat:sp1-probe" "(defun sp1-probe-marker () :sp1-ok)")
  (run-eval "chat:sp1-probe" (marker-write-form))
  (eikonal.editor.platform:eval-session-reset "chat:sp1-probe")
  ;; RESET clears the package; set it again so process B can prove the package
  ;; (not just the transcript) survives, and leave the marker form newest so a
  ;; LIMIT 1 replay selects it.
  (run-eval "chat:sp1-probe" "(in-package :eikonal.editor.base)")
  (run-eval "chat:sp1-probe" (marker-write-form))
  (let ((row (eikonal.editor.platform:eval-session-plist "chat:sp1-probe")))
    (check "A 会话快照写入成功" (getf row :persisted)
           (format nil "~s" row))
    (check "A snapshot 是 0600"
           (= #o600 (stat-mode
                     (eikonal.editor.platform:%eval-session-file
                      (eikonal.editor.platform:find-eval-session "chat:sp1-probe")))))
    (check "A transcript 有 eval 与 reset 标记"
           (and (>= (getf row :transcript-count) 5)
                (loop for entry in (getf (eikonal.editor.platform:eval-session-transcript-summary
                                          "chat:sp1-probe" :limit 20)
                                         :entries)
                      thereis (eq (getf entry :status) :reset))))))

(defun phase-read ()
  (load-editor)
  (let* ((session (eikonal.editor.platform:find-eval-session "chat:sp1-probe"))
         (row (eikonal.editor.platform:eval-session-plist "chat:sp1-probe")))
    (check "B 进程读回同一个 key" (eq session (eikonal.editor.platform:find-eval-session "chat:sp1-probe")))
    (check "B restored 为真" (getf row :restored))
    (check "B package 仍是 EIKONAL.EDITOR.BASE"
           (equal (getf row :package) "EIKONAL.EDITOR.BASE")
           (format nil "~s" row))
    (check "B transcript 含原条目与 :reset 标记"
           (and (>= (getf row :transcript-count) 5)
                (loop for entry in (getf (eikonal.editor.platform:eval-session-transcript-summary
                                          "chat:sp1-probe" :limit 20)
                                         :entries)
                      thereis (eq (getf entry :status) :reset))))
    (check "B 读回不自动重放定义"
           (let ((symbol (find-symbol "SP1-PROBE-MARKER" :eikonal.editor.base)))
             (not (and symbol (fboundp symbol))))))

  ;; 3: dry-run must not execute the file-writing form.
  (when (probe-file *marker*) (delete-file *marker*))
  (let ((row (eikonal.editor.platform:eval-session-replay "chat:sp1-probe"
                                                      :limit 1 :dry-run t)))
    (check "B dry-run 选中 1 条" (= (getf row :count) 1) (format nil "~s" row))
    (check "B dry-run 没有写文件" (not (probe-file *marker*))))

  ;; 4: explicit replay executes and tags.
  (let ((row (eikonal.editor.platform:eval-session-replay "chat:sp1-probe" :limit 1)))
    (check "B replay 状态 :ok" (eq (getf row :status) :ok) (format nil "~s" row))
    (check "B replay 写下了 marker" (string= (read-text *marker*) "replayed"))
    (let* ((summary (eikonal.editor.platform:eval-session-transcript-summary
                     "chat:sp1-probe" :limit 1))
           (entry (first (getf summary :entries))))
      (check "B replay 条目带 :replay-of"
             (and entry
                  (getf entry :replay-of)
                  (eq (getf entry :source) :replay))
             (format nil "~s" entry))))

  ;; 5: corrupt snapshot is renamed, a new session still works.
  (let* ((name "chat:sp1-corrupt")
         (path (merge-pathnames
                (eikonal.editor.platform:%eval-session-store-name name)
                (eikonal.editor.platform:%eval-session-store-directory)))
         (corrupt (merge-pathnames
                   (concatenate 'string (file-namestring path) ".corrupt")
                   (uiop:pathname-directory-pathname path))))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (write-string "(:version 1 :key \"chat:sp1-corrupt\" :entries (:bad))" out))
    (let ((session (eikonal.editor.platform:find-eval-session name)))
      (check "B 坏文件改名 .corrupt" (probe-file corrupt))
      (check "B 坏文件不阻塞新会话"
             (and session
                  (zerop (getf (eikonal.editor.platform:eval-session-transcript-summary
                                name :limit 1)
                               :total))))))

  ;; 6: socket request's eval-log entry has :session.
  (setf (uiop:getenv "EIKONAL_REPL_LIVE") "1")
  (let ((response (eikonal.editor.platform:handle-eval-socket-request
                   (list :op :eval-live :session "chat:sp1-sock"
                         :form "(+ 1 2)"))))
    (check "B socket :eval-live 成功" (eq (getf response :status) :ok)
           (format nil "~s" response)))
  (let ((entry (find "(+ 1 2)"
                     (eikonal.editor.platform:eval-log-entries :limit 50)
                     :key (lambda (item) (getf item :form))
                     :test #'equal :from-end t)))
    (check "B socket 的 eval-log entry 带 :session"
           (and entry (equal (getf entry :session) "chat:sp1-sock"))
           (format nil "~s" entry))))

(defun finish (tag)
  (format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
  (if (zerop *failures*)
      (progn (format t "~&@@@ ~a-OK~%" tag) (uiop:quit 0))
      (progn (format t "~&@@@ ~a-FAILED~%" tag) (uiop:quit 1))))

(defun run-phase (phase)
  (let ((environment
          (append (list (format nil "SP1_PHASE=~a" phase)
                        (format nil "EIKONAL_STATE_DIR=~a" (namestring *state*)))
                  (remove-if (lambda (entry)
                               (or (search "SP1_PHASE=" entry)
                                   (search "EIKONAL_STATE_DIR=" entry)))
                             (sb-ext:posix-environ)))))
    (multiple-value-bind (output error-output code)
        (uiop:run-program
         (list "sbcl" "--non-interactive" "--disable-debugger"
               "--load" (namestring *load-truename*))
         :environment environment
         :output :string
         :error-output :string
         :ignore-error-status t)
      (list :output output :error-output error-output :exit code))))

(defun master ()
  (when (uiop:directory-exists-p *state*)
    (uiop:delete-directory-tree *state* :validate t))
  (ensure-directories-exist *state*)
  (let ((write (run-phase "write"))
        (read nil))
    (format t "~a" (getf write :output))
    (unless (zerop (getf write :exit))
      (format t "~&@@@ 进程 A 失败：~a~%" (getf write :error-output)))
    (when (zerop (getf write :exit))
      (setf read (run-phase "read"))
      (format t "~a" (getf read :output))
      (unless (zerop (getf read :exit))
        (format t "~&@@@ 进程 B 失败：~a~%" (getf read :error-output))))
    (uiop:delete-directory-tree *state* :validate t)
    (let ((failed (or (not (zerop (getf write :exit)))
                      (null read)
                      (not (zerop (getf read :exit))))))
      (if failed
          (progn (format t "~&@@@ SESSION-PERSIST-FAILED~%")
                 (uiop:quit 1))
          (progn (format t "~&@@@ SESSION-PERSIST-OK~%")
                 (uiop:quit 0))))))

(let ((phase (uiop:getenv "SP1_PHASE")))
  (cond
    ((and phase (string= phase "write"))
     (phase-write)
     (finish "SESSION-PERSIST-WRITE"))
    ((and phase (string= phase "read"))
     (phase-read)
     (finish "SESSION-PERSIST-READ"))
    (t (master))))
