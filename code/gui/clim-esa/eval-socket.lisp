;;; EVAL-SOCKET --- local eval socket for external clients (RP1 A5, first slice).
;;;
;;; The code default is off: EIKONAL_REPL_SOCKET=1 (or any non-empty value but
;;; "0") makes the editor start a Unix domain socket in the state directory.
;;; `run.sh` has set it by default since 2026-11-21 (self-development loop;
;;; --no-dev / EIKONAL_DEV=0 turn it off).  One request sexp and one response
;;; sexp per connection; the socket file is 0600.
;;;
;;; Ops: (:op :ping), (:op :image-status), (:op :eval :form "..." :profile
;;; "core"|"workspace" :package "..." :timeout 60 :restart "retry"),
;;; (:op :eval-frame ...) on the live frame thread, (:op :screenshot :path
;;; "..."), (:op :trace :limit 20), and (:op :inspect :target ...) through the
;;; frame.
;;;
;;; The live window is not found through EIKONAL.CLIM:*APPLICATION-FRAME* on
;;; this thread: that variable is bound by the command loop, not by the
;;; application.  GUI-COMMANDS registers the frame here after creating it, and
;;; :EVAL-FRAME binds the variable on the socket thread before handing the form
;;; to the frame thread (see EVAL.LISP's :FRAME branch).
(cl:in-package #:eikonal.editor.base)

(require :sb-bsd-sockets)
(require :sb-posix)

(defparameter *eval-socket-path* nil
  "Bound socket path, or NIL when no server is running.")
(defvar *eval-socket* nil
  "The listening LOCAL-SOCKET, or NIL.")
(defvar *eval-socket-thread* nil
  "Acceptor thread, or NIL.")
(defvar *eval-socket-token* nil
  "Required request token when EIKONAL_REPL_TOKEN is on; NIL means no token.")

(defvar *eval-frames* '()
  "Live EIKONAL frames, newest first; see REGISTER-EVAL-FRAME.
The socket thread cannot read EIKONAL.CLIM:*APPLICATION-FRAME* (that variable is
bound by the command loop, not by the application), so the GUI has to leave a
pointer to the window here.")
(defvar *eval-frames-lock* (eikonal.clim.sys:make-lock "eikonal eval frames")
  "Guards *EVAL-FRAMES*; registration happens on the frame thread, reads on the
socket thread.")

(defun register-eval-frame (frame)
  "Record FRAME as a live eval/screenshot target; answer FRAME.
Registration is idempotent: a frame is moved to the front instead of appearing
twice."
  (when frame
    (eikonal.clim.sys:with-lock-held (*eval-frames-lock*)
      (setf *eval-frames* (cons frame (remove frame *eval-frames* :test #'eq)))))
  frame)

(defun unregister-eval-frame (frame)
  "Forget FRAME; answer T when it was registered."
  (when frame
    (eikonal.clim.sys:with-lock-held (*eval-frames-lock*)
      (let ((before *eval-frames*))
        (setf *eval-frames* (remove frame before :test #'eq))
        (when (fboundp 'clear-input-trace)
          (clear-input-trace frame))
        (not (eq before *eval-frames*))))))

(defun eval-target-frame ()
  "The frame socket eval/screenshot should use.

v1 takes the newest registered enabled frame (multi-window keeps working; a
later slice can add an explicit :frame id).  When nothing is registered, fall
back to EIKONAL.CLIM:*APPLICATION-FRAME* if that happens to be a live eikonal
frame, so callers running on the frame thread behave as before."
  (labels ((live-p (frame)
             (and (typep frame 'eikonal)
                  (eq (handler-case (eikonal.clim:frame-state frame)
                        (error () nil))
                      :enabled))))
    (or (let ((frames (eikonal.clim.sys:with-lock-held (*eval-frames-lock*)
                        (copy-list *eval-frames*))))
          (find-if #'live-p frames))
        (let ((frame (and (boundp 'eikonal.clim:*application-frame*)
                          (symbol-value 'eikonal.clim:*application-frame*))))
          (and (live-p frame) frame)))))

(defun eval-socket-path ()
  "Default socket path in the editor state directory."
  (merge-pathnames "repl.sock" (eikonal.chat:chat-state-directory)))

(defun eval-socket-token-required-p ()
  "EIKONAL_REPL_TOKEN: unset/empty/0 means no token; anything else requires one."
  (let ((value (uiop:getenv "EIKONAL_REPL_TOKEN")))
    (and value (plusp (length value)) (not (string= value "0")) t)))

(defun eval-socket-token-path ()
  (merge-pathnames "repl.token" (eikonal.chat:chat-state-directory)))

(defun %eval-socket-new-token ()
  "A fresh local token; uniqueness, not cryptographic strength, is the goal."
  (format nil "~(~32,'0X~)"
          (logxor (random (ash 1 128))
                  (ash (get-universal-time) 32)
                  (sb-posix:getpid))))

(defun eval-socket-authorized-p (request)
  "True when no token is required, or REQUEST carries the current token."
  (or (null *eval-socket-token*)
      (let ((given (getf request :token)))
        (and (stringp given)
             (string= given *eval-socket-token*)))))

(defun eval-live-enabled-p ()
  "EIKONAL_REPL_LIVE=1 enables :eval-live (promote a form into this image)."
  (let ((value (uiop:getenv "EIKONAL_REPL_LIVE")))
    (and value (plusp (length value)) (not (string= value "0")) t)))

(defun eval-socket-enabled-p ()
  "EIKONAL_REPL_SOCKET: unset/empty/0 means off; anything else means on.

This is the code default; run.sh has set EIKONAL_REPL_SOCKET=1 by default
since 2026-11-21 (self-development loop), --no-dev turns it off."
  (let ((value (uiop:getenv "EIKONAL_REPL_SOCKET")))
    (and value (plusp (length value)) (not (string= value "0")) t)))

;;; ---------------------------------------------------------------------------
;;; Screenshot: copy the mirror on the frame thread, write the PPM on this one
;;; ---------------------------------------------------------------------------

(defparameter *screenshot-format* :ppm
  "Server-side screenshot format.  PPM needs no external library; the client
turns it into PNG (see dev/tools/repl-client.py --snap).")

(defun %copy-frame-mirror (frame)
  "Copy FRAME's last mirror into a fresh array; answer (:WIDTH :HEIGHT :PIXELS).

Runs on the frame thread.  The mirror image is owned by the backend and may be
replaced while this thread is copying, so the socket never reads it directly."
  ;; Do NOT redisplay here: this runs inside COM-EDITOR-BRIDGE-READ, and a
  ;; nested frame redisplay leaves a CLIM output record active (the next
  ;; command then dies on OUTPUT-RECORD-COUNT / ZEROP).  The mirror already
  ;; holds the last painted frame; the initial wait in the audit covers the
  ;; not-yet-painted case.
  (let* ((top (eikonal.clim:frame-top-level-sheet frame))
         (mirror (or (eikonal.clim:sheet-direct-mirror top)
                     (eikonal.clim:sheet-mirrored-ancestor top)))
         (image (and mirror (eikonal.clim.render:image-mirror-image mirror))))
    (unless image
      (error "no mirror image for ~s (window not painted yet?)" frame))
    (let* ((array (climi::pattern-array image))
           (width (climi::pattern-width image))
           (height (climi::pattern-height image))
           (copy (make-array (list height width))))
      (dotimes (y height)
        (dotimes (x width)
          (setf (aref copy y x) (aref array y x))))
      (list :width width :height height :pixels copy))))

(defun write-mirror-ppm (snapshot path)
  "Write SNAPSHOT (from %COPY-FRAME-MIRROR) as a binary PPM at PATH."
  (let ((pixels (getf snapshot :pixels))
        (width (getf snapshot :width))
        (height (getf snapshot :height)))
    (ensure-directories-exist (uiop:pathname-directory-pathname path))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :element-type '(unsigned-byte 8))
      (flet ((put-string (string)
               (map nil (lambda (character)
                          (write-byte (char-code character) out))
                    string)))
        (put-string (format nil "P6~%~a ~a~%255~%" width height)))
      (dotimes (y height)
        (dotimes (x width)
          (let ((pixel (aref pixels y x)))
            (write-byte (ldb (byte 8 16) pixel) out)
            (write-byte (ldb (byte 8 8) pixel) out)
            (write-byte (ldb (byte 8 0) pixel) out)))))
    path))

(defun default-screenshot-path ()
  (merge-pathnames (format nil "screenshot-~d.ppm" (get-universal-time))
                   (eikonal.chat:chat-state-directory)))

(defun frame-screenshot (frame &key path)
  "Capture FRAME and write a PPM; answer (:PATH :WIDTH :HEIGHT :FORMAT).

The copy happens on the frame thread (pixels are not safe to touch from the
socket thread); the file write happens afterwards on the caller."
  (let* ((path (uiop:ensure-pathname (or path (default-screenshot-path))))
         (snapshot (editor-call-on-frame frame
                                         (lambda () (%copy-frame-mirror frame))
                                         :seconds 10)))
    (write-mirror-ppm snapshot path)
    (list :path (namestring path)
          :width (getf snapshot :width)
          :height (getf snapshot :height)
          :format *screenshot-format*)))

(defun %socket-load-file (path)
  "The gated loader behind `--load`; shares %LOAD-FILE-INTO-IMAGE with the tool.

The runtime-write gate and the top-level operator whitelist both apply.  The
socket is the explicit development channel, so it accepts probe files outside
the checkout (the in-image tool still requires the repo).  Answers T on success,
keeping `--load`'s old output.
"
  (%load-file-into-image path :require-repo nil)
  t)

(defun eval-load-file (path &key (source :frame) (caller :agent)
                                  (package *package*) (timeout 60))
  "Load PATH in the live frame and answer an EVAL-RESULT.

This is the multi-definition version of a repl probe: a file that changes
several functions is loaded (and compiled by SBCL) instead of pasted as one
progn.  The load runs on the frame thread, so TIMEOUT bounds the handoff.

The loader is the same gated one the in-image tool uses (%LOAD-FILE-INTO-IMAGE):
runtime-write gate plus the top-level operator whitelist."
  (let ((path (handler-case (uiop:ensure-pathname path) (error () nil))))
    (cond
      ((null path)
       (%eval-failure (make-condition 'eval-denied
                                      :reason "load-file needs a path")
                      :form '(load) :source source))
      ((not (probe-file path))
       (%eval-failure (make-condition 'eval-denied
                                      :reason (format nil "no such file: ~a" path))
                      :form (list 'load path) :source source))
      (t
       (eval-form (list '%socket-load-file path)
                  :source source :caller caller :package package
                  :thread :frame :timeout timeout)))))

(defun request-package (request)
  "Package for this request: explicit, else the session's saved package, else live."
  (or (getf request :package)
      (let ((session (getf request :session)))
        (and session (eval-session-package-name session)))
      *package*))

(defun note-request-session (request form result)
  "Record RESULT on the request's session (when it names one); answer RESULT."
  (let ((session (getf request :session)))
    (when session
      (note-eval-session session (request-package request) form result)))
  result)

(defun handle-eval-socket-request (request)
  "Answer the response plist for one request; errors become a failed plist."
  (handler-case
      (case (getf request :op)
        (:ping (list :status :ok :pong t))
        (:image-status (list :status :ok :image (image-status)))
        (:eval
         (let ((*eval-child-request-id* (getf request :id)))
           (note-request-session
            request (getf request :form)
            (platform-eval-child (getf request :form)
                                 :profile (getf request :profile)
                                 :package (or (getf request :package)
                                              (request-package request))
                                 :timeout (getf request :timeout)
                                 :restart (getf request :restart)))))
        (:eval-frame
         ;; RP1 A5 / DL1 D0: evaluate in the user's live window.  EVAL-FORM's
         ;; :frame branch reads EIKONAL.CLIM:*APPLICATION-FRAME* on the calling
         ;; thread; bind it here, because this thread has no command loop.
         ;;
         ;; Live frame eval is a write-class operation (it can DEFUN/SETF/LOAD on
         ;; the frame thread), so it goes through the same deployment gate as
         ;; :eval-live and :load-file.  run.sh --dev turns it on; setting
         ;; EIKONAL_REPL_SOCKET alone must only open the channel (2026-11-21).
         (let ((frame (eval-target-frame)))
           (cond
             ((null frame)
              (list :status :failed
                    :error "no live frame for :eval-frame (start with run.sh --dev)"))
             ((not (platform-lisp-write-enabled-p))
              (list :status :failed
                    :error "live frame eval needs EIKONAL_AGENT_RUNTIME_WRITE=1 (run.sh --dev sets it)"))
             (t
              (let ((timeout (or (getf request :timeout) 5))
                    (package (request-package request)))
                (let ((eikonal.clim:*application-frame* frame))
                  (note-request-session
                   request (getf request :form)
                   (eval-result-plist
                    (eval-string (getf request :form)
                                 :source :frame
                                 :caller :agent
                                 :thread :frame
                                 :package package
                                 :timeout timeout
                                 :restart (getf request :restart))))))))))
        (:load-file
         ;; DL1 D2+: load a file in the live frame.  `load` compiles/evaluates
         ;; on the frame thread; the request timeout is the handoff budget, so
         ;; --load defaults larger than a single-form probe.
         (let ((frame (eval-target-frame)))
           (if (null frame)
               (list :status :failed
                     :error "no live frame for :load-file (start with run.sh --dev)")
               (let ((timeout (or (getf request :timeout) 60))
                     (path (getf request :path))
                     (package (request-package request)))
                 (let ((eikonal.clim:*application-frame* frame))
                   (note-request-session
                    request (format nil "(load ~s)" path)
                    (eval-result-plist
                     (eval-load-file path
                                     :source :frame
                                     :caller :agent
                                     :package package
                                     :timeout timeout))))))))
        (:compile-file
         ;; DL1 follow-up: structured compiler diagnostics.  Runs on this
         ;; connection thread (no frame needed), so it does not freeze the UI.
         ;; Same gate as the in-image tool: runtime code writes must be enabled
         ;; (run.sh --dev does), and only eikonal checkout files may compile.
         ;; The socket is not a back door around it.
         (let* ((path (getf request :path))
                (result (%agent-compile-file path
                                             (request-package request)
                                             :load (getf request :load))))
           (note-request-session request
                                 (format nil "(compile-file ~s)" path)
                                 result)))
        (:describe
         (describe-symbol (getf request :name) (request-package request)))
        (:apropos
         (apropos-symbols (getf request :pattern) (request-package request)
                          (or (getf request :limit) 50)))
        (:macroexpand
         (macroexpand-source (getf request :form) (request-package request)))
        (:find-definition
         (find-definition-source (getf request :name) (request-package request)))
        (:disassemble
         (disassemble-symbol (getf request :name) (request-package request)))
        (:session
         (append (list :status :ok)
                 (eval-session-plist (or (getf request :session) "default"))))
        (:history
         (let ((session (getf request :session)))
           (if (null session)
               (list :status :failed :error ":history needs :session")
               (list :status :ok
                     :session (eval-session-plist session)
                     :entries (eval-session-history-entries
                               session :limit (or (getf request :limit) 20))))))
        (:screenshot
         (let ((frame (eval-target-frame)))
           (if (null frame)
               (list :status :failed
                     :error "no live frame for :screenshot (start with run.sh --dev)")
               (append (list :status :ok)
                       (frame-screenshot frame :path (getf request :path))))))
        (:trace
         (let ((frame (eval-target-frame)))
           (if (null frame)
               (list :status :failed :error "no live frame for :trace")
               (list :status :ok
                     :frame (princ-to-string frame)
                     :entries (input-trace-entries-plist
                               frame :limit (or (getf request :limit) 20))))))
        (:cancel
         (let ((id (getf request :id)))
           (if (cancel-eval-child id)
               (list :status :ok :cancelled id)
               (list :status :failed
                     :error (format nil "no in-flight eval ~s" id)))))
        (:eval-log
         (list :status :ok
               :path (namestring (eval-log-path))
               :entries (eval-log-entries
                         :limit (or (getf request :limit) 20))))
        (:eval-live
         ;; Promote a form verified in a child into the live image.  Opt-in:
         ;; live eval can change global state.  It runs on the worker thread;
         ;; pure expressions are safe, buffer edits should still use commands.
         ;; Same deployment gate as the in-image write tools: run.sh --dev turns
         ;; runtime writes on; EIKONAL_REPL_LIVE=1 alone is no longer gate-free.
         (cond
           ((not (eval-live-enabled-p))
            (list :status :failed
                  :error "live promotion disabled (set EIKONAL_REPL_LIVE=1)"))
           ((not (platform-lisp-write-enabled-p))
            (list :status :failed
                  :error "live promotion needs EIKONAL_AGENT_RUNTIME_WRITE=1 (run.sh --dev sets it)"))
           (t
            (note-request-session
             request (getf request :form)
             (eval-result-plist
              (eval-string (getf request :form)
                           :source :live
                           :caller :agent
                           :thread :worker
                           :package (request-package request)
                           :restart (getf request :restart)))))))
        (:inspect
         (let ((frame (eval-target-frame)))
           (if (null frame)
               (list :status :failed :error "no frame for :inspect")
               (append (list :status :ok)
                       (editor-call-on-frame
                        frame
                        (lambda () (platform-query :inspect request frame))
                        :seconds 10)))))
        (otherwise
         (list :status :failed
               :error (format nil "unknown op ~s" (getf request :op)))))
    (error (condition)
      (list :status :failed :error (princ-to-string condition)))))

(defun serve-eval-socket-connection (connection)
  "Read one request, write one response, close."
  (let ((stream (sb-bsd-sockets:socket-make-stream
                 connection :input t :output t :buffering :full
                 :external-format :utf-8)))
    (unwind-protect
         ;; *PACKAGE* 只在校读请求时绑到 KEYWORD：请求里的符号都是关键字。
         ;; 这个绑定绝不能漏进求值，否则 "(+ 1 2)" 会被读成 (:+ 1 2)。
         (let ((request (let ((*read-eval* nil)
                              (*package* (find-package :keyword)))
                          (handler-case (read stream nil :eof)
                            (error () :eof)))))
           (when (eq request :eof)
             (return-from serve-eval-socket-connection nil))
           (let* ((body (cond
                          ((not (listp request))
                           (list :status :failed :error "request must be a plist"))
                          ((not (eval-socket-authorized-p request))
                           (list :status :failed :error "unauthorized"))
                          (t (handle-eval-socket-request request))))
                  (response (list* :version 1 body)))
             ;; The wire is Lisp data: print readably and let the client use a
             ;; real reader (it handles SBCL's #A base-string form).
             (let ((*print-circle* t) (*print-readably* t)
                   (*print-escape* t) (*print-pretty* nil))
               (write response :stream stream)
               (terpri stream))
             (force-output stream)))
      (handler-case (close stream) (error () nil)))))

(defun accept-eval-socket-connections (server)
  "Accept connections until the server socket is closed.

Each connection gets its own thread: :cancel must be able to arrive while
another connection is still waiting on a child eval."
  (loop
    (let ((connection (handler-case (sb-bsd-sockets:socket-accept server)
                        (error () nil))))
      (unless connection
        (return))
      (bt:make-thread
       (lambda ()
         (unwind-protect
              (serve-eval-socket-connection connection)
           (handler-case (sb-bsd-sockets:socket-close connection)
             (error () nil))))
       :name "eikonal eval socket client"))))

(defun start-eval-socket (&key path)
  "Start the local eval socket; answers its path, or NIL when already running."
  (when *eval-socket*
    (return-from start-eval-socket *eval-socket-path*))
  (let* ((path (or path (eval-socket-path)))
         (namestring (namestring path)))
    (ensure-directories-exist (uiop:pathname-directory-pathname path))
    (when (probe-file path)
      (handler-case (delete-file path) (error () nil)))
    (let ((server (make-instance 'sb-bsd-sockets:local-socket :type :stream)))
      (sb-bsd-sockets:socket-bind server namestring)
      ;; Only the owner may connect; the directory is the user's state dir.
      (sb-posix:chmod namestring #o600)
      (sb-bsd-sockets:socket-listen server 8)
      (when (eval-socket-token-required-p)
        (setf *eval-socket-token* (%eval-socket-new-token))
        (let ((token-path (eval-socket-token-path)))
          (ensure-directories-exist (uiop:pathname-directory-pathname token-path))
          (with-open-file (out token-path :direction :output :if-exists :supersede
                                          :external-format :utf-8)
            (write-line *eval-socket-token* out))
          (sb-posix:chmod (namestring token-path) #o600)))
      (setf *eval-socket* server
            *eval-socket-path* path
            *eval-socket-thread* (bt:make-thread
                                  (lambda () (accept-eval-socket-connections server))
                                  :name "eikonal eval socket"))
      path)))

(defun stop-eval-socket ()
  "Close the listening socket and remove its file; NIL when not running."
  (when *eval-socket*
    (handler-case (sb-bsd-sockets:socket-close *eval-socket*) (error () nil))
    (when *eval-socket-thread*
      (handler-case (bt:join-thread *eval-socket-thread* :timeout 5) (error () nil)))
    (when *eval-socket-path*
      (handler-case (delete-file *eval-socket-path*) (error () nil)))
    (when *eval-socket-token*
      (handler-case (delete-file (eval-socket-token-path)) (error () nil)))
    (setf *eval-socket* nil *eval-socket-thread* nil *eval-socket-path* nil
          *eval-socket-token* nil)
    t))

(defun maybe-start-eval-socket ()
  "Start the socket only when EIKONAL_REPL_SOCKET asks for it."
  (when (eval-socket-enabled-p)
    (start-eval-socket)))
