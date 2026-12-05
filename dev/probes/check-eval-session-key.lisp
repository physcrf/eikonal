;;; check-eval-session-key.lisp --- 2026-12-05 regression: eval tools in the
;;; harness window died on CHAT-SESSION-ID before reaching the eval layer.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-eval-session-key.lisp
;;;
;;; The harness agent carries a harness SESSION, not an eikonal chat session.
;;; %EDITOR-SESSION used to answer that harness session, so %EDITOR-SESSION-KEY
;;; called EIKONAL.CHAT:CHAT-SESSION-ID on it and every :SESSION-ID op
;;; (lisp-eval, eval, session/transcript replay, ...) raised NO-APPLICABLE-METHOD.
;;;
;;; Asserts:
;;;   1. an agent the backend never opened has no chat session (direct caller);
;;;   2. BACKEND-SET-AGENT records agent -> chat session and the key is
;;;      "chat:<chat-session-id>";
;;;   3. the real lisp-eval tool body passes that key through
;;;      %PLATFORM-QUERY to the editor bridge (fake bridge, no GUI);
;;;   4. the eval tool (:eval-child) takes the same path.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *probe-failures* 0)

(defun probe-check (name ok &optional detail)
  (format t "~&~:[FAIL~;ok  ~] ~a~@[ — ~a~]~%" ok name detail)
  (unless ok (incf *probe-failures*)))

(defun find-tool (definitions name)
  "The tool definition named NAME among DEFINITIONS (wire string keys)."
  (find name definitions :test #'equal
                  :key (lambda (definition)
                         (nth-value 0
                                    (eikonal.harness.util.json:json-object-field
                                     definition "name")))))

(defun tool-execute (definition)
  (nth-value 0 (eikonal.harness.util.json:json-object-field definition "execute")))

(defun probe-exec (agent call-id arguments)
  (eikonal.harness.native.tools:execution-from-plist
   (list :name "lisp-eval" :call-id call-id :arguments arguments :agent agent)))

(let* ((backend (make-instance 'eikonal.chat.harness:harness.chat.backend))
       (chat-session (eikonal.chat:make-chat-session
                      :anchor (merge-pathnames "../" *load-truename*)))
       (harness-session
         (eikonal.harness.native.session:session-create "session-eval-probe"))
       (agent (make-instance 'eikonal.harness.native.agent:agent
                             :id "session-eval-probe"
                             :session harness-session
                             :inbox nil
                             :ctx nil))
       (exec (probe-exec agent "call_00_probe"
                         (list "op" "eval" "form" "(+ 1 2)"))))
  ;; 1. Not opened by the backend: no chat session, so the key is NIL and the
  ;;    eval layer uses its shared "default" session.
  (probe-check 'unregistered-agent-has-no-chat-session
               (null (eikonal.chat.harness::%editor-session exec)))
  (probe-check 'unregistered-agent-has-no-key
               (null (eikonal.chat.harness::%editor-session-key exec)))

  ;; 2. Registering the agent (what CHAT-BACKEND-OPEN does) makes the key the
  ;;    owning chat session's id.
  (eikonal.chat.harness::backend-set-agent backend chat-session agent)
  (probe-check 'registered-agent-has-chat-session
               (eq chat-session (eikonal.chat.harness::%editor-session exec)))
  (let ((key (eikonal.chat.harness::%editor-session-key exec)))
    (probe-check 'registered-agent-key
                 (and (stringp key)
                      (string= key (format nil "chat:~a"
                                           (eikonal.chat:chat-session-id
                                            chat-session))))
                 key))

  ;; 3. lisp-eval's real body: %PLATFORM-QUERY must hand the bridge the key and
  ;;    must not signal.  A fake bridge takes the editor bridge's place.
  (let* ((seen nil)
         (eikonal.chat:*editor-bridge*
           (eikonal.chat:make-editor-bridge
            :query (lambda (op args)
                     (setf seen (list op args))
                     (list :status :ok :printed "3" :package "CL-USER")))))
    (let ((text (funcall (tool-execute
                          (find-tool (eikonal.chat.harness::%editor-tool-group-4)
                                     "lisp-eval"))
                         (list "op" "eval" "form" "(+ 1 2)")
                         exec)))
      (probe-check 'lisp-eval-query-op (eq (first seen) :lisp-eval)
                   (format nil "seen=~s" seen))
      (probe-check 'lisp-eval-query-session-id
                   (string= (getf (second seen) :session-id)
                            (eikonal.chat.harness::%editor-session-key exec))
                   (format nil "args=~s" (second seen)))
      (probe-check 'lisp-eval-returns-text
                   (and (consp text) (stringp (second text))
                        (plusp (length (second text))))
                   text))
    ;; The dispatcher defaults an absent op to eval (2026-12-05: the window lost
    ;; a call to "missing required property op").
    (funcall (tool-execute
              (find-tool (eikonal.chat.harness::%editor-tool-group-4)
                         "lisp-eval"))
             (list "form" "(+ 1 2)")
             exec)
    (probe-check 'lisp-eval-default-op (eq (first seen) :lisp-eval)
                 (format nil "seen=~s" seen)))

  ;; 4. The child eval tool takes the same session-id path.
  (let* ((seen nil)
         (eikonal.chat:*editor-bridge*
           (eikonal.chat:make-editor-bridge
            :query (lambda (op args)
                     (setf seen (list op args))
                     (list :status :ok :printed "3")))))
    (funcall (tool-execute
              (find-tool (eikonal.chat.harness::%editor-tool-group-3) "eval"))
             (list "form" "(+ 1 2)" "profile" "core")
             (probe-exec agent "call_00_probe_child"
                         (list "form" "(+ 1 2)")))
    (probe-check 'eval-child-query-op (eq (first seen) :eval-child)
                 (format nil "seen=~s" seen))
    (probe-check 'eval-child-query-session-id
                 (string= (getf (second seen) :session-id)
                          (eikonal.chat.harness::%editor-session-key exec))
                 (format nil "args=~s" (second seen)))))

(format t "~&@@@ EVAL-SESSION-KEY ~:[FAILED (~d)~;OK~]~%"
        (zerop *probe-failures*) *probe-failures*)
(uiop:quit (if (zerop *probe-failures*) 0 1))
